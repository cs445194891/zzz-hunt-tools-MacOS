#!/bin/zsh
# hunt.sh - ZZZ 打猎模式命令行客户端（与 Mac GUI 共用同一套 /tmp 文件协议）
# 用途：脚本化操作探针、导出候选表给 PC mod 转换脚本比对。
# 协议见 PROTOCOL.md。所有操作仅读写 /tmp 文件，不依赖 GUI。

STATE=/tmp/zzz_hunt_state
CMD=/tmp/zzz_hunt_cmd
GATE=/tmp/zzz_hunt_skip

usage() {
  cat <<'EOF'
用法: hunt.sh <命令> [参数]

  status              显示当前状态摘要
  list                列出候选表（编号 / indexCount / 命中 / hash / len / 顶点数）
  rescan              重新扫描最近 2 秒的绘制候选
  sel <N>             选中编号 N（对应状态文件 CAND 第一列）
  select-idx <IDX>    按 indexCount 选中（如 62316）
  next / prev         切换到下/上一个候选
  off                 取消选中（target=0）
  gate on|off         开/关 SKIP 总门控
  export [file]       导出选中元素 JSON（含 hash/len/顶点数）；默认 stdout，给 file 则写文件
  raw                 原样输出状态文件
  help                本帮助

示例:
  ./hunt.sh rescan
  ./hunt.sh select-idx 62316
  ./hunt.sh gate on
  ./hunt.sh export /tmp/robin.json
  ./hunt.sh list | grep 62316
EOF
}

send() { printf '%s' "$1" > "$CMD"; }

sel_by_idx() {
  local target="$1"
  local line
  line=$(grep -E "^CAND [0-9]+ ${target} " "$STATE" 2>/dev/null | head -1)
  if [ -z "$line" ]; then
    echo "未找到 indexCount=$target，先 rescan 并确认该资源在场景中" >&2
    return 1
  fi
  local n=$(echo "$line" | awk '{print $2}')
  send "sel:$n"
  echo "selected CAND $n (idx=$target)"
}

case "${1:-help}" in
  status)
    [ -f "$STATE" ] || { echo "状态文件不存在，探针未运行"; exit 1; }
    grep -E "^(ENABLED|SELECTED|UPDATED|CANDCOUNT)" "$STATE"
    ;;
  list)
    [ -f "$STATE" ] || { echo "状态文件不存在，探针未运行"; exit 1; }
    echo "编号  indexCount  命中      hash_first        hash_last         len        顶点数"
    grep "^CAND " "$STATE" | awk '{printf "%-5s %-11s %-8s %-17s %-17s %-11s %s\n", $2, $3, $4, $5, $6, $7, $8}'
    ;;
  rescan)   send rescan; echo "rescan 已下发，等 1 秒后 list" ;;
  sel)      send "sel:${2:?需要编号}"; echo "sel:$2 已下发" ;;
  select-idx) sel_by_idx "${2:?需要 indexCount}" ;;
  next)     send next; echo "next 已下发" ;;
  prev)     send prev; echo "prev 已下发" ;;
  off)      send off; echo "off 已下发" ;;
  gate)
    case "${2:-}" in
      on)  printf '1' > "$GATE"; echo "gate ON" ;;
      off) rm -f "$GATE" 2>/dev/null; echo "gate OFF" ;;
      *)   echo "用法: hunt.sh gate on|off" >&2; exit 1 ;;
    esac
    ;;
  export)
    [ -f "$STATE" ] || { echo "状态文件不存在，探针未运行"; exit 1; }
    # 导出当前选中项（SELECTED 是 indexCount 值）；可选第二参数为输出文件
    outfile="$2"
    tgt=$(grep "^SELECTED " "$STATE" | awk '{print $2}')
    [ -z "$tgt" ] && { echo "无选中项"; exit 1; }
    row=$(grep -E "^CAND [0-9]+ ${tgt} " "$STATE" | head -1)
    [ -z "$row" ] && { echo "选中项不在候选表"; exit 1; }
    idx=$(echo "$row" | awk '{print $3}')
    hits=$(echo "$row" | awk '{print $4}')
    hf=$(echo "$row" | awk '{print $5}')
    hl=$(echo "$row" | awk '{print $6}')
    ln=$(echo "$row" | awk '{print $7}')
    vc=$(echo "$row" | awk '{print $8}')
    # v7 及更早的状态文件无 hash/len/顶点字段，填空值保证 JSON 合法
    [ -z "$hf" ] && hf="—"
    [ -z "$hl" ] && hl="—"
    [ -z "$ln" ] && ln=0
    [ -z "$vc" ] && vc=0
    json=$(printf '{\n  "indexCount": %s,\n  "hits": %s,\n  "ibHashFirst": "%s",\n  "ibHashLast": "%s",\n  "ibLen": %s,\n  "vcount": %s,\n  "label": ""\n}\n' "$idx" "$hits" "$hf" "$hl" "$ln" "$vc")
    if [ -n "$outfile" ]; then printf '%s' "$json" > "$outfile"; echo "已导出到 $outfile"; else printf '%s' "$json"; fi
    ;;
  raw)   [ -f "$STATE" ] && cat "$STATE" || echo "状态文件不存在" ;;
  help)  usage ;;
  *)     usage; exit 1 ;;
esac
