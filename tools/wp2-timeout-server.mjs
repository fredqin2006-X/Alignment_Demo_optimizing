// Archived phase acceptance script.
// Exercise the production stdio server with a short client-side deadline for a single real create.
import {BridgeClient} from "../src/mcp-server/dist/rpc.js";
const request = BridgeClient.prototype.request;
let firstCreate = true;
BridgeClient.prototype.request = function(method, params, timeout) {
  if (firstCreate && method === "road.create" && !params.dry_run) {
    firstCreate = false;
    return request.call(this, method, params, 250);
  }
  return request.call(this, method, params, timeout);
};
await import("../src/mcp-server/dist/index.js");
