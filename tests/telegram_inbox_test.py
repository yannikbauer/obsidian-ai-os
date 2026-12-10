#!/usr/bin/python3
"""Tests for tools/telegram-inbox.py against a stubbed Bot API. No network, no Keychain,
no real claude: a local HTTP server plays Telegram, and stub `security` and `claude`
scripts record how they were called.

Covers: allowlist drop, offset persistence, first-run backlog skip, command routing,
4096 chunking, 409 Conflict, the API-base guard, and the token never reaching argv,
the claude environment, a log, or the state folder.
"""
import http.server
import importlib.util
import json
import os
import shutil
import subprocess
import sys
import tempfile
import threading
import unittest
import urllib.parse

HERE = os.path.dirname(os.path.abspath(__file__))
TOOL = os.path.join(os.path.dirname(HERE), "tools", "telegram-inbox.py")
TOKEN = "123456:TEST-token-must-never-leak-ZZZ"
CHAT = "4242"

spec = importlib.util.spec_from_file_location("tginbox", TOOL)
tg = importlib.util.module_from_spec(spec)
spec.loader.exec_module(tg)


class Stub(http.server.BaseHTTPRequestHandler):
    """Plays the Bot API. Records every call; getUpdates answers from a queue."""
    calls = []
    updates = []
    status = 200

    def do_POST(self):
        n = int(self.headers.get("Content-Length") or 0)
        params = dict(urllib.parse.parse_qsl(self.rfile.read(n).decode()))
        method = self.path.rsplit("/", 1)[-1]
        Stub.calls.append((self.path, method, params))
        if method == "getUpdates" and Stub.status != 200:
            code, body = Stub.status, {"ok": False, "error_code": Stub.status,
                                       "description": "Conflict: terminated by other getUpdates request"}
        elif method == "getUpdates":
            code, body = 200, {"ok": True, "result": Stub.updates}
        elif method == "getMe":
            code, body = 200, {"ok": True, "result": {"username": "aios_test_bot"}}
        elif method == "getWebhookInfo":
            code, body = 200, {"ok": True, "result": {"url": ""}}
        else:
            code, body = 200, {"ok": True, "result": {}}
        data = json.dumps(body).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def log_message(self, *a):
        pass


def read(path):
    with open(path, errors="replace") as f:
        return f.read()


def msg(uid, text, frm=CHAT, chat=CHAT, ctype="private"):
    return {"update_id": uid, "message": {"message_id": uid, "text": text,
            "from": {"id": int(frm)}, "chat": {"id": int(chat), "type": ctype}}}


