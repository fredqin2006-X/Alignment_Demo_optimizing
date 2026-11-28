import assert from "node:assert/strict";
import { execFile, spawn, type ChildProcess } from "node:child_process";
import { createHash, randomUUID } from "node:crypto";
import { createReadStream } from "node:fs";
import { copyFile, lstat, mkdir, mkdtemp, readFile, readdir, realpath, stat } from "node:fs/promises";
import { constants } from "node:fs";
import { basename, dirname, join, relative, resolve } from "node:path";
import { once } from "node:events";
import { createInterface } from "node:readline";
import { fileURLToPath } from "node:url";
import { promisify } from "node:util";
import { setTimeout as wait } from "node:timers/promises";
import { Client } from "@modelcontextprotocol/sdk/client/index.js";
import { StdioClientTransport } from "@modelcontextprotocol/sdk/client/stdio.js";

export const repo = fileURLToPath(new URL("../../../", import.meta.url));
export const exe = "F:\\SteamLibrary\\steamapps\\common\\ALIGNMENT_Demo\\DSGame\\Binaries\\Win64\\DSGame-Win64-Shipping.exe";
export const expectedHash = "7EAD11E2085C690D2C08554A4160D4857C1EB9D7CC866B7BC2A436A44B042F6D";
const helper = join(repo, "tools", "wp7-session.ps1");
const shell = ["-NoLogo", "-NoProfile", "-NonInteractive", "-File", helper];
export const idle = () => promisify(execFile)("pwsh", [...shell, "-Action", "idle"], { windowsHide: true, timeout: 15000 });

export async function digest(path: string) {
  const hash = createHash("sha256");
  for await (const chunk of createReadStream(path)) hash.update(chunk);
  return hash.digest("hex").toUpperCase();
}

// Attach to a dev-env game that the scenario host already started and verified.
// The relay checks the named pipe's server PID on every connection.
export async function attachTestSession(clientName: string, timeoutFirstCreate = false) {
  const { pid, userDir: user, relay } = JSON.parse(await readFile(join(repo, "build/wp2-session.json"), "utf8"));
  const guid = "[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}";
  assert.equal(dirname(resolve(user)), resolve(repo, "build"));
  assert.match(basename(user), new RegExp("^test-user-" + guid + "$"));
  assert.match(relay, new RegExp("^alignment-wp7-" + guid + "$"));
  assert(Number.isSafeInteger(pid) && pid > 0);
  assert.equal(await digest(exe), expectedHash);
  await plainDirectory(user);
  const client = new Client({ name: clientName, version: "1" });
  const server = timeoutFirstCreate ? join(repo, "tools/wp2-timeout-server.mjs") : fileURLToPath(new URL("index.js", import.meta.url));
  try {
    await client.connect(new StdioClientTransport({
      command: process.execPath, args: [server],
      env: { ALIGNMENT_PIPE: "\\\\.\\pipe\\" + relay,
        ALIGNMENT_SCREENSHOT_ROOT: join(dirname(exe), "ue4ss/Mods/AlignmentBridge/screenshots") },
    }));
  } catch (error) {
    await client.close();
    throw error;
  }
  const window = (action: string) => promisify(execFile)("pwsh",
    [...shell, "-Action", action, "-GamePid", String(pid), "-UserDir", user], { windowsHide: true, timeout: 45000 });
  return { pid, user: String(user), client, window };
}

async function plainDirectory(path: string) {
  assert((await lstat(path)).isDirectory(), "Expected plain directory: " + path);
  const actual = await realpath(path);
  assert.equal(relative(resolve(path), actual), "", "Redirected directory: " + path);
}

export async function freshSession() {
  const build = join(repo, "build");
  const root = join(build, "wp7-runs");
  assert(process.env.LOCALAPPDATA, "Missing Windows user data location");
  for (const protectedRoot of [join(process.env.LOCALAPPDATA, "DSGame"), resolve(dirname(exe), "../../..")]) {
    const rel = relative(protectedRoot, root);
    assert(rel.startsWith("..\\") || rel === ".." || /^[A-Z]:/i.test(rel), "Test profile would be inside game data");
  }
  for (const path of [build, root]) {
    await mkdir(path, { recursive: true });
    await plainDirectory(path);
  }
  return mkdtemp(join(root, "run-"));
}

