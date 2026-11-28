// Archived phase acceptance script.
// Stdio client for the independent agent. Supply one MCP call as JSON per line.
// The host prepares the isolated map and PID-bound relay with wp2-session.ps1.
import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import { appendFile, mkdir, writeFile } from "node:fs/promises";
import { createRequire } from "node:module";
import { basename, join } from "node:path";
import { createInterface } from "node:readline";
import { attachTestSession, expectedHash, repo } from "../src/mcp-server/dist/wp7-session.js";

const require = createRequire(new URL("../src/mcp-server/package.json", import.meta.url));
const { CallToolResultSchema } = require("@modelcontextprotocol/sdk/types.js");

const flags = process.argv.slice(2);
assert(flags.length === 0 || (flags.length === 1 && flags[0] === "--timeout-first-create"));
const timeoutFirstCreate = flags.length === 1;
const { pid, user, client } = await attachTestSession("alignment-wp7-independent-agent", timeoutFirstCreate);
const hostId = randomUUID();
const folder = join(repo, "evidence/mcp3/WP7", basename(user), "agent-" + hostId);
await mkdir(folder, { recursive: true });
const record = event => appendFile(join(folder, "calls.jsonl"),
  JSON.stringify({ time: new Date().toISOString(), ...event }) + "\n");
let sequence = 0;
try {
  const { tools } = await client.listTools();
  const names = new Set(tools.map(tool => tool.name));
  await writeFile(join(folder, "tools.json"), JSON.stringify(tools, null, 2) + "\n", { flag: "wx" });
  await record({ event: "start", hostId, pid, profile: basename(user), build: expectedHash, timeoutFirstCreate });
  console.log(JSON.stringify({ ready: true, tools: [...names], input: { name: "game_status", arguments: {} } }));
  for await (const line of createInterface({ input: process.stdin, crlfDelay: Infinity, terminal: false })) {
    if (!line.trim()) continue;
    const id = ++sequence;
    try {
      const command = JSON.parse(line);
      if (command.describe && Object.keys(command).length === 1) {
        const tool = tools.find(item => item.name === command.describe);
        assert(tool, "Unknown MCP tool");
        console.log(JSON.stringify(tool));
        continue;
      }
      const { name, arguments: args = {} } = command;
      assert(names.has(name), "Unknown MCP tool");
      assert(args && typeof args === "object" && !Array.isArray(args), "Expected argument object");
      assert(Object.keys(command).every(k => k === "name" || k === "arguments"), "Unexpected input field");
      await record({ event: "request", id, name, arguments: args });
      const result = await client.callTool({ name, arguments: args }, CallToolResultSchema, { timeout: 65000 });
      const content = [];
      for (const [index, block] of result.content.entries()) {
        if (block.type === "image") {
          assert.equal(block.mimeType, "image/png");
          const file = "img_" + id + "_" + index + ".png";
          await writeFile(join(folder, file), Buffer.from(block.data, "base64"), { flag: "wx" });
          content.push({ type: "image", mimeType: block.mimeType, file });
        } else content.push(block);
      }
      const reply = { ...result, content };
      await record({ event: "response", id, name, result: reply });
      console.log(JSON.stringify({ id, ...reply }));
    } catch (error) {
      const message = String(error);
      await record({ event: "error", id, message });
      console.log(JSON.stringify({ id, client_error: message }));
    }
  }
} finally {
  await client.close();
  await record({ event: "end", hostId });
}
