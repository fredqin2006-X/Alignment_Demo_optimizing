// Copy to the acceptance kit beside the frozen dist and its npm dependencies.
import { appendFile, readFile } from "node:fs/promises";
import { fileURLToPath } from "node:url";
import { Client } from "@modelcontextprotocol/sdk/client/index.js";
import { StdioClientTransport } from "@modelcontextprotocol/sdk/client/stdio.js";
import { CallToolResultSchema } from "@modelcontextprotocol/sdk/types.js";

const [name, input] = process.argv.slice(2);
if (!name) throw new Error("Usage: node mcp.mjs list | <tool> [JSON | @file.json]");
const params = input?.startsWith("@") ? JSON.parse(await readFile(input.slice(1), "utf8")) : JSON.parse(input ?? "{}");
const connection = JSON.parse(await readFile(new URL("connection.json", import.meta.url), "utf8"));
const transport = new StdioClientTransport({
  command: process.execPath, args: [fileURLToPath(new URL("dist/index.js", import.meta.url))],
  env: { ALIGNMENT_PIPE: connection.pipe, ALIGNMENT_SCREENSHOT_ROOT: connection.screenshot_root },
});
const client = new Client({ name: "alignment-independent-acceptance", version: "1" });
let result;
try {
  await client.connect(transport);
  result = name === "list" ? await client.listTools() :
    await client.callTool({ name, arguments: params }, CallToolResultSchema, { timeout: 65000 });
} catch (error) {
  result = { host_error: { code: error.code ?? null, message: error.message } };
} finally {
  await client.close();
}
await appendFile(new URL("receipts.jsonl", import.meta.url), JSON.stringify({
  utc: new Date().toISOString(), name, arguments: params, server: client.getServerVersion(), result,
}) + "\n");
console.log(JSON.stringify(result));
if (result.host_error || result.isError) process.exitCode = 1;
