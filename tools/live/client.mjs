import assert from "node:assert/strict";
import { execFile } from "node:child_process";
import { createHash } from "node:crypto";
import { appendFile, readFile, readdir, writeFile } from "node:fs/promises";
import { createRequire } from "node:module";
import { basename, dirname, join, resolve } from "node:path";
import { promisify } from "node:util";
import { archives, digest, exe, expectedHash, repo } from "../../src/mcp-server/dist/wp7-session.js";
import { Run } from "../../src/mcp-server/dist/write-scenario.js";

const require = createRequire(new URL("../../src/mcp-server/package.json", import.meta.url));
const { Client } = require("@modelcontextprotocol/sdk/client/index.js");
const { StdioClientTransport } = require("@modelcontextprotocol/sdk/client/stdio.js");

export async function withLiveSession(session, dir, execute, wrapPipe = async pipe => pipe) {
  assert.match(session, /^[a-z0-9][a-z0-9.-]*$/);
  const { userDir: user, pid, relay } = JSON.parse(await readFile(join(repo, "build", session + "-session.json"), "utf8"));
  assert.equal(dirname(user), resolve(repo, "build"));
  assert.match(basename(user), /^test-user-[a-f0-9-]{36}$/);
  assert.match(relay, /^alignment-wp7-[a-f0-9-]{36}$/);
  assert(Number.isSafeInteger(pid) && pid > 0);
  assert.equal((await readFile(join(user, "relay.out"), "utf8")).trim(), "READY " + pid);
  assert.equal(await digest(exe), expectedHash);
  const window = (action, ...args) => promisify(execFile)("pwsh", [
    "-NoProfile", "-File", join(repo, "tools/wp7-session.ps1"), "-Action", action,
    "-GamePid", String(pid), "-UserDir", user, ...args,
  ], { windowsHide: true, timeout: 50000 });
  await window("validate");
  const mods = join(dirname(exe), "ue4ss/Mods");
  const mod = join(mods, "AlignmentBridge");
  const server = join(repo, "src/mcp-server/dist");
  const sources = [exe, join(mod, "alignment_native.dll"), join(mod, "config.json"),
    join(repo, "src/bridge/build-contracts.json")];
  for (const folder of [join(mod, "scripts"), join(mods, "Phase3Probe/scripts"), server]) {
    for (const leaf of await readdir(folder, { recursive: true }).catch(error => {
      if (error.code === "ENOENT" && folder.includes("Phase3Probe")) return [];
      throw error;
    })) {
      if (/\.(lua|js|json)$/.test(leaf)) sources.push(join(folder, leaf));
    }
  }
  const files = Object.fromEntries(await Promise.all(sources.map(async file => [file, await digest(file)])));
  const record = row => appendFile(join(dir, "receipts.jsonl"), JSON.stringify({ utc: new Date().toISOString(), ...row }) + "\n");
  await record({ pid, user, files, exe_sha256: expectedHash });
  const run = new Run(dir);
  run.record = record;
  let client;
  try {
    const pipe = await wrapPipe("\\\\.\\pipe\\" + relay);
    const reconnect = async () => {
      if (client) await client.close();
      client = new Client({ name: session, version: "1" });
      await client.connect(new StdioClientTransport({ command: process.execPath, args: [join(server, "index.js")],
        env: { ALIGNMENT_PIPE: pipe, ALIGNMENT_SCREENSHOT_ROOT: join(mod, "screenshots") } }));
      run.game = { user, client, window };
    };
    await reconnect();
    const list = async () => {
      const names = (await client.listTools()).tools.map(tool => tool.name);
      run.declared = new Set(names);
      await record({ tool_list: names, server: client.getServerVersion() });
      return names;
    };
    await execute({ run, reconnect, record, list, window, user, mods });
  } catch (error) {
    await record({ error: error.message, stack: error.stack });
    throw error;
  } finally {
    await client?.close();
    const screenshots = [];
    for (const name of (await readdir(user)).filter(name => /\.jpg$/.test(name)).sort()) {
      const path = join(user, name);
      screenshots.push({ path, sha256: createHash("sha256").update(await readFile(path)).digest("hex") });
    }
    await writeFile(join(dir, "profile.json"), JSON.stringify({ user, pid, screenshots, saves: await archives(user) }, null, 2) + "\n");
  }
}
