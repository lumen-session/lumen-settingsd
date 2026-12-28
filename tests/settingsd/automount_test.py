import importlib.machinery, importlib.util, json, os, shutil, subprocess, sys, tempfile, time, unittest
from unittest import mock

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

    def locked_then(self, unlock):
        """Two drives come in while locked; unlock(volumes) does what happens next, up to the unlocking."""
        locked, timers = [True], []
        volumes = [Volume(), Volume()]
        with mock.patch.object(settingsd, "session_locked", lambda: locked[0]), \
                mock.patch.object(settingsd.GLib, "timeout_add_seconds", lambda s, f: timers.append(f) or 7):
            for v in volumes:
                self.assertFalse(settingsd.automount(v))
            self.assertEqual(len(timers), 1)
            self.assertTrue(timers[0]())            # still locked: looks again later
            self.assertEqual([v.mounted for v in volumes], [0, 0])
            unlock(volumes)
            locked[0] = False
            self.assertFalse(timers[0]())           # nothing left to wait for
        return [v.mounted for v in volumes]

    def test_a_drive_that_came_in_while_locked_is_mounted_on_unlock(self):
        self.assertEqual(self.locked_then(lambda volumes: None), [1, 1])

    def test_a_drive_taken_out_or_mounted_while_locked_is_left(self):
        def meanwhile(volumes):
            settingsd.forget(volumes[0])
            volumes[1].m = object()
        self.assertEqual(self.locked_then(meanwhile), [0, 0])

    def test_the_setting_can_forbid_it(self):
        settingsd.store.get = lambda ch, p, d=None: "false" if p == "/automount" else d
        v = Volume()
        self.assertFalse(settingsd.automount(v))
        self.assertEqual(v.mounted, 0)

    def test_nothing_is_mounted_while_a_locker_holds_the_screen(self):
        for name in ("i3lock", "swaylock"):     # X11's and Wayland's
            with self.subTest(name), tempfile.TemporaryDirectory() as d:
                shutil.copy(shutil.which("sleep"), d + "/" + name)
                locker = subprocess.Popen([d + "/" + name, "60"])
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


class Wallpaper(unittest.TestCase):
    def test_when_it_turned_is_known_though_it_cannot_be_written(self):
        with tempfile.TemporaryDirectory() as d:
            stamp = d + "/turned"
            with open(stamp, "w") as f:
                f.write("1000\n")
            real = open
            with mock.patch.object(settingsd, "TURNED", stamp), mock.patch.object(settingsd.sys, "stderr"):
                with mock.patch("builtins.open", lambda path, mode="r": real(path, mode) if mode == "r" else
                                real("/dev/full", mode)):
                    settingsd.turned()
                    self.assertAlmostEqual(settingsd.last_turn(), time.time(), delta=5)
                settingsd.turned()
                self.assertIsNone(settingsd.turned_at)
                self.assertAlmostEqual(settingsd.last_turn(), time.time(), delta=5)


if __name__ == "__main__":
    unittest.main()
