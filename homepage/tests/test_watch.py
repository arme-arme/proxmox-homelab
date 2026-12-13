"""Tests for homelab-watch.  Run:  python3 tests/test_watch.py"""
import importlib.machinery
import importlib.util
import json
import os
import socket
import tempfile
import threading
import time
import unittest
import urllib.error
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

HERE = os.path.dirname(os.path.abspath(__file__))
loader = importlib.machinery.SourceFileLoader("watch", os.path.join(HERE, "..", "watch", "homelab-watch"))
spec = importlib.util.spec_from_loader("watch", loader)
w = importlib.util.module_from_spec(spec)
loader.exec_module(w)

with open(os.path.join(HERE, "..", "watch", "homelab-watch.json")) as f:
    CONFIG = json.load(f)


class Alerts(unittest.TestCase):
    def setUp(self):
        self.sent, self.online, self.now = [], True, 1_000_000
        self.w = w.Watcher(CONFIG, self.send, lambda: self.now)

    def send(self, title, text, priority):
        if self.online:
            self.sent.append((title, text, priority))
        return self.online

    def rounds(self, n, *failing):
        for _ in range(n):
            self.w.step({c["id"]: (c["id"] not in failing, 10, "no answer") for c in CONFIG["checks"]})
            self.now += 30

    def titles(self):
        return [s[0] for s in self.sent]

    def test_all_fine_is_silent(self):
        self.rounds(20)
        self.assertEqual(self.sent, [])

    def test_short_hiccup_is_silent(self):
        self.rounds(2, "adguard"); self.rounds(1); self.rounds(2, "adguard"); self.rounds(3)
        self.assertEqual(self.sent, [])

    def test_one_alert_then_back(self):
        self.rounds(3, "adguard")
        self.assertEqual(self.titles(), ["Offline: AdGuard Home"])
        self.assertEqual(self.sent[0][2], "high")
        self.rounds(50, "adguard")
        self.assertEqual(len(self.sent), 1)
        self.rounds(1)
        self.assertEqual(len(self.sent), 1)
        self.rounds(1)
        self.assertEqual(self.titles()[1:], ["Back online: AdGuard Home"])
        self.assertIn("27 minutes", self.sent[1][1])

    def test_only_the_cause_is_reported(self):
        self.rounds(6, "router", "internet", "tailscale", "alerts")
        self.assertEqual(self.titles(), ["Offline: Router"])
        self.rounds(6, "homepage", "docker")
        self.assertEqual(self.titles()[1:], ["Back online: Router", "Offline: Homepage"])

    def test_internet_outage_arrives_afterwards_as_one_message(self):
        self.online = False
        self.rounds(10, "internet", "tailscale", "alerts")
        self.assertEqual(self.sent, [])
        self.online = True
        self.rounds(3)
        self.assertEqual(self.titles(), ["Back online: Internet"])
        self.assertIn("offline for", self.sent[0][1]); self.assertIn("from ", self.sent[0][1])

    def test_other_alert_waits_for_internet(self):
        self.online = False
        self.rounds(5, "internet", "adguard")
        self.online = True
        self.rounds(3, "adguard")
        self.assertIn("Offline: AdGuard Home", self.titles())


