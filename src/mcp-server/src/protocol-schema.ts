import { readFileSync, writeFileSync } from "node:fs";
import { baseToolNames, toolEntries, helloInput, helloOutput, schemas } from "./tools.js";
import { errorSchema } from "./rpc.js";

const contracts = JSON.parse(readFileSync(new URL("../../bridge/build-contracts.json", import.meta.url), "utf8")) as
  Record<string, { features: string[] }>;
const releaseTools = new Set([...baseToolNames, ...Object.values(contracts).flatMap(entry => entry.features)]);

const methods = Object.fromEntries([
  ["bridge.hello", { params: schemas(helloInput), result: schemas(helloOutput) }],
  ...toolEntries.filter(([tool]) => releaseTools.has(tool)).map(([tool, spec]) => [spec.method, {
    tool, write: spec.write, params: schemas(spec.input), result: schemas(spec.output),
  }]),
]);
const doc = { protocol_version: 1, error: errorSchema, methods };
writeFileSync(new URL("../../../docs/protocol-schemas.json", import.meta.url), JSON.stringify(doc, null, 2) + "\n");
