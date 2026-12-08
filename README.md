# ZZZ Hunt Tool (macOS)

English | [简体中文](README.zh-CN.md) | [繁體中文](README.zh-TW.md)

A macOS companion app for resource hunting in *Zenless Zone Zero* on iOS / PlayCover. It brings the 3DMigoto "skip a draw call and see what disappears" workflow to Metal: a probe running inside the game publishes a candidate list, and this app lets you pick a candidate, toggle skipping, and export its parameters for later use with a PC mod conversion script.

## Status

| Phase | Scope | Status |
|---|---|---|
| 0 | Verify that skipping an ObjC draw method removes a mesh | Passed |
| 1 | Controlled hunting: candidate pool, frozen snapshot, file control channel | Passed (probe v7–v9) |
| 2 | macOS companion app (this repository) | v0.7, running |
| 3 | Minimum buffer-replacement PoC | Not started |
| 4 | Configurable injection + visual tool | Not started |

## Quick start

1. Run the game under PlayCover with the resource probe dylib injected.
2. Launch `dist/ZZZHuntTool.app`. The status line turns connected when the probe writes fresh state.
3. Click **Rescan**, then click a row. The corresponding part of the character disappears on screen; click the same row again to cancel.
4. Enable the **SKIP** button to apply skipping globally, or leave it off to control selection only.
5. Use **Select** mode to tag multiple rows and export them as JSON.

The globe button at the top-right switches between English, Simplified Chinese, and Traditional Chinese. The app name stays `ZZZ Hunt Tool` in every language; the first launch uses English and later remembers your choice. The **Help → README** menu item opens this document in the active language.

## Directory

```
ProbeRes/metal_probe_res.c   Probe source (v9)
MacTool/                     SwiftUI app (v0.7)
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
