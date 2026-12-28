#!/bin/bash
# lumen-settingsd on Xvfb: GTK programs get the look in the settings file, a change reaches them while they run,
# and the keyboard is set.
#
#   tests/settingsd/run.sh PREFIX
set -u
PREFIX=${1:-/usr/local}
WORK=$(mktemp -d) || exit 1
trap 'kill $(jobs -p) 2>/dev/null; wait 2>/dev/null; rm -rf "$WORK"' EXIT
export HOME=$WORK/home XDG_CONFIG_HOME=$WORK/home/.config DISPLAY=${DISP:-:92} NO_AT_BRIDGE=1 GSETTINGS_BACKEND=memory
export DBUS_SYSTEM_BUS_ADDRESS=unix:path=/nonexistent      # not the machine's logind
unset XDG_STATE_HOME
mkdir -p "$XDG_CONFIG_HOME/lumen"
n=0 fails=0
ok() { n=$((n + 1)); if [ "$1" = 0 ]; then echo "ok $n - $2"; else fails=$((fails + 1)); echo "not ok $n - $2"; fi; }
until_() { local i; for i in $(seq 60); do "$@" && return 0; sleep 0.1; done; return 1; }

Xvfb "$DISPLAY" -screen 0 800x600x24 -nolisten tcp >/dev/null 2>&1 &
for i in $(seq 50); do xprop -root >/dev/null 2>&1 && break; sleep 0.1; done
SETTINGS=$XDG_CONFIG_HOME/lumen/settings.json
cat >"$SETTINGS" <<'J'
{"xsettings": {"/Net/ThemeName": "Adwaita", "/Gtk/FontName": "Sans Bold 13", "/Net/DoubleClickTime": 777,
               "/Net/EnableEventSounds": false, "/Xft/DPI": 120},
 "keyboards": {"/Default/KeyRepeat/Delay": 333, "/Default/KeyRepeat/Rate": 31},
 "_imported": ["xsettings", "keyboards", "keyboard-layout", "pointers", "power"]}
J
mkdir -p "$WORK/bin"
printf '#!/bin/sh\necho "$*" >>"%s/turned"\n' "$WORK" >"$WORK/bin/lumen-wallpaper"
printf '#!/bin/sh\nexit 1\n' >"$WORK/bin/pgrep"        # nobody locks here
chmod +x "$WORK/bin/lumen-wallpaper" "$WORK/bin/pgrep"
REAL=$PATH PATH=$WORK/bin:$PATH
PYTHONPATH=$PREFIX/share/lumen-wm "$PREFIX/bin/lumen-settingsd" 2>"$WORK/err" &
DPID=$!
# what a GTK program sees
gtk() {
    python3 -c '
import gi, sys
gi.require_version("Gtk", "3.0")
from gi.repository import Gtk, GLib
s = Gtk.Settings.get_default()
print(s.get_property(sys.argv[1]))' "$1" 2>/dev/null
}
until_ eval '[ "$(gtk gtk-font-name)" = "Sans Bold 13" ]'; ok $? "a GTK program gets the font in the settings"
[ "$(gtk gtk-theme-name)" = Adwaita ]; ok $? "and the theme"
[ "$(gtk gtk-double-click-time)" = 777 ]; ok $? "and a number"
[ "$(gtk gtk-enable-event-sounds)" = False ]; ok $? "and a switch"
[ "$(gtk gtk-xft-dpi)" = 122880 ]; ok $? "and the DPI, times 1024"
xset q | grep -q 'auto repeat delay:  333    repeat rate:  31'; ok $? "the keyboard repeats as set"

# one program that stays: it sees the change
python3 - "$WORK/seen" <<'PY' &
import gi, sys
gi.require_version("Gtk", "3.0")
from gi.repository import Gtk, GLib
s = Gtk.Settings.get_default()
def changed(*_):
    open(sys.argv[1], "w").write(s.get_property("gtk-font-name"))
s.connect("notify::gtk-font-name", changed)
GLib.timeout_add(8000, Gtk.main_quit)
Gtk.main()
PY
sleep 1
python3 - <<'PY'
import json, os
p = os.environ["XDG_CONFIG_HOME"] + "/lumen/settings.json"
d = json.load(open(p)); d["xsettings"]["/Gtk/FontName"] = "Serif 9"
json.dump(d, open(p + ".new", "w")); os.replace(p + ".new", p)
PY
until_ eval '[ "$(cat "$WORK/seen" 2>/dev/null)" = "Serif 9" ]'; ok $? "a change reaches the program already running"

