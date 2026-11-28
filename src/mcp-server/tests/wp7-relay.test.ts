import { spawn, type ChildProcess } from "node:child_process";
import { randomUUID } from "node:crypto";
import { once } from "node:events";
import { createServer, type Socket } from "node:net";
import { setTimeout as wait } from "node:timers/promises";
import { fileURLToPath } from "node:url";
import { expect, test } from "vitest";
import { BridgeClient, LineReader } from "../src/rpc.js";

test.skipIf(process.platform !== "win32")("WP7 relay recovers from a timed-out client and upstream EOF, and rejects a replacement PID", async () => {
  const local = "wp7-test-" + randomUUID(), upstream = "wp7-test-" + randomUUID();
  const pipe = (name: string) => "\\\\.\\pipe\\" + name;
  const client = new BridgeClient(pipe(local));
  const sockets = new Set<Socket>();
  const methods: string[] = [];
  const backend = createServer(socket => {
    sockets.add(socket);
    socket.on("close",() => sockets.delete(socket));
    socket.on("error",() => socket.destroy());
    const reader = new LineReader();
    socket.on("data",chunk => reader.feed(chunk, value => {
      const {id,method} = value as {id:number,method:string};
      methods.push(method);
      if (method === "stall") return;
      if (method === "drop") { socket.destroy(); return; }
      const result = method === "bridge.hello" ?
        { protocol_version:1,operation_prefix:"fixture-",bridge_version:"fixture",product_version:"fixture",game_build:"fixture",capabilities:[] } : { method };
      socket.write(JSON.stringify({jsonrpc:"2.0",id,result}) + "\n");
    }));
  });
  let relay: ChildProcess | undefined, replacement: ChildProcess | undefined;
  try {
    backend.listen(pipe(upstream));
    await once(backend,"listening");
    const env = { ...process.env, WP7_SRC:fileURLToPath(new URL("../../../tools/Wp7Relay.cs",import.meta.url)),
      WP7_LOCAL:local, WP7_UPSTREAM:upstream, WP7_OWNER:String(process.pid) };
    relay = spawn("pwsh",["-NoLogo","-NoProfile","-NonInteractive","-Command",
      "$ErrorActionPreference='Stop'; Add-Type -Path $env:WP7_SRC; [void][Wp7Relay]::Run($env:WP7_LOCAL,$env:WP7_UPSTREAM,(Get-Process -Id $env:WP7_OWNER)).GetAwaiter().GetResult()"],
      {env,windowsHide:true});
    let stderr = "";
    relay.stderr!.on("data",chunk => { stderr += chunk; });
    const exited = once(relay,"exit");
    const [ready] = await Promise.race([once(relay.stdout!,"data"),exited.then(() => { throw Error(stderr); })]);
    expect(String(ready).trim()).toBe("READY " + process.pid);
    await expect(client.request("stall",{},100)).rejects.toMatchObject({code:"E_TIMEOUT"});
    const nextRead = async () => {
      for (let i=0; i<100; i++) {
        try { return await client.request("read",{}); }
        catch (e) { if ((e as {code?:string}).code !== "E_NOT_CONNECTED") throw e; }
        await wait(50);
      }
      throw Error("Relay failed to reconnect");
    };
    expect(await nextRead()).toEqual({method:"read"});
    await expect(client.request("drop",{})).rejects.toMatchObject({code:"E_NOT_CONNECTED"});
    expect(await nextRead()).toEqual({method:"read"});
    expect(methods).toEqual(["bridge.hello","stall","bridge.hello","read","drop","bridge.hello","read"]);

    const closed = once(backend,"close");
    backend.close();
    client.close();
    await closed;
    replacement = spawn(process.execPath,["-e",
      "require('node:net').createServer(s => s.on('data', () => process.stdout.write('received'))).listen(process.env.WP7_FAKE)"],
      {env:{...process.env,WP7_FAKE:pipe(upstream)},windowsHide:true});
    let forwarded = "";
    replacement.stdout!.on("data",chunk => { forwarded += chunk; });
    const [code] = await exited;
    expect(code).not.toBe(0);
    expect(stderr).toContain("Bridge pipe belongs to another process");
    expect(forwarded).toBe("");
  } finally {
    client.close();
    relay?.kill();
    replacement?.kill();
    for (const socket of sockets) socket.destroy();
    if (backend.listening) backend.close();
  }
},30000);
