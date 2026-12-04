# Windows build

Builds a portable `SFP-Master_win-amd64` folder (and a `.zip` of it) with MSYS2, without
changing the upstream sources: CMake copies them into `windows/build/src` and applies
`windows/patches/*.patch` to the copy.

`libusb-1.0.dll` in the folder is [libusb341](https://github.com/Anime4000/libusb341), so a
CH341A works through WCH's own driver (no libusbK/WinUSB driver needed). MSYS2's libusb is
shipped next to it as `libusb-1.0.orig.dll` for everything else.

## Requirements

- MSYS2, **UCRT64** shell (MINGW64 also works)
- libusb341 cloned next to this repository (`..\libusb341`), or pass `-DLIBUSB341_DIR=...`
- Packages (once): `./windows/build.sh --deps`

## Build

```bash
cd windows/build
cmake .. -G Ninja
cmake --build .
```

or simply `./windows/build.sh` (`--clean` for a fresh build folder).

Output in `windows/build/`:

- `SFP-Master_win-amd64/` — `SFP-Master.exe`, Qt, the runtime DLLs, translations,
  `libusb-1.0.dll` (libusb341), `libusb-1.0.orig.dll` and `ch341probe.exe`
- `SFP-Master_v<version>_win-amd64.zip`

The icon (`IconGroup1.ico`) and version info (`SFP-Master.rc.in`) are added at build time;
the version comes from the top-level `CMakeLists.txt`.

## Options

| Option | Default | Effect |
|---|---|---|
| `-DWIN_BUILD=<n>` | `0` | Fourth number of the file version (`1.1.2.<n>`) |
| `-DLIBUSB341_DIR=<path>` | `../../libusb341` | libusb341 checkout |
| `-DUSE_LIBUSB341=OFF` | `ON` | Link MSYS2's libusb instead (CH341A then needs libusbK/WinUSB) |
| `-DSFP_CONSOLE=ON` | `OFF` | Keep the console window for debug output |
| `-DSFP_DEPLOY=OFF` | `ON` | Do not rebuild the portable folder on every build (`--target deploy` still does) |

## Patches

`patches/*.patch` are applied in name order. A patch that upstream already merged is
skipped; one that no longer applies stops the configure step. To add one, commit the
change in a scratch branch and run `git format-patch -1 <commit> -o windows/patches`.