class Checks(unittest.TestCase):
    def serve(self, status, body):
        class H(BaseHTTPRequestHandler):
            def do_GET(self):
                self.send_response(status); self.end_headers(); self.wfile.write(body)
            def log_message(self, *a): pass
        s = ThreadingHTTPServer(("127.0.0.1", 0), H)
        threading.Thread(target=s.serve_forever, daemon=True).start()
        self.addCleanup(s.server_close); self.addCleanup(s.shutdown)
        return "http://127.0.0.1:%d" % s.server_port

    def docker(self, statuses, status=200):
        url = self.serve(status, json.dumps({"statuses": statuses}).encode())
        return w.run_check({"type": "docker", "target": url, "containers": ["homepage", "web"]})

    def test_docker(self):
        good = {"homepage": {"status": "running", "health": "healthy"}, "web": {"status": "running"}}
        self.assertTrue(self.docker(good)[0])
        self.assertEqual(self.docker({**good, "web": {"status": "exited"}})[::2], (False, "not running properly: web"))
        self.assertFalse(self.docker({**good, "web": {"status": "running", "health": "unhealthy"}})[0])
        self.assertFalse(self.docker({"homepage": {"status": "running"}})[0])  # web was removed
        self.assertFalse(self.docker(good, 500)[0])

    def test_http(self):
        self.assertTrue(w.run_check({"type": "http", "target": self.serve(302, b"")})[0])
        self.assertFalse(w.run_check({"type": "http", "target": self.serve(502, b"")})[0])
        self.assertEqual(w.run_check({"type": "http", "target": "http://127.0.0.1:9"}), (False, None, "no answer"))

    def test_heartbeat(self):
        path = os.path.join(tempfile.mkdtemp(), "last")
        self.addCleanup(setattr, w, "uptime", w.uptime)
        c = {"type": "heartbeat", "target": path, "max_age": 240, "url": self.serve(200, b"{}")}
        w.uptime = lambda: 60
        self.assertTrue(w.run_check(c)[0])  # just booted
        w.uptime = lambda: 9999
        self.assertEqual(w.run_check(c)[::2], (False, "the temperature check has stopped running"))
        open(path, "w").close()
        self.assertTrue(w.run_check(c)[0])
        old = time.time() - 600
        os.utime(path, (old, old))
        self.assertFalse(w.run_check(c)[0])
        os.utime(path)
        self.assertFalse(w.run_check({**c, "url": self.serve(500, b"")})[0])

    def test_tailscale(self):
        old = w.run
        self.addCleanup(setattr, w, "run", old)
        for state, online, want in (("Running", True, True), ("Running", False, False), ("Stopped", False, False)):
            w.run = lambda *a: json.dumps({"BackendState": state, "Self": {"Online": online}})
            self.assertEqual(w.run_check({"type": "tailscale"})[0], want)

    def test_missing_program_is_a_failed_check(self):
        old = w.run; self.addCleanup(setattr, w, "run", old)
        def gone(*a): raise FileNotFoundError("tailscale")
        w.run = gone
        self.assertFalse(w.run_check({"type": "tailscale"})[0])


class Minecraft(unittest.TestCase):
    serve = Checks.serve

    def test_off_and_on(self):
        off = w.minecraft("http://127.0.0.1:9/stats.json")
        self.assertEqual((off["state"], off["tps"], off["online"]), ("Off", 0, [{"name": "Server is off", "note": ""}]))
        data = {"state": "Online", "tps": 19.8, "names": ["Steve"], "surprise": 1}
        on = w.minecraft(self.serve(200, json.dumps(data).encode()))
        self.assertEqual((on["state"], on["tps"], on["online"]), ("Online", 19.8, [{"name": "Steve", "note": "playing"}]))
        self.assertNotIn("surprise", on)
        empty = w.minecraft(self.serve(200, b'{"state": "Online", "names": []}'))
        self.assertEqual(empty["online"][0]["name"], "Nobody")
        self.assertEqual(w.minecraft(self.serve(200, b"not json"))["state"], "Off")
        self.assertEqual(off["addresses"], [{"name": "At home", "note": "127.0.0.1"}, {"name": "Friends", "note": "not set up yet"}])

    def test_terminal_page(self):
        cfg = {**CONFIG, "minecraft": "http://192.168.0.177:9106/stats.json", "home": "127.0.0.",
               "console": os.path.join(HERE, "..", "watch", "console.html")}
        for home, want in (("127.0.0.", 200), ("192.168.0.", 403)):
            s = ThreadingHTTPServer(("127.0.0.1", 0), w.make_handler(w.Watcher({**cfg, "home": home, "allow": []}, None), w.Traffic("x")))
            threading.Thread(target=s.serve_forever, daemon=True).start()
            self.addCleanup(s.server_close); self.addCleanup(s.shutdown)
            try:
                with urllib.request.urlopen("http://127.0.0.1:%d/minecraft-terminal" % s.server_port) as r:
                    page, policy = r.read().decode(), r.headers["Content-Security-Policy"]
                    self.assertEqual(want, 200)
                    self.assertNotIn("@@", page)
                    self.assertIn("connect-src http://192.168.0.177:9107", policy)
                    self.assertIn("frame-ancestors http://192.168.0.178:3000", policy)
                    self.assertIn('nonce="%s"' % policy.split("script-src 'nonce-")[1].split("'")[0], page)
            except urllib.error.HTTPError as e:
                with e:
                    self.assertEqual(e.code, want)


