"""Tests for the mc tool.  Run:  python3 tests/test_mc.py
With MC_HOME set to a running server, they also test the real thing."""
import importlib.machinery
import importlib.util
import json
import os
import socket
import struct
import tempfile
import threading
import time
import unittest
import urllib.error
import urllib.request
from http.server import ThreadingHTTPServer
from unittest import mock

HERE = os.path.dirname(os.path.abspath(__file__))
loader = importlib.machinery.SourceFileLoader("mc", os.path.join(HERE, "..", "server", "mc"))
spec = importlib.util.spec_from_loader("mc", loader)
mc = importlib.util.module_from_spec(spec)
loader.exec_module(mc)

TPS = "Overworld: 20.000 TPS (3.1 ms/tick)\nOverall: %s TPS (%s ms/tick)"


class Parsing(unittest.TestCase):
    def test_tps(self):
        self.assertEqual(mc.parse_tps(TPS % ("12.345", "81.004")), (12.3, 81.0))
        self.assertEqual(mc.parse_tps("Unknown command"), (None, None))

    def test_list(self):
        self.assertEqual(mc.parse_list("There are 0 of a max of 6 players online: "), (0, 6, []))
        self.assertEqual(mc.parse_list("There are 2 of a max of 6 players online: Steve, Alex_1"), (2, 6, ["Steve", "Alex_1"]))

    def test_rating(self):
        self.assertEqual([mc.rating(x) for x in (None, 0.3, 34.9, 40, 50, 120)],
                         ["Unknown", "Smooth", "Smooth", "Busy", "Lagging", "Lagging"])


class FakeServer:
    """A server that speaks rcon, one connection at a time."""
    def __init__(self, password="pw"):
        self.s, self.password, self.conn = socket.create_server(("127.0.0.1", 0)), password, None
        self.port = self.s.getsockname()[1]
        threading.Thread(target=self.run, daemon=True).start()

    def run(self):
        while True:
            try:
                self.conn, _ = self.s.accept()
                while True:
                    size = struct.unpack("<i", self.conn.recv(4))[0]
                    data = self.conn.recv(size)
                    rid, kind = struct.unpack("<ii", data[:8])
                    text = data[8:-2].decode()
                    if kind == 3:
                        rid, answer = (rid if text == self.password else -1), ""
                    else:
                        answer = {"list": "There are 1 of a max of 6 players online: Steve"}.get(text, "\u00a7a" + TPS % ("20.000", "41.5"))
                    body = struct.pack("<ii", rid, 2) + answer.encode() + b"\0\0"
                    raw = struct.pack("<i", len(body)) + body
                    self.conn.sendall(raw[:9]); time.sleep(0.02); self.conn.sendall(raw[9:])  # arrives in pieces
            except (OSError, struct.error):
                if self.s.fileno() < 0:
                    return

    def stop(self):
        self.s.close()
        if self.conn:
            self.conn.close()


class Sampling(unittest.TestCase):
    def home(self, port, password="pw"):
        d = tempfile.mkdtemp()
        with open(os.path.join(d, "server.properties"), "w") as f:
            f.write("#x\nmotd=a=b\nrcon.port=%d\nrcon.password=%s\n" % (port, password))
        os.makedirs(os.path.join(d, "mods")); os.makedirs(os.path.join(d, "world"))
        open(os.path.join(d, "mods", "a.jar"), "w").close(); open(os.path.join(d, "mods", "b.txt"), "w").close()
        with open(os.path.join(d, "world", "r"), "wb") as f:
            f.write(b"x" * 2_000_000)
        p = mock.patch.object(mc, "HOME", d); p.start(); self.addCleanup(p.stop)

    def test_online_then_stopped_then_back(self):
        server = FakeServer(); self.home(server.port); stats = mc.Stats()
        s = stats.sample()
        self.assertEqual((s["state"], s["rating"], s["tps"], s["players"], s["names"], s["mods"], s["world_mb"]),
                         ("Online", "Busy", 20.0, 1, ["Steve"], 1, 2))
        server.stop()
        self.assertEqual(stats.sample()["state"], "Starting")
        self.assertEqual(stats.sample()["tps"], 0)
        again = FakeServer(); self.addCleanup(again.stop); self.home(again.port)
        self.assertEqual(stats.sample()["state"], "Online")

    def test_wrong_password(self):
        server = FakeServer(); self.addCleanup(server.stop); self.home(server.port, "nope")
        self.assertEqual(mc.Stats().sample()["state"], "Error")

    def test_web(self):
        stats = mc.Stats()
        for allow, path, want in ((("127.0.0.1",), "/stats.json", 200), (("127.0.0.1",), "/server.properties", 404), ((), "/stats.json", 403)):
            s = ThreadingHTTPServer(("127.0.0.1", 0), mc.make_handler(stats, allow))
            threading.Thread(target=s.serve_forever, daemon=True).start()
            try:
                with urllib.request.urlopen("http://127.0.0.1:%d%s" % (s.server_port, path)) as r:
                    code, data = r.status, json.load(r)
                self.assertEqual(data["state"], "Starting")
            except urllib.error.HTTPError as e:
                code = e.code; e.close()
            self.assertEqual(code, want); s.shutdown(); s.server_close()

    def test_java_process(self):
        d = tempfile.mkdtemp()
        for pid, name in (("1", "systemd"), ("77", "java")):
            os.makedirs(os.path.join(d, pid))
            with open(os.path.join(d, pid, "comm"), "w") as f: f.write(name + "\n")
            fields = ["S"] + ["0"] * 40
            fields[11], fields[12], fields[19], fields[21] = "500", "100", "6000", "250000"
            with open(os.path.join(d, pid, "stat"), "w") as f: f.write("77 (ja) va) " + " ".join(fields))
        with mock.patch.object(os, "sysconf", lambda n: {"SC_CLK_TCK": 100, "SC_PAGE_SIZE": 4096}[n], create=True), \
                mock.patch.object(time, "clock_gettime", lambda c: 660, create=True), mock.patch.object(time, "CLOCK_BOOTTIME", 7, create=True):
            self.assertEqual(mc.java_process(d), {"memory": 1024000000, "cpu": 6.0, "age": 600.0})


