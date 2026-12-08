# ZZZ Hunt Tool (macOS)

English | [简体中文](README.zh-CN.md) | [繁體中文](README.zh-TW.md)

A macOS companion app for resource hunting in *Zenless Zone Zero* on iOS / PlayCover. It brings the 3DMigoto "skip a draw call and see what disappears" workflow to Metal: a probe running inside the game publishes a candidate list, and this app lets you pick a candidate, toggle skipping, and export its parameters for later use with a PC mod conversion script.

## Deploy the probe

The companion app does not inject into the game by itself. A probe dylib must be placed into two PlayCover plugin directories before the game is launched. The prebuilt dylib in the release archive is the recommended path — no compiler needed.

### Requirements

- macOS on Apple Silicon (M-series) Mac
- PlayCover with the iOS client of *Zenless Zone Zero* installed

### Path notes

In the paths below, `/Users/<username>/` means the current macOS login user's home directory; `<username>` is a placeholder — replace it with your actual local username. This document records no specific account or machine name.

```text
App plugin directory:
/Users/<username>/Library/Containers/io.playcover.PlayCover/Applications/com.HoYoverse.Nap.app/Frameworks/UserPlugins/

PlayTools plugin directory:
/Users/<username>/Library/Containers/io.playcover.PlayCover/PlayTools/UserPlugins/com.HoYoverse.Nap/
```

### Install (recommended: prebuilt release)

1. Download the latest `ZZZHuntTool-v*.macOS-arm64.zip` from the repository's **Releases** page.
2. Unzip it. The archive contains `ZZZHuntTool.app`, `metal_probe_res_v9.dylib`, and this README in three languages.
3. Fully quit the game and PlayCover.
4. Back up any existing file with the same name in both target directories.
5. Copy `metal_probe_res_v9.dylib` into **both** directories above.
6. Launch the game by **clicking its icon in the PlayCover GUI** (do not run the binary from the command line — that triggers sandbox validation and crashes on startup).
7. Open `ZZZHuntTool.app` from the unzipped folder. The status line turns connected once the probe writes fresh state; click **Rescan** to build the candidate list.

Index counts in the table are runtime draw-call properties and depend on the client version and the character currently on screen. Numbers such as `62316` in examples are version-specific — do not assume they apply to another build.

### Build the probe from source (optional)

Only needed if you want to modify the probe, or if no prebuilt dylib matches your version. Requires Xcode Command Line Tools (`clang`). From the repository root:

```sh
clang -shared -fPIC -O2 -o metal_probe_res_v9.dylib ProbeRes/metal_probe_res.c -framework Foundation
```

Then continue from step 3 of the install instructions above.

### Uninstall

1. Fully quit the game and PlayCover.
2. Delete `metal_probe_res_v9.dylib` from both directories.
3. Restore any backups you made.
4. Restart the game. The probe does not modify game files, so removing the dylib restores the original behavior.

### Notes

- Keep only one probe version deployed at a time; remove the old one before installing a new one.
- Other injection modules may coexist as long as file names differ; back up before adding or removing any dylib.
- The app communicates with the probe only through `/tmp` files. No game-account data is read or written.

## Quick start

1. With the probe deployed, launch the game from PlayCover.
2. Launch `ZZZHuntTool.app` from the release archive. The status line turns connected when the probe writes fresh state.
3. Click **Rescan**, then click a row. The corresponding part of the character disappears on screen; click the same row again to cancel.
4. Enable the **SKIP** button to apply skipping globally, or leave it off to control selection only.
5. Use **Select** mode to tag multiple rows and export them as JSON.

> **Tip:** To hunt elements for a specific character, open that character's page, select the character, click the hanger icon at the bottom-left, then rotate / zoom / drag the model into a suitable position before scanning. Scanning in a crowded scene renders too many elements and makes the candidate list hard to judge.

The globe button at the top-right switches between English, Simplified Chinese, and Traditional Chinese; the pin button beside it keeps the window on top for this session only. The app name stays `ZZZ Hunt Tool` in every language; the first launch uses English and later remembers your choice. The **Help** menu lists three README entries — one per language — that open that document directly.

## Directory

```
ProbeRes/metal_probe_res.c   Probe source (v9)
MacTool/                     SwiftUI app (v0.9)
tools/hunt.sh                Command-line client
dist/ZZZHuntTool.app         Signed app, ready to launch
PROTOCOL.md                  /tmp file protocol shared by probe, GUI, and CLI
README*.md                   This document in three languages
```

## Command line

`tools/hunt.sh` uses the same `/tmp` protocol as the GUI and does not require the app.

```
./hunt.sh status                State summary
./hunt.sh list                  Candidate table
./hunt.sh rescan                Rescan the last 2 seconds of draws
./hunt.sh sel N                 Select candidate number N
./hunt.sh select-idx 62316      Select by indexCount
./hunt.sh next | prev | off     Move selection / clear it
./hunt.sh gate on | off         Global SKIP gate
./hunt.sh export [file]         Export the selected item as JSON
./hunt.sh raw                   Raw state file
```

Run `./hunt.sh help` for the full list.

## Notes

- The app and CLI communicate only through three files in `/tmp`: command, state, and gate. No network access and no game-process injection from the app itself.
- Exported JSON uses fixed English field names regardless of UI language.
- Full protocol details are in `PROTOCOL.md`.
