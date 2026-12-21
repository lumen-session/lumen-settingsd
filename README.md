# lumen-settingsd

lumen-settingsd: applies the look of GTK programs, the keyboard and the pointers.

Part of [Lumen](https://github.com/lumen-session/lumen-session). Split out of `madkoding/lumen-wm`, with its history.

## Build

```sh
meson setup build --prefix=$PREFIX && meson install -C build
```

## Test

At run time and in its tests it uses: [lumen-common](https://github.com/lumen-session/lumen-common). From a checkout of
[lumen-session](https://github.com/lumen-session/lumen-session), with this repository in `components/lumen-settingsd`:

```sh
./fetch.sh && ./build.sh $PREFIX lumen-settingsd && ./test.sh $PREFIX lumen-settingsd
```