class Terminal(Sampling):
    """The web terminal. Runs against the fake server above."""
    test_online_then_stopped_then_back = test_wrong_password = test_web = test_java_process = None

    def setUp(self):
        self.fake = FakeServer(); self.addCleanup(self.fake.stop); self.home(self.fake.port)
        self.now = 1000.0
        self.console = mc.Console(lambda: self.now)

    def serve(self, prefix="127.0.0."):
        s = ThreadingHTTPServer(("127.0.0.1", 0), mc.make_console(self.console, prefix, "http://page"))
        threading.Thread(target=s.serve_forever, daemon=True).start()
        self.addCleanup(s.server_close); self.addCleanup(s.shutdown)
        self.url = "http://127.0.0.1:%d" % s.server_port

    def call(self, path, text=None, token=None, method=None, raw=None):
        data = raw if raw is not None else json.dumps({"text": text}).encode() if text is not None else None
        req = urllib.request.Request(self.url + path, data, {"Authorization": "Bearer " + token} if token else {}, method=method)
        try:
            with urllib.request.urlopen(req) as r:
                body = r.read()
                return r.status, json.loads(body) if body else None
        except urllib.error.HTTPError as e:
            with e:
                return e.code, json.loads(e.read())

    def test_password_rules_and_storage(self):
        self.assertEqual(self.console.login("a", "whatever")[0], 403)  # none set yet
        with self.assertRaises(SystemExit):
            mc.set_password("short")
        mc.set_password("correct horse")
        with open(mc.password_file()) as f:
            self.assertNotIn("correct horse", f.read())
        self.assertEqual(self.console.login("a", "correct horse")[0], 200)

    def test_guessing_is_blocked(self):
        mc.set_password("correct horse")
        self.assertEqual([self.console.login("a", "guess%d" % i)[0] for i in range(7)], [401] * 5 + [429] * 2)
        self.assertEqual(self.console.login("a", "correct horse")[0], 429)
        self.assertEqual(self.console.login("b", "correct horse")[0], 200)  # other devices still work
        self.now += 301
        self.assertEqual(self.console.login("a", "correct horse")[0], 200)

    def test_login_ends(self):
        mc.set_password("correct horse")
        header = "Bearer " + self.console.login("a", "correct horse")[1]
        self.assertTrue(self.console.allowed(header))
        self.now += 12 * 3600 + 1
        self.assertFalse(self.console.allowed(header))
        for bad in (None, "", "Bearer ", "Bearer x", "x"):
            self.assertFalse(self.console.allowed(bad))

    def test_over_the_web(self):
        mc.set_password("correct horse"); self.serve()
        os.makedirs(os.path.join(mc.HOME, "logs"))
        with open(os.path.join(mc.HOME, "logs", "latest.log"), "w") as f:
            f.write("one\ntwo\nhalf a li")
        self.assertEqual(self.call("/command", "list")[0], 401)
        self.assertEqual(self.call("/log?from=-1")[0], 401)
        self.assertEqual(self.call("/command", "list", "made-up")[0], 401)
        self.assertEqual(self.call("/login", "nope")[0], 401)
        token = self.call("/login", "correct horse")[1]["token"]
        self.assertIn("Steve", self.call("/command", "/list", token)[1]["answer"])
        self.assertIn("Proxmox", self.call("/command", " /STOP now", token)[1]["answer"])
        self.assertIn("one command", self.call("/command", "list\nstop", token)[1]["answer"])
        answer = self.call("/log?from=-1", token=token)[1]
        self.assertEqual(answer["text"].split(), ["one", "two"])
        with open(os.path.join(mc.HOME, "logs", "latest.log"), "a") as f:
            f.write("ne\n")
        self.assertEqual(self.call("/log?from=%d" % answer["next"], token=token)[1]["text"].strip(), "half a line")
        self.assertEqual(self.call("/log?from=../x", token=token)[0], 404)
        for raw in (b"{", b"[]", b'{"text": 5}', b"x" * 3000):
            self.assertIn(self.call("/login", raw=raw)[0], (400,))
        self.assertEqual(self.call("/command", method="OPTIONS")[0], 204)

    def test_outsiders(self):
        mc.set_password("correct horse"); self.serve("192.168.0.")
        self.assertEqual(self.call("/login", "correct horse")[0], 403)
        self.assertEqual(self.call("/log?from=-1")[0], 403)


@unittest.skipUnless("MC_HOME" in os.environ, "no real server given")
class Real(unittest.TestCase):
    def test_real_server(self):
        s = mc.Stats().sample()
        self.assertEqual(s["state"], "Online"); self.assertGreater(s["tps"], 19); self.assertGreater(s["mods"], 10)


if __name__ == "__main__":
    unittest.main(verbosity=2)
