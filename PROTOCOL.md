# 探针 ↔ Mac 工具通信协议

三个 `/tmp` 文件构成全部接口，进程间完全解耦。两侧各有一个每秒运行的轮询线程。

## 1. `/tmp/zzz_hunt_cmd`（工具 → 探针，命令）

单行文本。探针每秒读取一次，读取后立即清空（截断为 0 字节），因此每条命令只执行一次。

| 命令 | 语义 |
|---|---|
| `rescan` | 扫描 DRAW_IDX 直方图中 `last_seen` 在最近 2 秒内的 indexCount，去重、按数值升序编号、冻结为候选表；选中槽位归零 |
| `next` | 选中槽位 +1（到顶则停在最后一项） |
| `prev` | 选中槽位 −1（到底则停在 0） |
| `sel:N` | 直接选中第 N 项（N 从 1 起，越界则夹到边界） |
| `off` | 清除当前目标（`SELECTED=0`），不跳过任何 draw |

## 2. `/tmp/zzz_hunt_state`（探针 → 工具，状态）

探针每秒整体重写。格式：

```
ENABLED 0|1
SELECTED <indexCount>
UPDATED <HH:MM:SS>
CANDCOUNT <n>
CAND <编号> <indexCount> <最近命中数>
CAND ...
```

- `ENABLED`：skip 总门控状态（1 = 当前会跳过目标 draw）。
- `SELECTED`：当前目标的 indexCount；0 = 无目标。
- `CAND`：冻结候选表，`编号` 从 1 起，`最近命中数` 是 rescan 时的累计 count。

## 3. `/tmp/zzz_hunt_skip`（工具 → 探针，总门控）

首字节为 ASCII `1` 时启用跳过，其余（含文件不存在）为关闭。这是一个独立的保险开关：即使有选中目标，门控关闭时也不跳过任何 draw。删除文件即 1 秒内恢复。

## 候选池口径（冻结快照）

- 数据来源：DRAW_IDX 直方图（K2 draw hook 记录的 `indexCount`）。
- 时间窗：仅 `last_seen` 在 `g_now_sec - 2` 之后的条目入选。主角持续绘制，必然在窗口内；间歇性资源（阴影/特效/LOD）可能漏掉，需再次 `rescan`。
- 稳定性：`rescan` 后候选表冻结，编号不再随时间漂移；`next/prev/sel:N` 只操作冻结表；再次 `rescan` 才重扫重编号。
- 排序：按 indexCount 数值升序，不用调用频次（频次随场景变化会导致重排）。

## 时间戳实现

`hent` 结构带 `last_seen` 字段，draw hook 命中时写入 `g_now_sec`。`g_now_sec` 由控制线程每秒用 `clock_gettime(CLOCK_MONOTONIC)` 更新一次——热路径无时钟系统调用。

## 已知限制

- indexCount 单点定位：不同资源若 indexCount 相同会撞车（Phase 3 需引入 IB/VB hash 联合定位）。
- 仅 IB/VB：未 hook shader 状态，无法枚举 VS/PS。
- 跳过多 draw 合成的部件：阴影/反射/描边各有独立 draw，跳过单个可能无可见变化。
