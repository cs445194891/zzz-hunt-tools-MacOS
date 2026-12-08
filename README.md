# zzz-hunt-tools-MacOS

绝区零（iOS / PlayCover）打猎模式复刻与资源注入工具链。目标是把 PC 端 3DMigoto 的「打猎定位 → 资源替换」工作流迁移到 Metal 侧，最终形成可视化注入工具。

## 状态

| 阶段 | 内容 | 状态 |
|---|---|---|
| Phase 0 | 验证「跳过 ObjC draw 方法能否让网格消失」 | ✅ 通过 |
| Phase 1 | 可控打猎：候选池 + 冻结快照 + 文件控制通道 | ✅ 已联调通过（探针 v7→v9） |
| Phase 2 | Mac 端伴侣工具（本仓库） | ✅ v0.5 窗口版，已运行 |
| Phase 3 | 最小 buffer 替换 PoC | 未开始 |
| Phase 4 | 配置化注入 + 可视化工具 | 未开始 |

## Phase 0 证据（2026-12-08，已核实）

- 探针 `metal_probe_res_v6.dylib` 对 `indexCount == 62316` 的 draw 调用不转发原 IMP。
- 日志 `SKIP enabled=0 target=62316 candidates=10267`（3 个报告周期一致）。
- 视觉结果：罗宾主体 + 衣服消失，仅剩头部五官、头发、小配件（索引数 180/3930/4329/24033）。
- 结论：**ObjC draw hook 就是真实绘制路径**；打猎模式复刻可行，原最大失效条件（hook 仅为旁路观测）已排除。

## 核心概念

### 打猎模式的本质

3DMigoto 打猎不是 hash 反查，而是「跳过 draw call + 视觉差分定位」：按键循环切换 VB/IB/VS/PS，被选中的那一路跳过绘制，屏幕上对应部分消失，作者据此反推资源身份。hash 只是给选中项贴的标签，不是定位手段。

### 跨平台的硬边界

- PC hash 是 **D3D11 资源描述符指纹**（宽/高/格式/Usage/BindFlags 等），Metal 侧描述体系完全不同，无法复现或直接比对。
- 打猎定位不依赖 hash 跨平台一致，只依赖「跳过 → 消失」闭环，因此可以在 iOS 侧复刻。
- 可用的跨端锚点：拓扑量子（索引数）、排序后的候选编号、iOS 侧自有内容指纹。

### 探针与工具通信

- 探针（dylib）常驻游戏进程，维护候选池与 skip 开关。
- Mac 工具读写 `/tmp` 下的命令/日志文件，与探针解耦。
- 命令文件：`/tmp/zzz_hunt_cmd`（`rescan`/`next`/`prev`/`sel:N`/`off`），由 Mac 工具写、探针每秒读一次并清空。
- 状态文件：`/tmp/zzz_hunt_state`（`ENABLED`/`SELECTED`/`UPDATED`/`CANDCOUNT`/`CAND`；v8 起 CAND 附 hash_first/hash_last/ib_len，v9 起附 vertex_count），由探针每秒写出、Mac 工具每秒读取。
- Skip 门控：`/tmp/zzz_hunt_skip`（首字节 `1` 启用，删除即 1 秒内恢复）。
- 探针日志：`/tmp/metal_probe_res_v8.log`（直方图、内容 hash、命令响应）。
- 完整协议见 `PROTOCOL.md`。

## 目录结构

```
ProbeRes/metal_probe_res.c      # 探针源码（v9，hash + 顶点数 hunting）
MacTool/                        # SwiftUI 窗口 App（v0.5，Phase 2）
tools/hunt.sh                   # 命令行客户端（与 GUI 共用 /tmp 协议）
dist/ZZZHuntTool.app            # 已签名可双击运行（.gitignore 已排除）
backup-menubar/                 # 菜单栏版备份（不推送）
README.md / PROTOCOL.md
```

### GUI v0.5 功能

- 候选表：行号 / 标签 / indexCount / hits / 顶点数，固定列宽、行高 36；点击即选中（乐观更新），再次点击取消（发 `off`）。
- 排序：indexCount / hits / 顶点数表头可点切换升降序，默认 hits 降序；行号列不参与排序、不随表重排。
- 标签列默认"未备注"，可手填并持久化；`len`（ib_len）不在表格展示，仅在导出 JSON 中保留。
- 连接判定：按状态文件修改时间判活，超过 5 秒未更新显示离线——游戏关闭后残留文件不再误报「已连接」。
- 选择模式：点「选择」→ 全选/反选/勾选 → 「导出」写出选中元素 JSON（含 indexCount、hits、hash、字节长度、顶点数、手填记录）。
- 用普通 `WindowGroup`（macOS 27 上 MenuBarExtra 图标未渲染，已弃用）。

## 关键事实与口径

- 游戏包名：`com.HoYoverse.Nap`（PlayCover 容器）。
- 已验证的罗宾默认皮肤索引数：主体 62316，配件 180 / 3930 / 4329 / 24033（来源：PC mod `match_index_count` + iOS DRAW_IDX 实测命中）。
- 探针 hook 的真实 GPU 类：`AGXG17GFamilyRenderContext` / `AGXG17GFamilySampledRenderContext` / `_MTLIndirectRenderCommand`。
- 安全机制：`class_copyMethodList` + `class_getSuperclass` 沿继承链遍历；**不使用** `class_getInstanceMethod`（会触发 `+initialize` 崩溃）。

## 失效条件

1. 若某部件由多个 draw 合成（阴影/反射/描边），跳过单个 draw 可能无可见变化，需按资源组跳过。
2. 不同资源若 `indexCount` 相同会撞车，需在 Phase 3 引入 IB/VB hash 联合定位。
3. 间歇性绘制的资源（阴影/特效/LOD）可能不在 2 秒候选窗口内，需 `rescan` 重试。
