import { randomUUID } from "node:crypto";
import { createServer, type Socket } from "node:net";
import { mkdtempSync, readFileSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { resolve, join } from "node:path";
import { LineReader, RpcError, pipeName, line, gameBuild } from "../rpc.js";
import { helloInput, toolEntries } from "../tools.js";
import { MockGame } from "./state.js";
import { productVersion } from "../product-version.js";

const pipeArg = process.argv.indexOf("--pipe");
const path = (pipeArg >= 0 ? process.argv[pipeArg + 1] : process.env.ALIGNMENT_PIPE) || pipeName;
const screenshotRoot = process.env.ALIGNMENT_SCREENSHOT_ROOT ? resolve(process.env.ALIGNMENT_SCREENSHOT_ROOT) : mkdtempSync(join(tmpdir(), "alignment-mock-"));
const screenshot = join(screenshotRoot, "alignment-mock.png");
writeFileSync(screenshot, Buffer.from("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+a0WQAAAAASUVORK5CYII=", "base64"));
const contracts: Record<string, { levels: string[]; features: string[] }> = JSON.parse(
  readFileSync(process.env.ALIGNMENT_MOCK_CONTRACTS ?? new URL("../../../bridge/build-contracts.json", import.meta.url), "utf8"),
);
const legacyFixture = "88f4b97770fdda3aa11859eb2d37fa1b301c2902a153ed147dae527c3b797402";
if (!process.env.ALIGNMENT_MOCK_CONTRACTS && !process.env.ALIGNMENT_MOCK_EXE_SHA256) {
  contracts[legacyFixture] = { levels: ["MapLevel05"], features: [
    "traffic_verify", "road_create", "road_diverge", "road_delete", "edit_undo", "game_save",
  ] };
}
const digest = process.argv.includes("--unverified-build") ? "0".repeat(64) :
  process.env.ALIGNMENT_MOCK_EXE_SHA256 ?? legacyFixture;
const game = new MockGame(
  process.argv.includes("--allow-write"), screenshot,
  {
    digest, contract: Object.hasOwn(contracts, digest) ? contracts[digest] : undefined,
    inLevel: !process.argv.includes("--outside-level"),
    map: process.env.ALIGNMENT_MOCK_MAP,
    editorBusy: process.argv.includes("--editor-busy"),
    feedbackMethod: process.env.ALIGNMENT_MOCK_FEEDBACK_METHOD,
    partialRampUndo: process.env.ALIGNMENT_MOCK_PARTIAL_RAMP_UNDO === "1",
    rejectMethod: process.env.ALIGNMENT_MOCK_REJECT_METHOD,
    notAppliedMethod: process.env.ALIGNMENT_MOCK_NOT_APPLIED_METHOD,
    incompleteReload: process.env.ALIGNMENT_MOCK_INCOMPLETE_RELOAD === "1",
  },
);
let client: Socket | undefined;
const server = createServer(socket => {
  if (client) { socket.destroy(); return; }
  client = socket;
  const reader = new LineReader();
  let ready = false;
  const prefix = "op-" + randomUUID() + "-";
  let lastWrite = -1;
  socket.on("error", () => socket.destroy());
  socket.once("close", () => { client = undefined; });
  socket.on("data", data => {
    try {
      reader.feed(data, value => {
        if (!value || typeof value !== "object" || Array.isArray(value)) throw new Error("invalid request frame");
        const { jsonrpc, id, method, params } = value as Record<string, unknown>;
        if (jsonrpc !== "2.0" || !Number.isSafeInteger(id) || typeof method !== "string") throw new Error("invalid request envelope");
        const reply = { jsonrpc: "2.0", id };
        try {
          if (method === "bridge.hello" && !ready) {
            if (!helloInput.safeParse(params).success) throw new RpcError("E_BAD_PARAMS", "握手参数无效");
            ready = true;
            socket.write(line({ ...reply, result: {
              protocol_version: 1, operation_prefix: prefix, bridge_version: productVersion, product_version: productVersion,
              game_build: gameBuild, capabilities: game.capabilities(false),
            } }));
            return;
          }
          const spec = toolEntries.find(([, tool]) => tool.method === method)?.[1];
          if (!ready || !spec) throw new RpcError("E_BAD_PARAMS", "握手未完成或方法未知");
          const input = spec.input.safeParse(params ?? {});
          if (!input.success) throw new RpcError("E_BAD_PARAMS", "方法参数无效", input.error.issues);
          const args = input.data as Record<string, unknown>;
          if (spec.write && !args.dry_run) {
            if (Number(id) <= lastWrite) throw new RpcError("E_BAD_PARAMS", "写入序号已使用");
            lastWrite = Number(id);
          }
          const body = game.dispatch(method, args, prefix + id);
          const result = spec.output.parse(method === "game.status" ?
            { ...body as Record<string, unknown>, product_version: productVersion } : body);
          if (spec.write && !args.dry_run && method === process.env.ALIGNMENT_MOCK_LOSE_REPLY) return;
          socket.write(line({ ...reply, result }));
        } catch (error) {
          const e = error instanceof RpcError ? error : new RpcError("E_INTERNAL", "模拟桥接处理失败");
          socket.write(line({ ...reply, error: { code: e.code, message: e.message, data: e.data } }));
        }
      });
    } catch { socket.destroy(); }
  });
});
server.on("error", error => { console.error(error.message); process.exitCode = 1; });
server.listen(path, () => console.log(JSON.stringify({ pipe: path, screenshot_root: screenshotRoot })));

