"""Tests for homelab-disk, its cards and its alerts.  Run:  python3 tests/test_disk.py"""
import copy
import importlib.machinery
import importlib.util
import json
import os
import subprocess
import tempfile
import threading
import time
import unittest
import urllib.request
from http.server import ThreadingHTTPServer

HERE = os.path.dirname(os.path.abspath(__file__))


def load(name, path):
    loader = importlib.machinery.SourceFileLoader(name, os.path.join(HERE, "..", path))
    module = importlib.util.module_from_spec(importlib.util.spec_from_loader(name, loader))
    loader.exec_module(module)
    return module


d, w = load("disk", "watch/homelab-disk"), load("watch", "watch/homelab-watch")


def attribute(number, name, raw, value=100, failed="", text=None):
    return {"id": number, "name": name, "value": value, "when_failed": failed, "raw": {"value": raw, "string": text or str(raw)}}


# The values the real main SSD reports
OLD = {"model_name": "LITEON CV3-CE128", "serial_number": "A", "smart_status": {"passed": True}, "power_on_time": {"hours": 9572},
       "ata_smart_attributes": {"table": [
           attribute(1, "Raw_Read_Error_Rate", 0), attribute(5, "Reallocated_Sector_Ct", 38654763008, text="57344 (0 9)"),
           attribute(177, "Wear_Leveling_Count", 2701348), attribute(181, "Program_Fail_Cnt_Total", 0),
           attribute(187, "Reported_Uncorrect", 79), attribute(188, "Command_Timeout", 2018), attribute(189, "Unknown_SSD_Attribute", 2040),
           attribute(196, "Reallocated_Event_Count", 79), attribute(198, "Offline_Uncorrectable", 57),
           attribute(199, "UDMA_CRC_Error_Count", 18), attribute(232, "Available_Reservd_Space", 0, 88),
           attribute(233, "Media_Wearout_Indicator", 105066), attribute(241, "Total_LBAs_Written", 35022)]}}
NEW = {"serial_number": "B", "smart_status": {"passed": True}, "power_on_time": {"hours": 12}, "temperature": {"current": 34},
       "ata_smart_attributes": {"table": [attribute(5, "Reallocated_Sector_Ct", 0), attribute(199, "UDMA_CRC_Error_Count", 0),
                                          attribute(231, "SSD_Life_Left", 99, 99)]}}


def facts(data=NEW, **other):
    f = {"connected": True, "mounted": True, "read_only": False, "fs_errors": 0, "failed": 0, "drops": 0, "no_health": None,
         "new": [], "speed": {"read": 400, "write": 200, "at": 0}, "dev": "sda", "health": d.parse_health(data) if data else None, **other}
    f["state"], f["reasons"] = d.judge(f)
    return f


def rows(f):
    return {r["name"]: r["note"] for r in d.details(f)}


class States(unittest.TestCase):
    def test_healthy(self):
        f = facts()
        self.assertEqual((f["state"], f["reasons"]), ("Healthy", ["No problems found"]))
        r = rows(f)
        self.assertEqual((r["Temperature"], r["Life left"], r["Errors"], r["Read speed, tested"]), ("34 °C, normal", "99%", "None", "400 MB/s"))

    def test_the_real_main_ssd(self):
        f = facts(OLD)
        self.assertEqual((f["state"], f["reasons"]), ("Be careful", ["It has old errors, but no new ones"]))
        r = rows(f)
        self.assertEqual((r["Failed reads"], r["Unreadable blocks"], r["Cable or connection errors"], r["Commands that took too long"]),
                         ("79", "57", "18", "2,018"))
        self.assertEqual((r["Replaced blocks"], r["Spare blocks left"], r["Life left"]), ("57344 (0 9)", "88%", "100%"))
        self.assertEqual(r["Temperature"], "This disk doesn't report it")
        self.assertNotIn("Failed writes", r)

    def test_dont_use(self):
        dying = copy.deepcopy(NEW); dying["smart_status"]["passed"] = False
        limit = copy.deepcopy(NEW); limit["ata_smart_attributes"]["table"][0]["when_failed"] = "now"
        hot = copy.deepcopy(NEW); hot["temperature"]["current"] = 71
        worn = copy.deepcopy(NEW); worn["ata_smart_attributes"]["table"][2]["value"] = 4
        many = [{"at": 0, "name": "Failed reads", "by": 10, "serious": True}]
        for f in (facts(dying), facts(limit), facts(hot), facts(worn), facts(fs_errors=1), facts(failed=5), facts(drops=10), facts(new=many)):
            self.assertEqual(f["state"], "Don't use", f["reasons"])
            self.assertNotIn("No problems found", f["reasons"])

    def test_be_careful(self):
        warm = copy.deepcopy(NEW); warm["temperature"]["current"] = 60
        one = [{"at": 0, "name": "Failed reads", "by": 1, "serious": True}]
        for f in (facts(warm), facts(failed=1), facts(drops=1), facts(new=one), facts(None), facts(None, no_health="It freezes")):
            self.assertEqual(f["state"], "Be careful", f["reasons"])

    def test_not_working(self):
        for f in (facts(None, connected=False), facts(mounted=False), facts(read_only=True)):
            self.assertEqual(f["state"], "Not working")
        self.assertEqual(rows(facts(None, connected=False)), {"Why": "It isn't connected"})

    def test_no_health_information(self):
        self.assertIsNone(d.parse_health({"smartctl": {"messages": [{"string": "Unsupported USB bridge"}]}}))
        self.assertIsNone(d.parse_health({**NEW, "temperature": {"current": 0}})["temp"])


