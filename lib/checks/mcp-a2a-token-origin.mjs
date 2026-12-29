// Usage: node mcp-a2a-token-origin.mjs <path to the bridge's dist/index.js>
import assert from "node:assert/strict";
import { createServer } from "node:http";

const { createA2AFetch } = await import(process.argv[2]);
const base = { token: "t", maxRetries: 0, userAgent: "check" };

// The token goes out only when scheme, host and port all match a declared peer.
const sent = async (url) => {
  let header;
  const fetch = async (_input, init) => {
    header = init.headers.get("Authorization");
    return new Response();
  };
  await createA2AFetch({ ...base, peers: ["https://peer.example:8443/a2a/agent"], fetch })(url);
  return header;
};
assert.equal(await sent("https://PEER.example:8443/another/path"), "Bearer t");
for (const url of [
  "https://other.example:8443/a2a/agent",
  "https://peer.example.other.example:8443/a2a/agent",
  "https://peer.example:9443/a2a/agent",
  "http://peer.example:8443/a2a/agent",
]) {
  assert.equal(await sent(url), null, url);
}

// A redirect from a declared peer to another origin arrives without the token.
const listen = (handler) =>
  new Promise((resolve) => {
    const server = createServer(handler).listen(0, "127.0.0.1", () => resolve(server));
  });
const address = (server) => `http://127.0.0.1:${server.address().port}/`;
let atDeclared;
let atOther = "not called";
const other = await listen((req, res) => {
  atOther = req.headers.authorization;
  res.end();
});
const declared = await listen((req, res) => {
  atDeclared = req.headers.authorization;
  res.writeHead(307, { location: address(other) }).end();
});
await createA2AFetch({ ...base, peers: [address(declared)] })(address(declared));
assert.equal(atDeclared, "Bearer t");
assert.equal(atOther, undefined);
declared.close();
other.close();
