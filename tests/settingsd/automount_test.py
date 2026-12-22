import importlib.machinery, importlib.util, json, os, shutil, subprocess, sys, tempfile, time, unittest

prefix = sys.argv.pop(1)
sys.path.insert(0, prefix + "/share/lumen-wm")
loader = importlib.machinery.SourceFileLoader("settingsd", prefix + "/bin/lumen-settingsd")
spec = importlib.util.spec_from_loader("settingsd", loader)
settingsd = importlib.util.module_from_spec(spec)
loader.exec_module(settingsd)
from gi.repository import GLib


class Volume:
    def __init__(self, mount=None, can=True, should=True):
        self.m, self.can, self.should, self.mounted = mount, can, should, 0

    def get_mount(self): return self.m
    def can_mount(self): return self.can
    def should_automount(self): return self.should
    def get_name(self): return "stick"
    def mount(self, *args): self.mounted += 1


class Automount(unittest.TestCase):
    def test_a_drive_that_comes_in_is_mounted(self):
        v = Volume()
        self.assertTrue(settingsd.automount(v))
        self.assertEqual(v.mounted, 1)

    def test_what_is_mounted_or_not_to_be_touched_is_left(self):
        for v in (Volume(mount=object()), Volume(can=False), Volume(should=False)):
            self.assertFalse(settingsd.automount(v))
            self.assertEqual(v.mounted, 0)

    def test_the_setting_can_forbid_it(self):
        settingsd.store.get = lambda ch, p, d=None: "false" if p == "/automount" else d
        v = Volume()
        self.assertFalse(settingsd.automount(v))
        self.assertEqual(v.mounted, 0)

    def test_nothing_is_mounted_while_a_locker_holds_the_screen(self):
        with tempfile.TemporaryDirectory() as d:
            shutil.copy(shutil.which("sleep"), d + "/i3lock")
            locker = subprocess.Popen([d + "/i3lock", "60"])
            try:
                v = Volume()
                self.assertFalse(settingsd.automount(v))
                self.assertEqual(v.mounted, 0)
            finally:
                locker.kill()
                locker.wait()

    def test_nothing_is_mounted_while_logind_says_the_session_is_locked_or_away(self):
        for active, locked, mounted in ((True, True, 0), (False, False, 0), (True, False, 1)):
            class Bus:
                def call_sync(self, *args):
                    return GLib.Variant("(a{sv})", ({"Active": GLib.Variant("b", active),
                                                     "LockedHint": GLib.Variant("b", locked)},))
            real = settingsd.Gio.bus_get_sync
            settingsd.Gio.bus_get_sync = lambda *a: Bus()
            try:
                v = Volume()
                settingsd.automount(v)
                self.assertEqual(v.mounted, mounted, (active, locked))
            finally:
                settingsd.Gio.bus_get_sync = real


if __name__ == "__main__":
    unittest.main()