class Memory(unittest.TestCase):
    def test_only_new_errors_count(self):
        m = {"new": [], "last": {}}
        d.remember(m, d.parse_health(OLD), 1000)
        self.assertEqual(m["new"], [])                          # errors from before are not new
        worse = copy.deepcopy(OLD)
        worse["ata_smart_attributes"]["table"][4]["raw"] = {"value": 82, "string": "82"}
        worse["ata_smart_attributes"]["table"][1]["raw"] = {"value": 38654763009, "string": "57345 (0 9)"}
        d.remember(m, d.parse_health(worse), 2000)
        self.assertEqual(sorted((n["name"], n["by"]) for n in m["new"]), [("Failed reads", 3), ("Replaced blocks", 1)])
        d.remember(m, d.parse_health(worse), 3000)
        self.assertEqual(len(m["new"]), 2)
        self.assertEqual(facts(worse, new=m["new"])["reasons"], ["4 new serious error(s) in 30 days"])
        d.remember(m, d.parse_health(NEW), 4000)                # another disk
        self.assertEqual((m["new"], m["serial"]), ([], "B"))

    def test_forgets_after_30_days(self):
        m = {"new": [{"at": 0, "name": "x", "by": 1, "serious": True}], "last": {}, "serial": "B"}
        d.remember(m, d.parse_health(NEW), 31 * d.DAY)
        self.assertEqual(m["new"], [])


LOG = """usb 2-1.1: reset high-speed USB device number 17 using ehci-pci
sd 6:0:0:0: [sdb] tag#0 timing out command, waited 180s
I/O error, dev sdb, sector 0 op 0x0:(READ) flags 0x4000 phys_seg 30 prio class 2
EXT4-fs error (device sdb1) in ext4_reserve_inode_write:6351: Journal has aborted
"""


class Kernel(unittest.TestCase):
    def test_counts_this_connection_only(self):
        self.assertEqual(d.kernel_problems(LOG, "sdb", "2-1.1", None, "sdb1"), (2, 2))
        self.assertEqual(d.kernel_problems(LOG + "sd 7:0:0:0: [sdb] Attached SCSI disk\n", "sdb", "2-1.1", None, "sdb1"), (0, 0))
        self.assertEqual(d.kernel_problems(LOG, "sda", None, "ata1", "dm-1"), (0, 0))      # the other disk is not blamed
        self.assertEqual(d.kernel_problems("ata1.00: exception Emask 0x0\nata10: hard resetting link\n", "sda", None, "ata1", "dm-1"), (0, 1))

    def test_mounts(self):
        text = "/dev/mapper/pve-root / ext4 rw,relatime 0 0\n/dev/sdb1 /mnt/external ext4 ro,noatime 0 0"
        self.assertEqual(d.mounted("/", text), ("/dev/mapper/pve-root", False))
        self.assertEqual(d.mounted("/mnt/external", text), ("/dev/sdb1", True))
        self.assertEqual(d.mounted("/mnt/other", text), (None, False))


class Freezing(unittest.TestCase):
    """An adapter that freezes must never be asked twice."""
    def setUp(self):
        folder = tempfile.TemporaryDirectory(); self.addCleanup(folder.cleanup)
        for name, value in (("MEMORY", folder.name), ("ask_health", self.ask), ("run", lambda *a, **k: self.log)):
            self.addCleanup(setattr, d, name, getattr(d, name)); setattr(d, name, value)
        self.addCleanup(setattr, d.time, "sleep", time.sleep); d.time.sleep = lambda s: None
        self.asked, self.log, self.error, self.breaks = 0, "", None, False
        self.disk = d.Disk({"id": "external"})

    def ask(self, dev, usb):
        self.asked += 1
        if self.breaks: self.log = LOG
        if self.error: raise self.error
        return d.parse_health(NEW)

    def update(self, disk=None, adapter="152d:0578", now=1000):
        (disk or self.disk).update_health("sdb", "2-1.1", adapter, None, "sdb1", now)

    def test_good_adapter(self):
        self.update(); self.update(now=1100); self.assertEqual(self.asked, 1)
        self.update(now=1700); self.assertEqual((self.asked, self.disk.health["temp"]), (2, 34))

    def test_frozen_adapter_is_left_alone(self):
        for error, breaks in ((subprocess.TimeoutExpired("smartctl", 20), False), (None, True)):
            self.asked, self.error, self.breaks, self.log = 0, error, breaks, ""
            self.update(d.Disk({"id": "external"}), "bad:1")
            self.error, self.breaks = None, False
            again = d.Disk({"id": "external"})                  # also after a restart
            self.update(again, "bad:1"); self.update(again, "bad:1", 9000)
            self.assertEqual(self.asked, 1); self.assertIn("freezes", again.no_health)
            self.update(again, "good:1", 20000); self.assertEqual(self.asked, 2)

    def test_stopping_the_service_is_not_a_freeze(self):
        self.error = SystemExit(0)
        with self.assertRaises(SystemExit): self.update()
        self.error = None
        again = d.Disk({"id": "external"}); self.update(again)
        self.assertEqual(again.health["temp"], 34)


