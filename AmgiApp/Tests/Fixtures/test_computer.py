"""Stands for the helper on a computer while the tours run. It knows only a few
fixed answers, but its messages are locked in the same way. The key is no
secret: it opens nothing but this."""

import json
import os
import sys
from http.server import BaseHTTPRequestHandler, HTTPServer

from cryptography.hazmat.primitives.ciphers.aead import AESGCM

KEY = AESGCM(bytes(range(32)))
ANSWERS = {
    "explain": "This is the **policy gradient**. It says how to change the weights so that good actions come more often.\n\n"
               "- $\\theta$ are the weights of the policy.\n- $G_t$ is the return after step $t$.\n- $\\alpha$ is the step size.\n\n"
               "$$\\theta \\leftarrow \\theta + \\alpha\\, G_t \\nabla_\\theta \\log \\pi_\\theta(a_t \\mid s_t)$$\n\nIt needs no model of the world.",
    "solve": "1. Write down the return: $G_0 = r_1 + \\gamma r_2$\n2. Put in the numbers: $G_0 = 1 + 0.9 \\cdot 2$\n\n$$G_0 = 2.8$$",
    "own": "Think of a robot that throws a ball. After a good throw, $\\pi_\\theta(a \\mid s)$ goes up for what it just did.",
}


class Door(BaseHTTPRequestHandler):
    def do_POST(self):
        body = self.rfile.read(int(self.headers["Content-Length"]))
        try:
            question = json.loads(KEY.decrypt(body[:12], body[12:], b"amgi question"))
        except Exception:
            return self.reply(403)
        task = question["task"]
        print(task, len(question["pictures"]), "pictures,", len(question["earlier"]), "earlier", flush=True)
        if task == "hello":
            found = {"answer": "test", "programs": ["claude", "chatgpt", "gemini"]}
        elif task == "read":
            found = {"formulas": ["G_t"] * len(question["pictures"])}
        else:
            found = {"answer": ANSWERS[task], "who": question.get("who", "claude")}
        nonce = os.urandom(12)
        self.reply(200, nonce + KEY.encrypt(nonce, json.dumps(found).encode(), b"amgi answer " + question["id"].encode()))

    def reply(self, code, body=b""):
        self.send_response(code)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *_):
        pass


HTTPServer(("127.0.0.1", int(sys.argv[1])), Door).serve_forever()
