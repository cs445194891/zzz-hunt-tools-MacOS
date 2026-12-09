# ZZZ Hunt Tool（macOS）

[English](README.md) | 简体中文 | [繁體中文](README.zh-TW.md)

绝区零（iOS / PlayCover）资源打猎的 macOS 伴侣工具。把 3DMigoto「跳过某一次绘制、观察哪个部件消失」的工作流搬到 Metal 侧：游戏内探针输出候选表，本工具负责选中候选、控制跳过、导出参数，供后续 PC mod 转换脚本使用。

## 环境要求

- Apple Silicon（M 系列）Mac，macOS 系统
- 已安装 PlayCover，并通过其安装《绝区零》iOS 客户端
- 发布包 `ZZZHuntTool-v0.9-macOS-arm64.zip`，或带 Xcode Command Line Tools 的源码检出

### 路径说明

下文 `/Users/<用户名>/` 表示当前 macOS 登录用户的主目录，`<用户名>` 为占位符，请按本机实际用户名替换。本文不记录任何具体账号名或机器名。

```text
应用插件目录：
/Users/<用户名>/Library/Containers/io.playcover.PlayCover/Applications/com.HoYoverse.Nap.app/Frameworks/UserPlugins/

PlayTools 插件目录：
/Users/<用户名>/Library/Containers/io.playcover.PlayCover/PlayTools/UserPlugins/com.HoYoverse.Nap/
```

## 安装

### 1. 部署探针（推荐：使用成品发布包）

本工具本身不会注入游戏。需要先把探针 dylib 放入 PlayCover 的两个插件目录，再启动游戏。

1. 从仓库的 **Releases** 页面下载最新的 `ZZZHuntTool-v*.macOS-arm64.zip`。
2. 解压。包内包含 `ZZZHuntTool.app`、`metal_probe_res_v9.dylib`，以及三种语言的本说明文档。
3. 完整退出游戏与 PlayCover。
4. 备份两个目标目录中已存在的同名文件。
5. 将 `metal_probe_res_v9.dylib` 复制到上述**两个**目录。
6. 通过 **PlayCover 图形界面点击游戏图标启动**（不要用命令行直接运行游戏二进制，否则会触发沙箱校验导致闪退）。
7. 打开发布包中的 `ZZZHuntTool.app`。探针写入 5 秒内的新状态后，顶部状态行显示「已连接」。

同一时间只保留一个版本的探针；安装新版本前先移除旧版本。其他注入模块只要文件名不同即可共存；增删任何 dylib 前请先备份。

### 从源码编译探针（可选）

仅当你想修改探针，或没有与你版本匹配的成品 dylib 时才需要。需要 Xcode Command Line Tools（提供 `clang`）。在仓库根目录执行：

```sh
clang -shared -fPIC -O2 -o metal_probe_res_v9.dylib ProbeRes/metal_probe_res.c -framework Foundation
```

然后从上面安装步骤的第 3 步继续。

### 卸载

1. 完整退出游戏与 PlayCover。
2. 从两个目录删除 `metal_probe_res_v9.dylib`。
3. 如做过备份，用备份恢复原文件。
4. 重新启动游戏。探针不修改游戏文件，移除 dylib 即回到未安装状态。

## 使用流程

1. 部署探针后从 PlayCover 启动游戏，打开 `ZZZHuntTool.app`，等待状态行显示「已连接」。
2. **先整理场景。** 打开角色页面、选中角色，点击左下角的衣撑图标，旋转、缩放、拖动模型到合适位置。在拥挤场景中扫描会渲染过多元素，候选表难以判断。
3. 点击「重新扫描」。探针会把最近 2 秒观测到的绘制冻结为候选表。默认按索引数（indexCount）从大到小排序，大网格在前；点击表头可按该列排序，再点一次反转。
4. **打开「SKIP」按钮**，这是总门控。门控关闭时，点击行只记录选中项，画面不会变化。
5. 门控开启后点击某行：该索引数的绘制被跳过，对应部件从画面消失；再次点击同一行取消选中，部件恢复。要停止全部跳过，关闭 SKIP 按钮。
6. 需要收集多个部件时，进入「选择」模式勾选多行，点击「导出 (n)」保存 JSON。行标签保存在本机 `~/Library/Application Support/ZZZHuntTool/labels.json`，并会一并导出。

> **注意：** 索引数、哈希与顶点数都是运行时属性。示例中的 `62316` 一类数值与版本、角色相关，请勿假定在其他版本同样成立。导出 JSON 的字段名固定为英文，不随界面语言变化。

### 状态行含义

| 状态 | 含义 | 处理 |
| --- | --- | --- |
| `已连接 · N 个候选 · …` | 探针状态文件在 5 秒内更新 | 可开始扫描 |
| `探针已离线（状态文件 Ns 未更新）` | 状态文件存在但超过 5 秒 | 游戏已关闭或探针未加载——退出后从 PlayCover 重新启动游戏 |
| `未检测到 v9 探针（状态文件不存在）` | 状态文件不存在 | 检查 dylib 是否同时放入两个插件目录，且游戏是否从 PlayCover 图形界面启动 |

### 常见问题

- **扫描后候选表为空：** 最近 2 秒没有观测到绘制。保持角色模型可见后再扫描。
- **点击行画面无变化：** SKIP 门控处于关闭状态。打开后重新点击该行。
- **候选行太多难以判断：** 按上一步整理场景后重新扫描。索引数大的通常是身体或衣服，小数值多为眼睛、配饰等独立部件。
- **游戏启动时闪退：** 确认每个目录只有一个探针 dylib、文件已 ad-hoc 签名，且游戏是从 PlayCover 图形界面启动而非命令行。
- **工具窗口被游戏遮挡：** 点击地球按钮旁的图钉，仅本次运行置顶。

## 界面说明

右上角的地球按钮切换英文、简体中文、繁体中文；旁边的图钉按钮用于窗口置顶，仅本次运行有效。应用名称在所有语言下均为 `ZZZHunt Tool`；首次启动默认英文，之后记住选择。「帮助」菜单中并列三个 README 项，分别打开对应语言的文档。

## 命令行

`tools/hunt.sh` 与 GUI 共用同一套 `/tmp` 协议，不依赖应用运行。

```
./hunt.sh status               状态摘要
./hunt.sh list                 候选表
./hunt.sh rescan               重新扫描最近 2 秒的绘制
./hunt.sh sel N                选中编号 N
./hunt.sh select-idx 62316     按索引数选中
./hunt.sh next | prev | off    切换 / 取消选中
./hunt.sh gate on | off        SKIP 总门控
./hunt.sh export [file]        导出选中项为 JSON
./hunt.sh raw                  原样输出状态文件
```

执行 `./hunt.sh help` 查看完整用法。

## 目录结构

```
ProbeRes/metal_probe_res.c   探针源码（v9）
MacTool/                     SwiftUI 应用（v0.9）
tools/hunt.sh                命令行客户端
dist/ZZZHuntTool.app         已签名应用，可直接双击
PROTOCOL.md                  探针、GUI、CLI 共用的 /tmp 文件协议
README*.md                    本文档的三种语言版本
```

## 说明

- 应用与命令行只通过 `/tmp` 下的三个文件通信：命令、状态、门控；不联网，应用本身也不注入游戏进程。
- 导出 JSON 的字段名固定为英文，不随界面语言变化。
- 完整协议见 `PROTOCOL.md`。