class Inbox(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Stub)
        threading.Thread(target=cls.srv.serve_forever, daemon=True).start()
        cls.api = "http://127.0.0.1:%d" % cls.srv.server_address[1]

    @classmethod
    def tearDownClass(cls):
        cls.srv.shutdown()
        cls.srv.server_close()

    def setUp(self):
        Stub.calls, Stub.updates, Stub.status = [], [], 200
        self.tmp = tempfile.mkdtemp()
        self.state = os.path.join(self.tmp, "state")
        self.bin = os.path.join(self.tmp, "bin")
        os.makedirs(self.bin)
        self.sec_log = os.path.join(self.tmp, "security.argv")
        self.claude_log = os.path.join(self.tmp, "claude.log")
        self.claude_out = os.path.join(self.tmp, "claude.out")
        self._script("security", """#!/bin/sh
printf '%%s\\n' "$*" >> '%s'
case "$*" in
  *telegram-aios-bot*) printf '%%s\\n' '%s' ;;
  *telegram-aios-chat-id*) printf '%%s\\n' '%s' ;;
  *) exit 44 ;;
esac
""" % (self.sec_log, TOKEN, CHAT))
        self._script("claude", """#!/bin/sh
{ echo "ARGV: $*"; echo "ENV:"; env; echo "STDIN:"; cat; } >> '%s'
if [ -f '%s' ]; then cat '%s'; else echo "stub answer"; fi
""" % (self.claude_log, self.claude_out, self.claude_out))

    def tearDown(self):
        shutil.rmtree(self.tmp, ignore_errors=True)

    def _script(self, name, body):
        p = os.path.join(self.bin, name)
        with open(p, "w") as f:
            f.write(body)
        os.chmod(p, 0o755)

    def run_tool(self, *args, api=None, offset="seed"):
        if offset is not None:
            os.makedirs(self.state, exist_ok=True)
            if offset != "seed" or not os.path.exists(os.path.join(self.state, "offset")):
                with open(os.path.join(self.state, "offset"), "w") as f:
                    f.write("1" if offset == "seed" else str(offset))
        env = dict(os.environ, AIOS_TG_API=api or self.api, AIOS_TG_STATE=self.state,
                   AIOS_TG_SECURITY=os.path.join(self.bin, "security"),
                   AIOS_TG_CLAUDE=os.path.join(self.bin, "claude"))
        return subprocess.run([sys.executable, TOOL] + list(args), env=env,
                              capture_output=True, text=True, timeout=30)

    def sends(self):
        return [p["text"] for _, m, p in Stub.calls if m == "sendMessage"]

    def audit(self):
        try:
            with open(os.path.join(self.state, "audit.log")) as f:
                return [l.split()[1:] for l in f.read().splitlines()]
        except OSError:
            return []

    # --- allowlist -------------------------------------------------------------------
    def test_allowlist_drops_strangers_silently(self):
        Stub.updates = [msg(5, "ping", frm="999", chat="999"),
                        msg(6, "ping", frm=CHAT, chat="-100777", ctype="group"),
                        msg(7, "ping", frm="999", chat=CHAT)]
        r = self.run_tool("--once")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(self.sends(), [], "a stranger got a reply")
        self.assertEqual(self.audit(), [["drop", "ok=1"]] * 3)
        self.assertFalse(os.path.exists(self.claude_log), "a stranger reached claude")

    def test_authorized_helper(self):
        self.assertTrue(tg.authorized(msg(1, "x")["message"], CHAT))
        self.assertFalse(tg.authorized(msg(1, "x")["message"], ""))
        self.assertFalse(tg.authorized(msg(1, "x", ctype="group")["message"], CHAT))

    # --- offset ----------------------------------------------------------------------
    def test_offset_persists_and_is_sent_back(self):
        Stub.updates = [msg(10, "ping"), msg(11, "help")]
        self.assertEqual(self.run_tool("--once").returncode, 0)
        self.assertEqual(read(os.path.join(self.state, "offset")).strip(), "12")
        Stub.calls, Stub.updates = [], []
        self.run_tool("--once")
        gu = [p for _, m, p in Stub.calls if m == "getUpdates"]
        self.assertEqual(gu[0].get("offset"), "12")

    def test_first_run_skips_backlog_unanswered(self):
        Stub.updates = [msg(20, "ping"), msg(21, "old question")]
        r = self.run_tool("--once", offset=None)
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(self.sends(), [])
        self.assertEqual(read(os.path.join(self.state, "offset")).strip(), "22")

    # --- routing ---------------------------------------------------------------------
    def test_route_helper(self):
        cases = {"ping": "ping", "/ping": "ping", " PING ": "ping", "/rc@aios_bot": "rc",
                 "rc": "rc", "help": "help", "/start": "help", "rc please": "text",
                 "what is on today?": "text", "": "text", "/unknown": "text"}
        for text, want in cases.items():
            self.assertEqual(tg.route(text), want, text)

    def test_commands_reply_without_claude(self):
        Stub.updates = [msg(30, "ping"), msg(31, "/rc"), msg(32, "help")]
        self.run_tool("--once")
        s = self.sends()
        self.assertEqual(len(s), 3)
        self.assertTrue(s[0].startswith("pong"))
        self.assertIn("Remote Control", s[1])
        self.assertIn("Commands", s[2])
        self.assertFalse(os.path.exists(self.claude_log))
        self.assertEqual([a[0] for a in self.audit()], ["ping", "rc", "help"])

    def test_free_text_goes_to_narrow_claude(self):
        Stub.updates = [msg(40, "note: buy oat milk")]
        self.run_tool("--once")
        self.assertEqual(self.sends(), ["stub answer"])
        log = read(self.claude_log)
        argv = log.split("\n", 1)[0]
        self.assertIn("-p", argv)
        self.assertIn("--permission-mode dontAsk", argv)
        allowed = argv.split("--allowedTools ", 1)[1].split(" ", 1)[0].split(",")
        for bad in ("Bash", "Write", "Edit", "mcp__vault__read_note"):
            self.assertNotIn(bad, allowed)
        self.assertIn("--disallowedTools Bash,", argv)
        self.assertNotIn("buy oat milk", argv, "message text belongs on stdin, not argv")
        self.assertIn("STDIN:\nnote: buy oat milk", log)
        self.assertNotIn("AIOS_INCLUDE_PRIVATE", log)
        self.assertEqual(self.audit(), [["text", "ok=1"]])

    def test_non_text_gets_a_short_reply(self):
        u = msg(45, "x")
        del u["message"]["text"]
        Stub.updates = [u]
        self.run_tool("--once")
        self.assertEqual(self.sends(), ["Text only, for now."])

    # --- chunking --------------------------------------------------------------------
    def test_chunk_limits_and_content(self):
        for text in ["a" * 10000, ("line of words " * 20 + "\n") * 60, "😀" * 5000]:
            parts = tg.chunk(text)
            self.assertGreater(len(parts), 1)
            for p in parts:
                self.assertLessEqual(tg.u16len(p), 4096)
            self.assertEqual("".join(parts).replace("\n", ""), text.replace("\n", ""))
        self.assertEqual(tg.chunk("short"), ["short"])
        self.assertEqual(tg.chunk(""), ["(empty reply)"])

    def test_chunk_prefers_line_breaks(self):
        text = ("x" * 3000 + "\n") * 3
        parts = tg.chunk(text)
        for p in parts:
            self.assertTrue(all(len(l) in (0, 3000) for l in p.split("\n")), "split inside a line")

    def test_long_claude_answer_is_sent_in_pieces(self):
        with open(self.claude_out, "w") as f:
            f.write("word " * 2000)   # 10000 characters
        Stub.updates = [msg(50, "tell me a lot")]
        self.run_tool("--once")
        s = self.sends()
        self.assertEqual(len(s), 3)
        self.assertTrue(all(len(p) <= 4096 for p in s))

    # --- conflict, guard, check ----------------------------------------------------------
    def test_409_conflict_is_named(self):
        Stub.status = 409
        r = self.run_tool("--once")
        self.assertEqual(r.returncode, 3)
        self.assertIn("409 Conflict", r.stderr)
        self.assertIn("one getUpdates", r.stderr)
        self.assertEqual(self.audit(), [["conflict", "ok=0"]])

    def test_api_base_guard(self):
        r = self.run_tool("--once", api="http://example.com:8080")
        self.assertEqual(r.returncode, 2)
        self.assertFalse(os.path.exists(self.sec_log), "token read before the guard")

    def test_check_sends_and_polls_nothing(self):
        r = self.run_tool("--check")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertIn("@aios_test_bot", r.stdout)
        self.assertEqual({m for _, m, _ in Stub.calls}, {"getMe", "getWebhookInfo"})

    # --- the token -------------------------------------------------------------------
    def test_token_never_in_argv_env_logs_or_state(self):
        Stub.updates = [msg(60, "ping"), msg(61, "a question"), msg(62, "x", frm="1", chat="1")]
        r = self.run_tool("--once")
        Stub.status = 409
        r2 = self.run_tool("--once")
        # it did reach the API, so the test is not vacuous
        self.assertTrue(any(TOKEN in path for path, _, _ in Stub.calls))
        for blob in (r.stdout, r.stderr, r2.stdout, r2.stderr,
                     read(self.sec_log), read(self.claude_log)):
            self.assertNotIn(TOKEN, blob)
            self.assertNotIn(TOKEN.split(":")[1], blob)
        for name in os.listdir(self.state):
            self.assertNotIn(TOKEN, read(os.path.join(self.state, name)), name)
        # and no message content in the audit log
        audit = read(os.path.join(self.state, "audit.log"))
        self.assertNotIn("question", audit)

    def test_network_error_is_scrubbed(self):
        bot = tg.Bot(TOKEN)
        saved = tg.API
        tg.API = "http://127.0.0.1:1"      # nothing listens there
        try:
            status, d = bot.call("getMe", timeout=2)
        finally:
            tg.API = saved
        self.assertEqual(status, 0)
        self.assertNotIn(TOKEN, json.dumps(d))


if __name__ == "__main__":
    unittest.main(verbosity=1)
