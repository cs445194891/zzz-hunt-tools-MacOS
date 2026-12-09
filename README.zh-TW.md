# ZZZ Hunt Tool（macOS）

[English](README.md) | [简体中文](README.zh-CN.md) | 繁體中文

絕區零（iOS / PlayCover）資源打獵的 macOS 伴侶工具。把 3DMigoto「跳過某一次繪製、觀察哪個部件消失」的工作流搬到 Metal 側：遊戲內探針輸出候選表，本工具負責選取候選、控制跳過、匯出參數，供後續 PC mod 轉換腳本使用。

## 環境需求

- Apple Silicon（M 系列）Mac，macOS 系統
- 已安裝 PlayCover，並透過其安裝《絕區零》iOS 用戶端
- 發布包 `ZZZHuntTool-v0.9-macOS-arm64.zip`，或具備 Xcode Command Line Tools 的原始碼檢出

### 路徑說明

下文 `/Users/<使用者名稱>/` 表示當前 macOS 登入使用者的家目錄，`<使用者名稱>` 為占位符，請依本機實際使用者名稱替換。本文不記錄任何特定帳號或機器名稱。

```text
應用程式外掛目錄：
/Users/<使用者名稱>/Library/Containers/io.playcover.PlayCover/Applications/com.HoYoverse.Nap.app/Frameworks/UserPlugins/

PlayTools 外掛目錄：
/Users/<使用者名稱>/Library/Containers/io.playcover.PlayCover/PlayTools/UserPlugins/com.HoYoverse.Nap/
```

## 安裝

### 1. 部署探針（建議：使用成品發布包）

本工具本身不會注入遊戲。需先把探針 dylib 放入 PlayCover 的兩個外掛目錄，再啟動遊戲。

1. 從倉庫的 **Releases** 頁面下載最新的 `ZZZHuntTool-v*.macOS-arm64.zip`。
2. 解壓。包內包含 `ZZZHuntTool.app`、`metal_probe_res_v9.dylib`，以及三種語言的本說明文件。
3. 完整結束遊戲與 PlayCover。
4. 備份兩個目標目錄中已存在的同名檔案。
5. 將 `metal_probe_res_v9.dylib` 複製到上述**兩個**目錄。
6. 透過 **PlayCover 圖形介面點擊遊戲圖示啟動**（不要用命令列直接執行遊戲二進位檔，否則會觸發沙箱驗證導致閃退）。
7. 開啟發布包中的 `ZZZHuntTool.app`。探針寫入 5 秒內的新狀態後，頂部狀態列會顯示「已連線」。

同一時間只保留一個版本的探針；安裝新版本前先移除舊版本。其他注入模組只要檔名不同即可共存；增刪任何 dylib 前請先備份。

### 從原始碼編譯探針（可選）

僅當你想修改探針，或沒有與你版本相符的成品 dylib 時才需要。需要 Xcode Command Line Tools（提供 `clang`）。在倉庫根目錄執行：

```sh
clang -shared -fPIC -O2 -o metal_probe_res_v9.dylib ProbeRes/metal_probe_res.c -framework Foundation
```

然後從上面安裝步驟的第 3 步繼續。

### 卸載

1. 完整結束遊戲與 PlayCover。
2. 從兩個目錄刪除 `metal_probe_res_v9.dylib`。
3. 如做過備份，用備份還原原檔案。
4. 重新啟動遊戲。探針不修改遊戲檔案，移除 dylib 即回到未安裝狀態。

## 使用流程

1. 部署探針後從 PlayCover 啟動遊戲，開啟 `ZZZHuntTool.app`，等待狀態列顯示「已連線」。
2. **先整理場景。** 開啟該角色頁面、選取角色，點擊左下角的衣架圖示，旋轉、縮放、拖曳模型到合適位置。在擁擠場景中掃描會渲染過多元素，候選表難以判斷。
3. 點擊「重新掃描」。探針會把最近 2 秒觀測到的繪製凍結為候選表。預設按索引數（indexCount）由大到小排序，大網格在前；點擊欄標題可依該欄排序，再點一次反轉。
4. **開啟「SKIP」按鈕**，這是總門控。門控關閉時，點擊列只記錄選取項目，畫面不會變化。
5. 門控開啟後點擊某列：該索引數的繪製被跳過，對應部件會從畫面消失；再次點擊同一列取消選取，部件恢復。要停止全部跳過，關閉 SKIP 按鈕。
6. 需要收集多個部件時，進入「選擇」模式勾選多列，點擊「匯出 (n)」儲存 JSON。列標籤保存在本機 `~/Library/Application Support/ZZZHuntTool/labels.json`，並會一併匯出。

> **注意：** 索引數、雜湊與頂點數都是執行時屬性。範例中的 `62316` 一類數值與版本、角色相關，請勿假定在其他版本同樣成立。匯出 JSON 的欄位名稱固定為英文，不隨介面語言變化。

### 狀態列含義

| 狀態 | 含義 | 處理 |
| --- | --- | --- |
| `已連線 · N 個候選 · …` | 探針狀態檔在 5 秒內更新 | 可開始掃描 |
| `探針已離線（狀態檔 Ns 未更新）` | 狀態檔存在但超過 5 秒 | 遊戲已關閉或探針未載入——結束後從 PlayCover 重新啟動遊戲 |
| `未偵測到 v9 探針（狀態檔不存在）` | 狀態檔不存在 | 檢查 dylib 是否同時放入兩個外掛目錄，且遊戲是否從 PlayCover 圖形介面啟動 |

### 常見問題

- **掃描後候選表為空：** 最近 2 秒沒有觀測到繪製。保持角色模型可見後重新掃描。
- **點擊列畫面無變化：** SKIP 門控處於關閉狀態。開啟後重新點擊該列。
- **候選列太多難以判斷：** 按上一步整理場景後重新掃描。索引數大的通常是身體或衣服，小數值多為眼睛、配飾等獨立部件。
- **遊戲啟動時閃退：** 確認每個目錄只有一個探針 dylib、檔案已 ad-hoc 簽章，且遊戲是從 PlayCover 圖形介面啟動而非命令列。
- **工具視窗被遊戲遮擋：** 點擊地球按鈕旁的圖釘，僅本次運行置頂。

## 介面說明

右上角的地球按鈕切換英文、簡體中文、繁體中文；旁邊的圖釘按鈕用於視窗置頂，僅本次運行有效。應用程式名稱在所有語言下均為 `ZZZHunt Tool`；首次啟動預設英文，之後記住選擇。「說明」選單中並列三個 README 項目，分別開啟對應語言的文件。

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

## 目錄結構

```
ProbeRes/metal_probe_res.c   探針原始碼（v9）
MacTool/                     SwiftUI 應用程式（v0.9）
tools/hunt.sh                命令列用戶端
dist/ZZZHuntTool.app         已簽章應用程式，可直接雙擊
PROTOCOL.md                  探針、GUI、CLI 共用的 /tmp 檔案協定
README*.md                    本文件的三種語言版本
```

## 說明

- 應用程式與命令列只透過 `/tmp` 下的三個檔案溝通：命令、狀態、門控；不連網，應用程式本身也不注入遊戲行程。
- 匯出 JSON 的欄位名稱固定為英文，不隨介面語言變化。
- 完整協定見 `PROTOCOL.md`。
