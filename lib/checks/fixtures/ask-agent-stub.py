import http.server, json, pathlib, re, socket, socketserver, sys

work = pathlib.Path(sys.argv[1])
envelope = json.dumps({
    "status": "ok", "outcome": "Found one task.", "ids": ["12"],
    "items": [{"id": 12, "title": "Sample"}], "readback": None, "error": None,
})
missing_readback = json.dumps({
    "status": "ok", "outcome": "Found one task.", "ids": ["12"],
    "items": [{"id": 12, "title": "Sample"}], "error": None,
})
readback_bad = json.dumps({
    "status": "ok", "outcome": "Found one task.", "ids": ["12"],
    "items": [{"id": 12, "title": "Sample"}],
    "readback": {"comment_id": "13507", "done": "false"}, "error": None,
})
readback_good = json.dumps({
    "status": "ok", "outcome": "Found one task.", "ids": ["12"],
    "items": [{"id": 12, "title": "Sample"}],
    "readback": {"comment_id": 13507, "done": False}, "error": None,
})
readback_text_id = json.dumps({
    "status": "ok", "outcome": "Found one task.", "ids": ["12"],
    "items": [{"id": 12, "title": "Sample"}],
    "readback": {"issue_id": "VIZZY-12", "done": False}, "error": None,
})
replies = {
    "hello world": "mock reply", "envelope": envelope,
    "missing-readback": missing_readback, "prose": "Done.",
    "limit": "I read 20 of the 21 tasks so far.",
    "readback-bad": readback_bad, "readback-good": readback_good,
    "readback-text-id": readback_text_id,
}
loopback = socket.inet_ntoa(socket.INADDR_LOOPBACK.to_bytes(4, "big"))

class Server(http.server.HTTPServer):
    def server_bind(self):
        socketserver.TCPServer.server_bind(self)
        self.server_name, self.server_port = self.server_address[:2]

class Handler(http.server.BaseHTTPRequestHandler):
    def do_POST(self):
        raw = self.rfile.read(int(self.headers["content-length"]))
        request = json.loads(raw)
        with (work / "requests.jsonl").open("a") as log:
            log.write(json.dumps(request) + "\n")
        content = request["messages"][0]["content"].splitlines()
        if self.path != "/v1/chat/completions":
            status = 400
            payload = {"error": {"message": "unexpected request path"}}
        elif self.headers.get("authorization") != "Bearer local":
            status = 401
            payload = {"error": {"message": "missing or unexpected bearer token"}}
        elif (
            request["model"] not in ("agent-demo", "agent-demo-clerk")
            or len(content) != 2
            # The caller excludes "[" so the pattern cannot backtrack polynomially.
            or re.fullmatch(
                r"\[caller: [^;\[]+; request: [0-9]+-[0-9]+-[0-9]+\]",
                content[0],
            ) is None
            or content[1] not in (*replies, "rate-limit")
        ):
            status = 400
            payload = {"error": {"message": "unexpected request body"}}
        elif content[-1] == "rate-limit":
            status = 429
            payload = {"error": {"message": "rate limited"}}
        else:
            status = 200
            finish = "length" if content[1] == "limit" else "stop"
            payload = {"choices": [{"message": {"content": replies[content[1]]}, "finish_reason": finish}]}
        body = json.dumps(payload).encode()
        self.send_response(status)
        self.send_header("content-type", "application/json")
        self.send_header("content-length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass

server = Server((loopback, 0), Handler)
(work / "address").write_text(loopback)
(work / "port").write_text(str(server.server_port))
server.serve_forever()
