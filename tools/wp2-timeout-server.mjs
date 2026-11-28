// Exercise the production stdio server with a short client-side deadline for a single real create.
import {BridgeClient} from "../src/mcp-server/dist/rpc.js";
const request = BridgeClient.prototype.request;
BridgeClient.prototype.request = function(method, params, timeout) {
  return request.call(this, method, params, method === "road.create" && !params.dry_run ? 250 : timeout);
};
await import("../src/mcp-server/dist/index.js");
