import { Socket, createConnection } from "node:net";
import { TextDecoder } from "node:util";
import { helloOutput, toolEntries } from "./tools.js";

export const pipeName = "\\\\.\\pipe\\alignment-bridge-v1";
export const maxBytes = 4 * 1024 * 1024;
export const gameBuild = "5.8.4-58902052";
export const errorCodes = [
  "E_NOT_CONNECTED", "E_VERSION_MISMATCH", "E_WRITE_DISABLED", "E_BAD_PARAMS",
  "E_DESIGN_REVIEW_PENDING", "E_NOT_FOUND", "E_GAME_REJECTED", "E_NOT_APPLIED", "E_TIMEOUT",
  "E_GAME_STATE", "E_INTERNAL",
] as const;
export type ErrorCode = typeof errorCodes[number];
export const errorSchema = {
  type: "object", required: ["code", "message"], additionalProperties: false,
  properties: {
    code: { enum: [...errorCodes] }, message: { type: "string" },
    data: {
      description: "错误数据因操作而异。预览清理未核实时 recovery_required 为 true，recovery.save_operation_ids 列出已登记且可再次请求载入的检查点。",
      properties: {
        submitted: { type: "boolean" }, preview_entered: { type: "boolean" },
        cleanup_verified: { type: "boolean" }, inconsistent_road_ids: { type: "array", items: { type: "string" } },
        recovery_required: { type: "boolean" },
        recovery: { anyOf: [{ type: "string" }, { type: "object", required: ["save_operation_ids"],
          properties: { save_operation_ids: { type: "array", items: { type: "string" } } } }] },
        reload_operation_id: { type: "string", description: "E_GAME_STATE 时指向此前的重载操作，使用 operation_get 查询。" },
      },
    },
  },
};

export class RpcError extends Error {
  constructor(readonly code: ErrorCode, message: string, readonly data?: unknown) {
    super(message);
  }
}
export const disconnected = () => new RpcError("E_NOT_CONNECTED", "请先启动游戏并加载 AlignmentBridge");

export class LineReader {
  private parts: Buffer[] = [];
  private bytes = 0;
  private decoder = new TextDecoder("utf-8", { fatal: true });

  feed(chunk: Buffer, receive: (value: unknown) => void) {
    let start = 0;
    while (start < chunk.length) {
      const next = chunk.indexOf(10, start);
      const part = chunk.subarray(start, next < 0 ? chunk.length : next);
      this.bytes += part.length;
      if (this.bytes > maxBytes) throw new Error("NDJSON exceeds 4 MiB");
      if (part.length) this.parts.push(part);
      if (next < 0) break;
      const value: unknown = JSON.parse(this.decoder.decode(Buffer.concat(this.parts, this.bytes)));
      this.parts = [];
      this.bytes = 0;
      receive(value);
      start = next + 1;
    }
  }
}

export function line(value: unknown) {
  const frame = JSON.stringify(value);
  if (Buffer.byteLength(frame) > maxBytes) throw new RpcError("E_BAD_PARAMS", "请求或响应超过 4 MiB");
  return frame + "\n";
}

const writes = new Set(toolEntries.filter(([, spec]) => spec.write).map(([, spec]) => spec.method));

type Pending = { operationId?: string; resolve: (value: unknown) => void; reject: (error: Error) => void; timer: NodeJS.Timeout };

export class BridgeClient {
  private socket?: Socket;
  private ready = false;
  private connection?: Promise<void>;
  private timer?: NodeJS.Timeout;
  private disposed = false;
  private delay = 200;
  private nextId = 1;
  private operationPrefix = "";
  private readonly pending = new Map<number, Pending>();

  constructor(readonly path = pipeName) {}

