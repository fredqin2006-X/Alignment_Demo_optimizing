import { Server } from "@modelcontextprotocol/sdk/server/index.js";
import { StdioServerTransport } from "@modelcontextprotocol/sdk/server/stdio.js";
import { CallToolRequestSchema, ListToolsRequestSchema, type CallToolResult } from "@modelcontextprotocol/sdk/types.js";
import { readFile, stat } from "node:fs/promises";
import { isAbsolute } from "node:path";
import { BridgeClient, RpcError, errorCodes, maxBytes, pipeName } from "./rpc.js";
import { baseToolNames, schemas, toolEntries } from "./tools.js";
import { productVersion } from "./product-version.js";

const screenshotRoot = process.env.ALIGNMENT_SCREENSHOT_ROOT;
const pngSignature = Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]);
const bridge = new BridgeClient(process.env.ALIGNMENT_PIPE ?? pipeName);
const server = new Server({ name: "alignment-mcp", version: productVersion }, { capabilities: { tools: {} } });
// MCP clients validate structuredContent on error replies as well as successes.
const errorSchema = {
  type: "object", required: ["code", "message"], additionalProperties: false,
  properties: { code: { enum: [...errorCodes] }, message: { type: "string" }, data: {} },
};

function failure(error: RpcError): CallToolResult {
  const details = { code: error.code, message: error.message, data: error.data };
  return { content: [{ type: "text", text: error.code === "E_GAME_REJECTED" ? error.message : JSON.stringify(details) }], isError: true, structuredContent: details };
}

async function readScreenshot(path: string) {
  const { realpath } = await import("node:fs/promises");
  const { relative, sep } = await import("node:path");
  if (!isAbsolute(path) || !screenshotRoot) throw new RpcError("E_INTERNAL", "请设置 ALIGNMENT_SCREENSHOT_ROOT");
  const file = await realpath(path);
  const local = relative(await realpath(screenshotRoot), file);
  if (local === ".." || local.startsWith(".." + sep) || isAbsolute(local) || !file.toLowerCase().endsWith(".png")) {
    throw new RpcError("E_INTERNAL", "截图路径不在配置目录内");
  }
  const info = await stat(file);
  if (!info.isFile() || info.size > maxBytes) throw new RpcError("E_INTERNAL", "截图超过 4 MiB 或不是普通文件");
  const bytes = await readFile(file);
  if (!bytes.subarray(0, 8).equals(pngSignature) || bytes.length > maxBytes) {
    throw new RpcError("E_INTERNAL", "截图不是受支持的 PNG");
  }
  return bytes.toString("base64");
}

server.setRequestHandler(ListToolsRequestSchema, async () => {
  let available = baseToolNames;
  try {
    available = new Set((await bridge.request("game.status", {}) as { capabilities: string[] }).capabilities);
  } catch {
    // A disconnected client can discover the standard read tools and obtain connection errors.
  }
  const entries = toolEntries.filter(([name]) => available.has(name));
  return { tools: entries.map(([name, spec]) => ({
    name,
    description: spec.description + (spec.write && (spec.method.startsWith("vehicle_trial.") || name === "game_reload_checkpoint") ? "。需要 allow_write。" :
      spec.write ? "。写操作需要 allow_write，dry_run 只检查接入前提。review_state 为 pending 时先读回并修正，勿原地重建。交付前必须调用 design_review。" : "。"),
    inputSchema: { ...schemas(spec.input), type: "object" as const },
    outputSchema: { type: "object" as const, anyOf: [schemas(spec.output), errorSchema] },
    annotations: { readOnlyHint: name !== "feedback_ack" && !spec.write && (!name.startsWith("camera_") || name === "camera_get") },
  })) };
});

server.setRequestHandler(CallToolRequestSchema, async ({ params }) => {
  const spec = toolEntries.find(([name]) => name === params.name)?.[1];
  if (!spec) return failure(new RpcError("E_BAD_PARAMS", "未知工具"));
  const input = spec.input.safeParse(params.arguments ?? {});
  if (!input.success) return failure(new RpcError("E_BAD_PARAMS", "工具参数无效", input.error.issues));
  try {
    const longJob = spec.method === "edit.undo" || spec.method === "game.reload_checkpoint";
    const timeout = longJob ? 55_000 : spec.write ? 30_000 : 5000;
    const response = await bridge.request(spec.method, input.data, timeout);
    const output = spec.output.safeParse(response);
    if (!output.success) {
      const operation_id = (response as { operation_id?: string })?.operation_id;
      return failure(new RpcError("E_INTERNAL", "桥接返回值不符合协议",
        operation_id ? { operation_id, effect: "unknown", issues: output.error.issues } : output.error.issues));
    }
    const body = output.data as Record<string, unknown>;
    if (spec.write && (params.arguments?.dry_run === true) !== (body.dry_run === true)) {
      return failure(new RpcError("E_INTERNAL", "桥接回执与请求的 dry_run 状态不符"));
    }
    let text = JSON.stringify(body);
    if (body.effect === "partial") text = "操作部分生效（effect=partial）\n" + text;
    if (body.review_state === "pending" && Array.isArray(body.feedback)) {
      const alerts = body.feedback.filter(row => row.actionable).map(row => {
        const ids = row.road_id ?? Object.keys(row.road_versions).join("、");
        return (ids ? "道路 " + ids + "　" : "") + row.message;
      });
      text = ["游戏反馈（已生效，待处理）：", ...alerts, text].join("\n");
    }
    const result: CallToolResult = { content: [{ type: "text", text }], structuredContent: body };
    if (params.name === "view_screenshot") {
      result.content.push({ type: "image", data: await readScreenshot(body.path as string), mimeType: "image/png" });
    }
    return result;
  } catch (error) {
    return failure(error instanceof RpcError ? error : new RpcError("E_INTERNAL", error instanceof Error ? error.message : "桥接请求失败"));
  }
});

const transport = new StdioServerTransport();
process.stdin.once("end", () => bridge.close());
server.onclose = () => bridge.close();
await server.connect(transport);

