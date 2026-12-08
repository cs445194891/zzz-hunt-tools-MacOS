# ZZZ Hunt Tool（macOS）

[English](README.md) | [简体中文](README.zh-CN.md) | 繁體中文

絕區零（iOS / PlayCover）資源打獵的 macOS 伴侶工具。把 3DMigoto「跳過某一次繪製、觀察哪個部件消失」的工作流搬到 Metal 側：遊戲內探針輸出候選表，本工具負責選取候選、控制跳過、匯出參數，供後續 PC mod 轉換腳本使用。

## 狀態

| 階段 | 內容 | 狀態 |
|---|---|---|
| Phase 0 | 驗證跳過 ObjC draw 方法能讓網格消失 | 已通過 |
| Phase 1 | 可控打獵：候選池 + 凍結快照 + 檔案控制通道 | 已通過（探針 v7–v9） |
| Phase 2 | Mac 端伴侶工具（本倉庫） | v0.7，已運行 |
| Phase 3 | 最小 buffer 替換 PoC | 未開始 |
| Phase 4 | 配置化注入 + 視覺化工具 | 未開始 |

## 快速開始

1. 在 PlayCover 中啟動遊戲，並注入資源探針 dylib。
2. 開啟 `dist/ZZZHuntTool.app`。探針寫入新狀態後，頂部狀態列會顯示已連線。
3. 點擊「重新掃描」，再點擊任意列——角色對應部件會從畫面消失；再次點擊同一列取消。
4. 開啟「SKIP」按鈕可全域啟用跳過；關閉時僅控制選取項目。
5. 進入「選擇」模式可勾選多列並匯出 JSON。

右上角的地球按鈕切換英文、簡體中文、繁體中文。應用程式名稱在所有語言下均為 `ZZZ Hunt Tool`；首次啟動預設英文，之後記住選擇。「說明 → README」會依當前語言開啟對應文件。

## 目錄結構

```
ProbeRes/metal_probe_res.c   探針原始碼（v9）
MacTool/                     SwiftUI 應用程式（v0.7）
tools/hunt.sh                命令列用戶端
dist/ZZZHuntTool.app         已簽章應用程式，可直接雙擊
PROTOCOL.md                  探針、GUI、CLI 共用的 /tmp 檔案協定
README*.md                    本文件的三種語言版本
```

## 命令列

`tools/hunt.sh` 與 GUI 共用同一套 `/tmp` 協定，不依賴應用程式運行。

```
./hunt.sh status               狀態摘要
./hunt.sh list                 候選表
./hunt.sh rescan               重新掃描最近 2 秒的繪製
./hunt.sh sel N                選取編號 N
./hunt.sh select-idx 62316     依索引數選取
./hunt.sh next | prev | off    切換 / 取消選取
./hunt.sh gate on | off        SKIP 總門控
./hunt.sh export [file]        匯出選取項目為 JSON
./hunt.sh raw                  原樣輸出狀態檔
```

執行 `./hunt.sh help` 查看完整用法。

## 說明

- 應用程式與命令列只透過 `/tmp` 下的三個檔案溝通：命令、狀態、門控；不連網，應用程式本身也不注入遊戲行程。
- 匯出 JSON 的欄位名稱固定為英文，不隨介面語言變化。
- 完整協定見 `PROTOCOL.md`。