export type Save = { path: string; bytes: number; sha256: string };
export async function archives(userDir: string): Promise<Save[]> {
  await plainDirectory(userDir);
  const found: Save[] = [];
  const root = join(userDir, "Saved", "DSRecord", "Archive");
  for (const dir of [join(userDir, "Saved"), dirname(root), root]) {
    try { await plainDirectory(dir); }
    catch (e) { if ((e as NodeJS.ErrnoException).code === "ENOENT") return []; throw e; }
  }
  async function walk(dir: string) {
    for (const entry of await readdir(dir, { withFileTypes: true })) {
      const path = join(dir, entry.name);
      assert(!entry.isSymbolicLink(), "Redirected archive: " + path);
      if (entry.isDirectory()) { await plainDirectory(path); await walk(path); }
      else if (entry.name.toLowerCase().endsWith(".dsarchive")) {
        const before = await lstat(path);
        assert(before.isFile() && before.nlink === 1, "Archive is not a private regular file");
        const sha256 = await digest(path);
        const after = await stat(path);
        assert(before.size === after.size && before.mtimeMs === after.mtimeMs, "Archive changed during hashing");
        found.push({ path: relative(userDir, path).split("\\").join("/"), bytes: after.size, sha256 });
      }
    }
  }
  await walk(root);
  return found.sort((a, b) => a.path.localeCompare(b.path));
}

export async function waitFor<T>(description: string, read: () => Promise<T | undefined>, timeout = 60000) {
  const until = Date.now() + timeout;
  do {
    const value = await read();
    if (value !== undefined) return value;
    await wait(650);
  } while (Date.now() < until);
  throw new Error("Timed out waiting for " + description);
}

export function savedSlot(before: Save[], after: Save[], slot: unknown) {
  assert(typeof slot === "number" && Number.isSafeInteger(slot) && slot > 0 && slot <= 7, "Missing manual slot receipt");
  const path = "Saved/DSRecord/Archive/Level_5/Manual_" + slot + ".dsarchive";
  assert(!before.some(s => s.path === path), "Save receipt reused an occupied slot");
  return after.find(s => s.path === path && s.bytes > 0);
}

export function manualSlot(save: Save) {
  const match = /^Saved\/DSRecord\/Archive\/Level_5\/Manual_([1-7])\.dsarchive$/.exec(save.path);
  assert(match, "Expected one of the seven MapLevel05 manual slots");
  return Number(match[1]);
}

export async function verifyStagedSlot(user: string, save: Save, backups: Save[] = []) {
  const slot = manualSlot(save);
  const manual = (await archives(user)).filter(s => !/\/Auto_[^/]+\.dsarchive$/i.test(s.path));
  assert.deepEqual(manual, [save,...backups].sort((a,b) => a.path.localeCompare(b.path)), "Unexpected or changed staged manual save");
  return slot;
}

export async function stageReload(user: string, dest: string, save: Save) {
  manualSlot(save);
  assert.equal(dirname(dest), dirname(user));
  const from = basename(user), to = basename(dest);
  assert((from === "user" && to === "reload-user") ||
    (from === "extras-user" && to === "edits-user"), "Unexpected checkpoint route");
  const latest = await archives(user);
  assert.deepEqual(latest.find(s => s.path === save.path), save, "Final slot changed since game_save");
  await mkdir(dest); // exclusive: no imported or previously used profile
  const target = join(dest, save.path);
  await mkdir(dirname(target), { recursive: true });
  await copyFile(join(user, save.path), target, constants.COPYFILE_EXCL);
  // The menu uses the profile configuration to discover its manual slot.
  const config = "Saved/Config/Windows/GameUserSettings.ini";
  const source = join(user, config);
  assert.equal(relative(source, await realpath(source)), "");
  assert.equal((await lstat(source)).nlink, 1);
  await mkdir(dirname(join(dest, config)), { recursive: true });
  await copyFile(source, join(dest, config), constants.COPYFILE_EXCL);
  assert.deepEqual(await archives(dest), [save]);
}

const running = (child: ChildProcess) => child.exitCode === null && child.signalCode === null;
export class GameSession {
  private game?: ChildProcess;
  private relay?: ChildProcess;
  readonly client = new Client({ name: "wp7-scenario", version: "1" });
  constructor(readonly user: string) {}

