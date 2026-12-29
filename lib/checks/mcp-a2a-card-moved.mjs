// Usage: node mcp-a2a-card-moved.mjs <path to the bridge's dist/index.js>
import assert from "node:assert/strict";
import { mkdtempSync } from "node:fs";
import { createServer } from "node:http";
import { tmpdir } from "node:os";
import { join } from "node:path";

const { PeerClient } = await import(process.argv[2]);

let path = "/first/";
const calls = [];
const server = createServer((req, res) => {
  const origin = `http://${req.headers.host}`;
  if (req.method === "GET") {
    const card = {
      name: "peer",
      description: "",
      version: "1",
      capabilities: {},
      defaultInputModes: [],
      defaultOutputModes: [],
      skills: [],
      supportedInterfaces: [{ url: origin + path, protocolBinding: "JSONRPC", protocolVersion: "1.0" }],
    };
    res.setHeader("Content-Type", "application/json").end(JSON.stringify(card));
    return;
  }
  calls.push(req.url);
  req.resume();
  res.statusCode = req.url === path ? 200 : 403;
  res.end(JSON.stringify({ served: req.url }));
});
await new Promise((resolve) => server.listen(0, "127.0.0.1", resolve));
const url = `http://127.0.0.1:${server.address().port}`;
const peers = new PeerClient({
  configuredPeers: [url],
  daemonUrl: url,
  maxRetries: 0,
  stateDir: mkdtempSync(join(tmpdir(), "a2a-")),
  userAgent: "check",
});
await peers.refreshKnownPeers();
assert.deepEqual(await peers.rawRpc(url, "m", {}), { served: "/first/" });

// The peer moves while the process runs: the refused request is repeated once at the new address.
path = "/second/";
assert.deepEqual(await peers.rawRpc(url, "m", {}), { served: "/second/" });
assert.deepEqual(calls, ["/first/", "/first/", "/second/"]);

// A refusal at an address that did not change stays a refusal, without a second request.
calls.length = 0;
server.removeAllListeners("request");
server.on("request", (req, res) => {
  if (req.method === "GET") {
    res.statusCode = 503;
    res.end();
    return;
  }
  calls.push(req.url);
  req.resume();
  res.statusCode = 403;
  res.end();
});
await assert.rejects(peers.rawRpc(url, "m", {}), /403/);
assert.deepEqual(calls, ["/second/"]);
server.close();