class Web(unittest.TestCase):
    def test_pages(self):
        watcher = w.Watcher(CONFIG, lambda *a: True)
        traffic = w.Traffic("nic0")
        traffic.update((0, 0), 0); traffic.update((1_250_000, 125_000), 10)
        self.assertEqual((traffic.down, traffic.up), (1.0, 0.1))
        traffic.update((5, 5), 20)  # counter restarted
        self.assertEqual((traffic.down, traffic.up), (1.0, 0.1))
        watcher.step({c["id"]: (c["id"] != "docker", 12, "x") for c in CONFIG["checks"]})
        s = ThreadingHTTPServer(("127.0.0.1", 0), w.make_handler(watcher, traffic))
        threading.Thread(target=s.serve_forever, daemon=True).start()
        self.addCleanup(s.server_close); self.addCleanup(s.shutdown)

        def get(path, method="GET"):
            try:
                with urllib.request.urlopen(urllib.request.Request("http://127.0.0.1:%d%s" % (s.server_port, path), method=method)) as r:
                    return r.status, r.read()
            except urllib.error.HTTPError as e:
                return e.code, e.read()
        status, body = get("/status.json")
        data = json.loads(body)
        self.assertEqual((status, data["internet"], data["traffic"]), (200, {"state": "Online", "ms": 12}, {"down": 1.0, "up": 0.1}))
        self.assertEqual(get("/check/adguard", "HEAD"), (200, b""))
        self.assertEqual(get("/check/docker")[0], 503)
        for path in ("/", "/check/", "/check/nope", "/../etc/passwd", "/etc/temp-alert.conf"):
            self.assertEqual(get(path)[0], 404)
        watcher.cfg = {**CONFIG, "allow": ["192.168.0.178"]}
        self.assertEqual(get("/status.json")[0], 403)


@unittest.skipUnless(os.environ.get("LIVE"), "set LIVE=1 to test against the real network")
class Live(unittest.TestCase):
    def test_real_services(self):
        for c in CONFIG["checks"]:
            if c["id"] in ("router", "internet", "proxmox", "adguard", "homepage"):
                result = w.run_check(c); print(c["id"], result)
                self.assertTrue(result[0], c["id"])

    def test_silent_dns_server_fails(self):
        self.assertFalse(w.run_check({"type": "dns", "target": "192.168.0.251"})[0])

    def test_ntfy_is_reachable_when_dns_is_down(self):
        real = socket.getaddrinfo
        self.addCleanup(setattr, socket, "getaddrinfo", real)
        def broken(host, *a, **k):
            if host == "ntfy.sh": raise socket.gaierror("no DNS")
            return real(host, *a, **k)
        socket.getaddrinfo = broken
        conn = w.DirectHTTPS("ntfy.sh", timeout=10)
        conn.request("GET", "/v1/health")
        self.assertEqual(conn.getresponse().status, 200)


if __name__ == "__main__":
    unittest.main(verbosity=2)