  private args(action: string) {
    assert(this.game?.pid && running(this.game), "Owned game process exited");
    return [...shell, "-Action", action, "-GamePid", String(this.game.pid), "-UserDir", this.user];
  }
  window(action: "new-map" | "template" | "close" | "capture" | "pick-road" | "release-road" | "trial-enter" | "trial-leave") {
    const timeout = action.startsWith("trial-") ? 50000 : action === "new-map" ? 35000 : 20000;
    return promisify(execFile)("pwsh", this.args(action), { windowsHide: true, timeout });
  }
  async captureTip<T>(name: string, submit: () => Promise<T>) {
    const proc = spawn("pwsh", [...this.args("capture-tip"), "-BurstName", name], {
      stdio: ["ignore","pipe","inherit"], windowsHide: true,
    });
    const lines = createInterface({ input: proc.stdout });
    const ready = once(lines,"line");
    const done = once(proc,"close").then(([code]) => assert.equal(code,0,"Tip capture failed"));
    // Observe early failure while the single MCP call is in flight.
    void done.catch(() => undefined);
    const deadline = setTimeout(() => proc.kill(),20000);
    try {
      const [line] = await Promise.race([ready,done.then(() => { throw Error("Capture stopped before READY"); })]);
      assert.equal(line,"READY " + this.game?.pid);
      return await submit();
    } finally {
      try { await done; } finally { clearTimeout(deadline); lines.close(); }
    }
  }
  async loadSlot(save: Save, backups: Save[] = []) {
    assert(["edits-user","reload-user"].includes(basename(this.user)));
    const slot = await verifyStagedSlot(this.user, save, backups);
    await promisify(execFile)("pwsh", [...this.args("load-slot"), "-Slot", String(slot)], { windowsHide: true, timeout: 30000 });
  }
  async start(reloadSave?: Save) {
    await idle();
    await plainDirectory(this.user);
    if (reloadSave) assert.deepEqual(await archives(this.user), [reloadSave]);
    else assert.deepEqual(await readdir(this.user), [], "Existing user directory is not empty");
    const game = spawn(exe, ["-UserDir=" + this.user, "-windowed", "-ResX=1280", "-ResY=720", "-NOINI"],
      { cwd: dirname(exe), stdio: "ignore" });
    this.game = game;
    await once(game, "spawn");
    // Require evidence that this launch actually used -UserDir before connecting or navigating.
    await waitFor("private DSRecord directory", async () => {
      assert(running(game), "New game exited (possible Steam redirection)");
      try { await plainDirectory(join(this.user, "Saved", "DSRecord", "Mission")); return true; }
      catch (e) { if ((e as NodeJS.ErrnoException).code !== "ENOENT") throw e; }
    });
    assert.deepEqual(await archives(this.user), reloadSave ? [reloadSave] : [], "Unexpected archives before menu");
    const name = "alignment-wp7-" + randomUUID();
    const relay = spawn("pwsh", [...this.args("relay"), "-RelayName", name], { stdio: ["ignore", "pipe", "inherit"], windowsHide: true });
    this.relay = relay;
    let ready = "";
    relay.stdout.setEncoding("utf8").on("data", chunk => { ready += chunk; });
    let spawnError: Error | undefined;
    relay.on("error", e => { spawnError = e; });
    await waitFor("PID-bound bridge pipe", async () => {
      if (spawnError) throw spawnError;
      assert(running(game) && running(relay), "Bridge owner verification failed");
      if (ready.trim() === "READY " + game.pid) return true;
    }, 75000);
    await this.client.connect(new StdioClientTransport({
      command: process.execPath, args: [fileURLToPath(new URL("index.js", import.meta.url))],
      env: { ALIGNMENT_PIPE: "\\\\.\\pipe\\" + name, ALIGNMENT_SCREENSHOT_ROOT: join(dirname(exe), "ue4ss/Mods/AlignmentBridge/screenshots") },
    }));
    return game.pid;
  }
  async close() {
    try { await this.client.close(); }
    finally {
      if (this.relay && running(this.relay)) this.relay.kill();
      if (this.game?.pid && running(this.game)) {
        const game = this.game;
        try {
          await this.window("close");
          await waitFor("owned game to close", async () => running(game) ? undefined : true, 20000);
        } finally { game.unref(); }
      }
    }
  }
}
