import { writeFileSync } from "node:fs";
import { toolEntries, helloInput, helloOutput, schemas } from "./tools.js";

const methods = Object.fromEntries([
  ["bridge.hello", { params: schemas(helloInput), result: schemas(helloOutput) }],
  ...toolEntries.map(([tool, spec]) => [spec.method, {
    tool, write: spec.write, params: schemas(spec.input), result: schemas(spec.output),
  }]),
]);
const doc = { protocol_version: 1, methods };
writeFileSync(new URL("../../../docs/protocol-schemas.json", import.meta.url), JSON.stringify(doc, null, 2) + "\n");
