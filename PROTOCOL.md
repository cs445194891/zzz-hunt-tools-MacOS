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
CAND <编号> <indexCount> <最近命中数> <hash_first> <hash_last> <ib_len_bytes> <vertex_count>
CAND ...
```

- `ENABLED`：skip 总门控状态（1 = 当前会跳过目标 draw）。
- `SELECTED`：当前目标的 indexCount；0 = 无目标。
- `CAND`：冻结候选表，`编号` 从 1 起，`最近命中数` 是 rescan 时的累计 count。
- **v8 扩展字段**（探针 v8+、GUI v0.3+）：`hash_first` / `hash_last` 是 16 位十六进制 FNV-1a（对 indexBuffer 的前 4KB / 后 4KB 计算），`ib_len_bytes` 是索引 buffer 字节长度。
- **v9 扩展字段**（探针 v9+、GUI v0.5+）：`vertex_count` 是顶点数 = 该 draw 实际消费的索引区间内 `max(index)+1`，按 `indexType`（MTLIndexType 0=UInt16 / 1=UInt32）解析，从 `indexBufferOffset` 起扫描，每个 DRAW_IDX 条目只扫一次。`vertex_count` 与 PC mod 的 `vertex_count` 口径不一定相等（存在未被索引引用的顶点时会偏小）。旧版探针只有前 3～6 字段，GUI 与 CLI 均向后兼容（缺失字段显示 `—` / 0）。

### hash 的来源与用途

draw hook 在每次绘制时把 `indexBuffer`（`drawIndexedPrimitives:` 第 5 参数 a5）的内容 hash 与 `indexCount`（a3）绑定：先由 `record_content` 按 buffer 指针算 FNV-1a 存入内容表，`link_ib_to_draw` 再把 hash/len 写入对应 DRAW_IDX 条目，`rescan` 时随候选一起冻结。

用途：导出给 PC mod 转换脚本做资源比对。注意这是 **iOS 侧自有的内容指纹**，与 3DMigoto 的 descriptor hash 算法不同，不能跨端直接比对——它的价值是稳定标识"同一个 iOS 资源"。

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

- 连接判定：GUI 按状态文件修改时间判活，超过 5 秒未更新即显示离线——游戏/探针关闭后残留文件不会再误报「已连接」。
- indexCount 单点定位：不同资源若 indexCount 相同会撞车（Phase 3 需引入 IB/VB hash 联合定位）。
- 仅 IB/VB：未 hook shader 状态，无法枚举 VS/PS。
- 跳过多 draw 合成的部件：阴影/反射/描边各有独立 draw，跳过单个可能无可见变化。

## 命令行客户端 `tools/hunt.sh`

与 GUI 共用同一套 `/tmp` 协议，供脚本化操作与 PC mod 转换脚本比对使用。无需 GUI、无需编译。

```bash
./tools/hunt.sh status                 # 状态摘要
./tools/hunt.sh rescan                 # 重扫候选
./tools/hunt.sh list                   # 候选表（含 hash / len）
./tools/hunt.sh sel 252                # 按编号选中
./tools/hunt.sh select-idx 62316       # 按 indexCount 选中
./tools/hunt.sh gate on|off            # SKIP 总门控
./tools/hunt.sh export /tmp/out.json   # 导出当前选中项为 JSON（含 hash/len）
./tools/hunt.sh raw                    # 原样输出状态文件
```

导出的 JSON 结构：

```json
{
  "indexCount": 62316,
  "hits": 43730,
  "ibHashFirst": "a1b2...",
  "ibHashLast": "c3d4...",
  "ibLen": 124632,
  "vcount": 62316,
  "label": "手填记录"
}
```

`label` 字段在 GUI 中手填后导出会带上；CLI 单独导出时为空（CLI 不读写 labels.json）。GUI 的手填标签持久化在 `~/Library/Application Support/ZZZHuntTool/labels.json`。