  private connect(): Promise<void> {
    if (this.disposed) return Promise.reject(disconnected());
    if (this.ready) return Promise.resolve();
    if (this.connection) return this.connection;
    if (this.timer) return Promise.reject(disconnected());
    this.connection = new Promise<void>((resolve, reject) => {
      const socket = createConnection({ path: this.path });
      this.socket = socket;
      const reader = new LineReader();
      const deadline = setTimeout(() => socket.destroy(), 5000);
      socket.on("error", () => socket.destroy());
      socket.once("close", () => {
        clearTimeout(deadline);
        this.ready = false;
        this.socket = undefined;
        this.connection = undefined;
        for (const request of this.pending.values()) {
          clearTimeout(request.timer);
          request.reject(request.operationId ? new RpcError("E_NOT_CONNECTED", "连接中断，请查询操作回执",
            { operation_id: request.operationId, effect: "unknown" }) : disconnected());
        }
        this.pending.clear();
        reject(disconnected());
        if (!this.disposed) {
          this.timer = setTimeout(() => {
            this.timer = undefined;
            void this.connect().catch(() => undefined);
          }, this.delay);
          this.timer.unref();
          this.delay = Math.min(this.delay * 2, 10_000);
        }
      });
      socket.on("data", chunk => {
        try { reader.feed(chunk, value => this.receive(value)); }
        catch { socket.destroy(); }
      });
      socket.once("connect", async () => {
        try {
          const hello = helloOutput.parse(await this.send(socket, "bridge.hello", { protocol_version: 1 }, 5000));
          this.operationPrefix = hello.operation_prefix;
          if (socket.destroyed) return;
          clearTimeout(deadline);
          this.delay = 200;
          this.ready = true;
          resolve();
        } catch {
          socket.destroy();
        }
      });
    });
    return this.connection;
  }

  private receive(value: unknown) {
    if (typeof value !== "object" || value === null || Array.isArray(value)) throw new Error("invalid response");
    const reply = value as Record<string, unknown>;
    if (reply.jsonrpc !== "2.0" || typeof reply.id !== "number" || ("error" in reply) === ("result" in reply)) {
      throw new Error("invalid response envelope");
    }
    const request = this.pending.get(reply.id);
    if (!request) return;
    clearTimeout(request.timer);
    this.pending.delete(reply.id);
    const recovery = request.operationId ? { operation_id: request.operationId, effect: "unknown" } : undefined;
    if ("error" in reply) {
      const error = reply.error as { code?: ErrorCode; message?: unknown; data?: unknown } | null;
      if (error?.code && errorCodes.includes(error.code) && typeof error.message === "string") {
        const data = recovery && !(error.data as { operation_id?: string })?.operation_id
          ? { ...error.data as object, ...recovery } : error.data;
        request.reject(new RpcError(error.code, error.message, data));
      } else request.reject(new RpcError("E_INTERNAL", "桥接返回了无效的错误对象", recovery));
    } else if (request.operationId && (reply.result as { operation_id?: string })?.operation_id !== request.operationId) {
      request.reject(new RpcError("E_INTERNAL", "桥接写入回执的操作 ID 不匹配", recovery));
    } else request.resolve(reply.result);
  }

  private send(socket: Socket, method: string, params: unknown, timeout: number) {
    const id = this.nextId++;
    const operationId = writes.has(method) && !(params as { dry_run?: boolean }).dry_run ? this.operationPrefix + id : undefined;
    const frame = line({ jsonrpc: "2.0", id, method, params });
    return new Promise<unknown>((resolve, reject) => {
      const timer = setTimeout(() => {
        this.pending.delete(id);
        reject(new RpcError("E_TIMEOUT", "桥接请求超时", operationId ? { operation_id: operationId, effect: "unknown" } : undefined));
        socket.destroy();
      }, timeout);
      this.pending.set(id, { resolve, reject, timer, operationId });
      socket.write(frame);
    });
  }

  async request(method: string, params: unknown, timeout = 5000) {
    await this.connect();
    if (!this.socket || !this.ready) throw disconnected();
    return this.send(this.socket, method, params, timeout);
  }

  close() {
    this.disposed = true;
    clearTimeout(this.timer);
    this.socket?.destroy();
  }
}

