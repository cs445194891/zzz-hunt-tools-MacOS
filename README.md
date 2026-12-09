# ZZZ Hunt Tool (macOS)

English | [简体中文](README.zh-CN.md) | [繁體中文](README.zh-TW.md)

A macOS companion app for resource hunting in *Zenless Zone Zero* on iOS / PlayCover. It brings the 3DMigoto "skip a draw call and see what disappears" workflow to Metal: a probe running inside the game publishes a candidate list, and this app lets you pick a candidate, toggle skipping, and export its parameters for later use with a PC mod conversion script.

<!-- PUBLIC-SCOPE:START -->
- Platform: macOS on Apple Silicon (M-series) Macs, running the iOS client of *Zenless Zone Zero* through PlayCover.
- What it does: lists draw-call candidates from the running scene, lets you suppress one candidate at a time to see which part of the character it draws, and exports the identifiers you find to a JSON file.
- What it is for: locating the identifiers of character parts for local, non-competitive resource-study workflows. No game account data is read, written, or transmitted.
- Not covered: changing game files, altering gameplay, gaining a competitive advantage, or use on official servers where third-party tools are prohibited. The tool is provided for private, single-player study only, and only where permitted by the game's terms of service.
- Version note: this documentation describes the published v0.9 release with the v9 probe. Candidate identifiers are runtime values and vary with client version, character, and scene.
- Official site: [NoFade](https://nocharacterfade.top/tools/zzz-hunt-tool/) — more tools and the free character fade fix are listed there.
<!-- PUBLIC-SCOPE:END -->

## Requirements

- macOS on Apple Silicon (M-series) Mac
- PlayCover with the iOS client of *Zenless Zone Zero* installed
- The release archive (`ZZZHuntTool-v0.9-macOS-arm64.zip`) or a source checkout with Xcode Command Line Tools

### Path notes

In the paths below, `/Users/<username>/` means the current macOS login user's home directory; `<username>` is a placeholder — replace it with your actual local username. This document records no specific account or machine name.

```text
App plugin directory:
/Users/<username>/Library/Containers/io.playcover.PlayCover/Applications/com.HoYoverse.Nap.app/Frameworks/UserPlugins/

PlayTools plugin directory:
/Users/<username>/Library/Containers/io.playcover.PlayCover/PlayTools/UserPlugins/com.HoYoverse.Nap/
```

## Install

### 1. Deploy the probe (recommended: prebuilt release)

The companion app does not inject into the game by itself. A probe dylib must be placed into both PlayCover plugin directories before the game is launched.

1. Download the latest `ZZZHuntTool-v*.macOS-arm64.zip` from the repository's **Releases** page.
2. Unzip it. The archive contains `ZZZHuntTool.app`, `metal_probe_res_v9.dylib`, and this README in three languages.
3. Fully quit the game and PlayCover.
4. Back up any existing file with the same name in both target directories.
5. Copy `metal_probe_res_v9.dylib` into **both** directories above.
6. Launch the game by **clicking its icon in the PlayCover GUI** (do not run the binary from the command line — that triggers sandbox validation and crashes on startup).
7. Open `ZZZHuntTool.app` from the unzipped folder. The status line reads `Connected` once the probe writes fresh state (updated within the last 5 seconds).

Keep only one probe version deployed at a time; remove the old one before installing a new one. Other injection modules may coexist as long as file names differ — back up before adding or removing any dylib.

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

## Workflow

1. With the probe deployed, launch the game from PlayCover and open `ZZZHuntTool.app`. Wait for `Connected`.
2. **Prepare the scene first.** Open the character's page, select the character, click the hanger icon at the bottom-left, then rotate / zoom / drag the model into a clear pose. Scanning in a crowded scene renders too many elements and makes the candidate list hard to judge.
3. Click **Rescan**. The probe freezes the draws observed in the last 2 seconds into a candidate list. Rows are sorted by `indexCount` descending by default (large meshes first); click a column header to sort by that column, and click again to reverse.
4. **Turn on the SKIP button** — this is the master gate. With the gate off, clicking a row only records a selection and the screen does not change.
5. With the gate on, click a row: draws with that `indexCount` are suppressed, and the corresponding part disappears on screen. Click the same row again to clear the selection; the part returns. To stop all skipping, turn the SKIP button off.
6. To collect several parts, enter **Select** mode, tick the rows, then click **Export (n)** to save a JSON file. Row labels are stored locally in `~/Library/Application Support/ZZZHuntTool/labels.json` and are included in the export.

> **Note:** Index counts, hashes, and vertex counts are runtime properties. Values such as `62316` in examples are version- and character-specific — do not assume they apply to another build. The export JSON uses fixed English field names regardless of UI language.

### Reading the status line

| Status | Meaning | What to do |
| --- | --- | --- |
| `Connected · N candidates · …` | Probe state file is fresh | Ready to rescan |
| `Probe offline (state file stale by Ns)` | State file exists but is older than 5 seconds | Game closed, or probe not loaded — quit and relaunch the game from PlayCover |
| `No probe state file detected` | State file does not exist | Check that the dylib is in **both** plugin directories and that the game was launched from the PlayCover GUI |

### Troubleshooting

- **Candidate list is empty after Rescan:** no draws were observed in the last 2 seconds. Keep the character model visible and rescan.
- **Clicking a row changes nothing:** the SKIP gate is off. Turn it on and click the row again.
- **Too many rows to judge:** narrow the scene as in step 2, then rescan. Large `indexCount` values usually correspond to the body or clothing; small ones to separate parts such as eyes or accessories.
- **Game crashes at launch:** verify only one probe dylib is present per directory, the file is ad-hoc signed, and the game was launched from the PlayCover GUI rather than the command line.
- **App window is behind the game:** use the pin button beside the globe to keep it on top for this session only.

## Interface

The globe button at the top-right switches between English, Simplified Chinese, and Traditional Chinese; the pin button beside it keeps the window on top for this session only. The app name stays `ZZZ Hunt Tool` in every language; the first launch uses English and later remembers your choice. The **Help** menu lists three README entries — one per language — that open that document directly.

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

## Directory

```
ProbeRes/metal_probe_res.c   Probe source (v9)
MacTool/                     SwiftUI app (v0.9)
tools/hunt.sh                Command-line client
dist/ZZZHuntTool.app         Signed app, ready to launch
PROTOCOL.md                  /tmp file protocol shared by probe, GUI, and CLI
README*.md                   This document in three languages
```

## Notes

- The app and CLI communicate only through three files in `/tmp`: command, state, and gate. No network access and no game-process injection from the app itself.
- Exported JSON uses fixed English field names regardless of UI language.
- Full protocol details are in `PROTOCOL.md`.