# GTK programs on Wayland don't hear an X11 settings manager: they read GSettings
GSET=(env GSETTINGS_BACKEND=keyfile gsettings)
said() { [ "$("${GSET[@]}" get org.gnome.desktop.interface "$1")" = "$2" ]; }
! said font-name "'Serif 9'"; ok $? "on X11 the settings of GNOME are left alone"
kill $DPID; wait $DPID 2>/dev/null
GSETTINGS_BACKEND=keyfile WAYLAND_DISPLAY=none-such GDK_BACKEND=x11 \
    PYTHONPATH=$PREFIX/share/lumen-wm "$PREFIX/bin/lumen-settingsd" 2>>"$WORK/err" &
DPID=$!
until_ said font-name "'Serif 9'"; ok $? "on Wayland they get the font"
said gtk-theme "'Adwaita'"; ok $? "and the theme"
said icon-theme "$(gsettings get org.gnome.desktop.interface icon-theme)"; ok $? "and what isn't set is left alone"
python3 - <<'PY'
import json, os
p = os.environ["XDG_CONFIG_HOME"] + "/lumen/settings.json"
d = json.load(open(p))
d["xsettings"].update({"/Net/IconThemeName": "Probe", "/Gtk/CursorThemeName": "Point", "/Gtk/CursorThemeSize": 31})
json.dump(d, open(p + ".new", "w")); os.replace(p + ".new", p)
PY
until_ said icon-theme "'Probe'"; ok $? "and the icons, as they change"
said cursor-theme "'Point'" && said cursor-size 31; ok $? "and the cursor"

# drives that come in are mounted (a fake volume: Xvfb has no udisks)
PATH=$REAL python3 -B -W ignore "$(dirname "$0")/automount_test.py" "$PREFIX" >"$WORK/am" 2>&1; ok $? "a drive that comes in is mounted, unless told not to"

# another wallpaper every so often, once told to
[ ! -e "$WORK/turned" ]; ok $? "the wallpaper stays as it is"
every() {
    python3 - "$1" <<'PY'
import json, os, sys
p = os.environ["XDG_CONFIG_HOME"] + "/lumen/settings.json"
d = json.load(open(p)); d["look"] = {"/wallpaper-every": int(sys.argv[1])}
json.dump(d, open(p + ".new", "w")); os.replace(p + ".new", p)
PY
}
every 5; for i in $(seq 90); do [ -s "$WORK/turned" ] && break; sleep 0.1; done
grep -q -x -- --next "$WORK/turned"; ok $? "until it is to change every few seconds"
every 0; sleep 1; turned=$(wc -l <"$WORK/turned"); sleep 6
[ "$(wc -l <"$WORK/turned")" = "$turned" ]; ok $? "and it stops when told so"

every 99999999999; sleep 1; kill -0 $DPID; ok $? "a number out of all measure does it no harm"
# a session shorter than the time between two does not start the count again
turned=$(wc -l <"$WORK/turned"); echo 1000 >"$HOME/.local/state/lumen/wallpaper-turned"
every 3600; sleep 1; echo 1000 >"$HOME/.local/state/lumen/wallpaper-turned"
kill $DPID; wait $DPID 2>/dev/null
PYTHONPATH=$PREFIX/share/lumen-wm "$PREFIX/bin/lumen-settingsd" 2>>"$WORK/err" &
DPID=$!
for i in $(seq 90); do [ "$(wc -l <"$WORK/turned")" -gt "$turned" ] && break; sleep 0.1; done
[ "$(wc -l <"$WORK/turned")" = $((turned + 1)) ]; ok $? "what was due while nobody was here comes at the start"
every 0

# a second one does not fight for it
PYTHONPATH=$PREFIX/share/lumen-wm "$PREFIX/bin/lumen-settingsd" 2>"$WORK/err2"; [ $? = 69 ] && grep -q 'another settings manager' "$WORK/err2"
ok $? "a second daemon says so and leaves"
kill $DPID 2>/dev/null; wait $DPID 2>/dev/null
! grep -E 'Traceback|Error' "$WORK/err"; ok $? "with nothing to complain about"
echo "1..$n"
[ "$fails" = 0 ]
