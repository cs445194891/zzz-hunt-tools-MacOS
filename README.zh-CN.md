# ZZZ Hunt Tool（macOS）

[English](README.md) | 简体中文 | [繁體中文](README.zh-TW.md)

绝区零（iOS / PlayCover）资源打猎的 macOS 伴侣工具。把 3DMigoto「跳过某一次绘制、观察哪个部件消失」的工作流搬到 Metal 侧：游戏内探针输出候选表，本工具负责选中候选、控制跳过、导出参数，供后续 PC mod 转换脚本使用。

## 状态

| 阶段 | 内容 | 状态 |
|---|---|---|
| Phase 0 | 验证跳过 ObjC draw 方法能让网格消失 | 已通过 |
| Phase 1 | 可控打猎：候选池 + 冻结快照 + 文件控制通道 | 已通过（探针 v7–v9） |
| Phase 2 | Mac 端伴侣工具（本仓库） | v0.7，已运行 |
| Phase 3 | 最小 buffer 替换 PoC | 未开始 |
| Phase 4 | 配置化注入 + 可视化工具 | 未开始 |

## 快速开始

1. 在 PlayCover 中启动游戏，并注入资源探针 dylib。
2. 打开 `dist/ZZZHuntTool.app`。探针写入新状态后，顶部状态行会显示已连接。
3. 点击「重新扫描」，再点击任意行——角色对应部件会从画面消失；再次点击同一行取消。
4. 打开「SKIP」按钮可全局启用跳过；关闭时仅控制选中项。
5. 进入「选择」模式可勾选多行并导出 JSON。

右上角的地球按钮切换英文、简体中文、繁体中文。应用名称在所有语言下均为 `ZZZ Hunt Tool`；首次启动默认英文，之后记住选择。「帮助 → README」会按当前语言打开对应文档。

## 目录结构

```
ProbeRes/metal_probe_res.c   探针源码（v9）
MacTool/                     SwiftUI 应用（v0.7）
tools/hunt.sh                命令行客户端
dist/ZZZHuntTool.app         已签名应用，可直接双击
PROTOCOL.md                  探针、GUI、CLI 共用的 /tmp 文件协议
README*.md                    本文档的三种语言版本
```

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

## 说明

- 应用与命令行只通过 `/tmp` 下的三个文件通信：命令、状态、门控；不联网，应用本身也不注入游戏进程。
- 导出 JSON 的字段名固定为英文，不随界面语言变化。
- 完整协议见 `PROTOCOL.md`。
