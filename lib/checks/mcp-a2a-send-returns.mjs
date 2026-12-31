// Usage: node mcp-a2a-send-returns.mjs <path to the bridge's dist/index.js>
import assert from "node:assert/strict";
import { mkdtempSync } from "node:fs";
import { createServer } from "node:http";
import { tmpdir } from "node:os";
import { join } from "node:path";

const { PeerClient } = await import(process.argv[2]);

const task = (state) => ({ id: "task-1", contextId, status: { state } });
let held;
let contextId;
const server = createServer(async (req, res) => {
  if (req.method === "GET") {
    const card = {
      name: "peer",
      description: "",
      version: "1",
      capabilities: { streaming: false },
      defaultInputModes: [],
      defaultOutputModes: [],
      skills: [],
      supportedInterfaces: [
        { url: `http://${req.headers.host}/`, protocolBinding: "JSONRPC", protocolVersion: "1.0" },
      ],
    };
    res.setHeader("Content-Type", "application/json").end(JSON.stringify(card));
    return;
  }
  let body = "";
  for await (const chunk of req) body += chunk;
  const { id, method, params } = JSON.parse(body);
  const reply = (result) =>
    res.setHeader("Content-Type", "application/json").end(JSON.stringify({ jsonrpc: "2.0", id, result }));
  if (method === "ListTasks") {
    assert.equal(params.contextId, contextId);
    reply({ tasks: [task("TASK_STATE_SUBMITTED")], nextPageToken: "", pageSize: 50, totalSize: 1 });
    return;
  }
  assert.equal(method, "SendMessage");
  contextId = params.message.contextId;
  held = () => reply({ task: task("TASK_STATE_COMPLETED") });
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

// The send returns while the peer still holds its answer, and the answer follows.
const { result, answer } = await peers.sendMessage(url, { text: "x" });
assert.equal(result.id, "task-1");
assert.equal(result.status.state, 1);
held();
assert.equal((await answer).status.state, 3);
server.close();