class Speed(unittest.TestCase):
    def test_real_file(self):
        with tempfile.TemporaryDirectory() as folder:
            r = d.speed_test(folder, 32)
            self.assertGreater(min(r.values()), 0); self.assertEqual(os.listdir(folder), [])

    def test_when(self):
        self.assertTrue(d.speed_test_due(None, 0, 12))
        s = {"at": 0}
        self.assertFalse(d.speed_test_due(s, 21 * 3600, 12)); self.assertTrue(d.speed_test_due(s, 21 * 3600, 4))
        self.assertFalse(d.speed_test_due(s, 3600, 4)); self.assertTrue(d.speed_test_due(s, 4 * d.DAY, 12))


class Dashboard(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory(); self.addCleanup(folder.cleanup)
        self.path = os.path.join(folder.name, "main.json")
        self.addCleanup(setattr, w, "uptime", w.uptime); w.uptime = lambda: 9999
        self.check = {"id": "disk-main", "name": "Main SSD", "type": "disk", "target": self.path, "note": "Details are on the dashboard.",
                      "bad": "Disk problem: ", "good": "Disk is OK again: "}

    def write(self, state, at=None, **other):
        with open(self.path, "w", encoding="utf-8") as f:
            json.dump({"at": at or time.time(), "dev": "sda", "state": state, "reason": "The reason", "temp": 34, "details": [], **other}, f)

    def test_card(self):
        self.write("Healthy")
        speed = w.DiskSpeed()
        speed.update({"sda": (0, 0)}, 0); speed.update({"sda": (20000, 10000), "sdb": (5, 5)}, 2)
        cfg = {"checks": [self.check], "allow": ["127.0.0.1"]}
        s = ThreadingHTTPServer(("127.0.0.1", 0), w.make_handler(w.Watcher(cfg, None), w.Traffic("x"), speed))
        threading.Thread(target=s.serve_forever, daemon=True).start()
        self.addCleanup(s.server_close); self.addCleanup(s.shutdown)
        with urllib.request.urlopen("http://127.0.0.1:%d/disk/main.json" % s.server_port) as r:
            self.assertEqual(json.load(r), {"state": "🟢 Healthy", "temp": "34 °C", "reading": 5.1, "writing": 2.6, "details": []})
        with self.assertRaises(urllib.error.HTTPError) as e:
            urllib.request.urlopen("http://127.0.0.1:%d/disk/other.json" % s.server_port)
        e.exception.close()

    def test_frozen_or_missing_checker(self):
        self.assertEqual(w.disk_card(self.path, None)["state"], "⚫ Not working")
        self.write("Healthy", at=time.time() - 300)
        self.assertEqual(w.disk_card(self.path, None)["state"], "⚫ Not working")
        w.uptime = lambda: 60
        self.assertEqual(w.disk_card(self.path, None)["state"], "⚪ Checking")
        self.assertTrue(w.run_check(self.check)[0])

    def test_alerts(self):
        sent, now = [], [1_000_000]
        watcher = w.Watcher({"checks": [self.check], "down_after": 3, "up_after": 2}, lambda *m: sent.append(m) or True, lambda: now[0])

        def rounds(n, state):
            self.write(state)
            for _ in range(n):
                watcher.step({"disk-main": w.run_check(self.check)}); now[0] += 30
        rounds(5, "Healthy"); rounds(5, "Be careful"); self.assertEqual(sent, [])
        rounds(5, "Don't use")
        self.assertEqual((len(sent), sent[0][0], sent[0][2]), (1, "Disk problem: Main SSD", "high"))
        self.assertIn("Don't use: the reason. Details are on the dashboard.", sent[0][1])
        rounds(3, "Healthy")
        self.assertEqual(sent[1][0], "Disk is OK again: Main SSD"); self.assertIn("The problem lasted", sent[1][1])


if __name__ == "__main__":
    unittest.main(verbosity=2)
