import SwiftUI
import AppKit

// MARK: - 通信协议（探针 v9 与本工具共用；命令行脚本亦走这三个文件）
enum Proto {
    static let statePath = "/tmp/zzz_hunt_state"   // 探针写：候选表 + 状态
    static let cmdPath   = "/tmp/zzz_hunt_cmd"     // 工具/CLI 写：命令
    static let gatePath  = "/tmp/zzz_hunt_skip"    // 工具/CLI 写：skip 总门控（首字节 1 启用）
}

// MARK: - 候选条目（v0.5：v9 探针带顶点数；len 仅导出保留）
struct Candidate: Identifiable, Equatable {
    let index: Int          // 冻结列表编号（行号，不参与排序）
    let count: UInt64       // indexCount（资源拓扑指纹）
    let hits: Int           // 最近 2 秒命中次数
    let ibHash: String      // FNV-1a first-window，16-hex
    let ibHashLast: String  // FNV-1a last-window
    let ibLen: UInt64       // indexBuffer 字节长度（表格不展示，导出保留）
    let vcount: UInt64      // v9：顶点数 = max index + 1
    var id: Int { index }
}

// MARK: - 排序字段（表头点击切换升 / 降序；idx 行号不参与）
enum SortKey {
    case count   // indexCount
    case hits    // 命中次数
    case vcount  // 顶点数
}

// MARK: - 列宽（表头与数据行共用，保证对齐）
enum Grid {
    static let check: CGFloat = 16
    static let idx: CGFloat = 36
    static let label: CGFloat = 96
    static let count: CGFloat = 96
    static let hits: CGFloat = 56
    static let vcount: CGFloat = 68
    static let gap: CGFloat = 6
}

// MARK: - 导出记录
struct ExportItem: Codable {
    let indexCount: UInt64
    let hits: Int
    let ibHashFirst: String
    let ibHashLast: String
    let ibLen: UInt64
    let vcount: UInt64
    let label: String
}
struct ExportDoc: Codable {
    let exportedAt: String
    let probe: String
    let items: [ExportItem]
}

// MARK: - 状态模型
@MainActor
final class HuntModel: ObservableObject {
    @Published var candidates: [Candidate] = []
    @Published var selected: UInt64 = 0
    @Published var enabled = false
    @Published var updated = ""
    @Published var status = "等待探针状态"
    @Published var connected = false

    // 手填标签，默认"未备注"，持久化到 Application Support
    @Published var labels: [UInt64: String] = [:]
    private var labelsURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("ZZZHuntTool", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("labels.json")
    }

    // 意见6：乐观点击——点击后 2 秒内不回读 SELECTED，避免闪回
    private var optimisticUntil = Date.distantPast

    // 意见4：选择模式
    @Published var selecting = false
    @Published var checked: Set<Int> = []

    // 排序：默认 hits 降序（意见3）。行号列不参与排序。
    @Published var sortKey: SortKey = .hits
    @Published var sortAsc = false

    var sortedCandidates: [Candidate] {
        candidates.sorted { a, b in
            switch sortKey {
            case .count:  return sortAsc ? a.count < b.count : a.count > b.count
            case .hits:   return sortAsc ? a.hits < b.hits : a.hits > b.hits
            case .vcount: return sortAsc ? a.vcount < b.vcount : a.vcount > b.vcount
            }
        }
    }

    private var timer: Timer? = nil

    init() {
        loadLabels()
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    // MARK: 标签持久化
    private func loadLabels() {
        guard let data = try? Data(contentsOf: labelsURL),
              let dict = try? JSONDecoder().decode([String: String].self, from: data) else { return }
        var out: [UInt64: String] = [:]
        for (k, v) in dict { if let n = UInt64(k) { out[n] = v } }
        labels = out
    }
    private func saveLabels() {
        var dict: [String: String] = [:]
        for (k, v) in labels { dict[String(k)] = v }
        if let data = try? JSONEncoder().encode(dict) { try? data.write(to: labelsURL) }
    }
    func label(for c: UInt64) -> String {
        let t = labels[c]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return t.isEmpty ? "未备注" : t
    }
    func setLabel(_ text: String, for c: UInt64) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { labels.removeValue(forKey: c) } else { labels[c] = t }
        saveLabels()
    }

    // MARK: 状态刷新
    // 意见5：按状态文件修改时间判活——探针每秒重写；超过 5 秒未更新即视为未连接，
    // 解决游戏关闭后残留文件仍显示"已连接"的误判。
    private func stateAgeSeconds() -> TimeInterval? {
        let fm = FileManager.default
        guard let attrs = try? fm.attributesOfItem(atPath: Proto.statePath),
              let mod = attrs[.modificationDate] as? Date else { return nil }
        return Date().timeIntervalSince(mod)
    }

    func refresh() {
        guard let text = try? String(contentsOfFile: Proto.statePath, encoding: .utf8) else {
            connected = false
            status = "未检测到 v9 探针（状态文件不存在）"
            return
        }
        let age = stateAgeSeconds() ?? .infinity
        guard age <= 5 else {
            connected = false
            status = "探针已离线（状态文件 \(Int(age))s 未更新）"
            candidates = []
            return
        }
        connected = true
        var cs: [Candidate] = []
        var readSelected: UInt64? = nil
        for line in text.split(separator: "\n") {
            let p = line.split(separator: " ")
            guard let key = p.first else { continue }
            switch key {
            case "ENABLED":
                enabled = p.count > 1 && p[1] == "1"
            case "SELECTED":
                if p.count > 1 { readSelected = UInt64(p[1]) ?? 0 }
            case "UPDATED":
                updated = p.dropFirst().joined(separator: " ")
            case "CAND":
                guard p.count >= 4, let idx = Int(p[1]), let cnt = UInt64(p[2]),
                      let hits = Int(p[3]) else { continue }
                // v9 扩展字段（向后兼容旧 4 字段格式）
                let hf = p.count >= 5 ? String(p[4]) : "—"
                let hl = p.count >= 6 ? String(p[5]) : "—"
                let ln = p.count >= 7 ? (UInt64(p[6]) ?? 0) : 0
                let vc = p.count >= 8 ? (UInt64(p[7]) ?? 0) : 0
                cs.append(Candidate(index: idx, count: cnt, hits: hits,
                                    ibHash: hf, ibHashLast: hl, ibLen: ln, vcount: vc))
            default: break
            }
        }
        candidates = cs
        // 意见6：乐观窗口内忽略状态回读的 SELECTED
        if let s = readSelected, Date() > optimisticUntil { selected = s }
        status = "已连接 · \(cs.count) 个候选 · \(updated)"
    }

    func send(_ cmd: String) {
        try? cmd.write(toFile: Proto.cmdPath, atomically: true, encoding: .utf8)
    }

    // 意见6：点击即本地选中，异步发命令
    // 本轮意见3：再次点击已选中项 → 取消，发 off（不动 SKIP 总门控）
    func clickSelect(_ c: Candidate) {
        optimisticUntil = Date().addingTimeInterval(2.0)
        if selected == c.count {
            selected = 0
            send("off")
        } else {
            selected = c.count
            send("sel:\(c.index)")
        }
    }

    // 本轮意见2：表头点击排序；同列再点翻转方向
    func tapSort(_ key: SortKey) {
        if sortKey == key {
            sortAsc.toggle()
        } else {
            sortKey = key
            sortAsc = true
        }
    }

    func toggleGate() {
        let fm = FileManager.default
        if fm.fileExists(atPath: Proto.gatePath) {
            try? fm.removeItem(atPath: Proto.gatePath)
        } else {
            try? "1".write(toFile: Proto.gatePath, atomically: true, encoding: .utf8)
        }
        refresh()
    }

    // MARK: 意见4：选择模式与导出
    func toggleSelecting() {
        selecting.toggle()
        if !selecting { checked.removeAll() }
    }
    func selectAll() { checked = Set(candidates.map { $0.index }) }
    func invertSelection() {
        checked = Set(candidates.map { $0.index }).subtracting(checked)
    }
    func exportSelected() {
        let chosen = candidates.filter { checked.contains($0.index) }
        guard !chosen.isEmpty else { return }
        let items = chosen.map {
            ExportItem(indexCount: $0.count, hits: $0.hits,
                       ibHashFirst: $0.ibHash, ibHashLast: $0.ibHashLast,
                       ibLen: $0.ibLen, vcount: $0.vcount, label: label(for: $0.count))
        }
        let fmt = DateFormatter(); fmt.dateFormat = "yyyy-MM-dd HH:mm:ss"
        let doc = ExportDoc(exportedAt: fmt.string(from: Date()), probe: "v9", items: items)
        guard let data = try? JSONEncoder.prettyPrinted.encode(doc) else { return }

        let panel = NSSavePanel()
        panel.nameFieldStringValue = "zzz_hunt_export.json"
        panel.allowedContentTypes = [.json]
        panel.title = "导出选中元素"
        panel.begin { resp in
            if resp == .OK, let url = panel.url {
                try? data.write(to: url)
            }
        }
    }
}

extension JSONEncoder {
    static let prettyPrinted: JSONEncoder = {
        let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]; return e
    }()
}

// MARK: - 普通窗口 App
@main
struct ZZZHuntToolApp: App {
    @StateObject private var model = HuntModel()

    var body: some Scene {
        WindowGroup {
            MainView().environmentObject(model)
        }
        .windowStyle(.automatic)
    }
}

struct MainView: View {
    @EnvironmentObject var model: HuntModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: model.connected ? "wifi" : "wifi.slash")
                Text(model.status).font(.caption).lineLimit(1)
            }
            Divider()
            HStack(spacing: 6) {
                Button("rescan") { model.send("rescan") }
                Button("next")   { model.send("next") }
                Button("prev")   { model.send("prev") }
                Button("off")    { model.send("off") }
            }
            Divider()
            // 意见4：选择模式
            HStack(spacing: 6) {
                Button(action: { model.toggleSelecting() }) {
                    Label(model.selecting ? "退出选择" : "选择", systemImage: model.selecting ? "checkmark.circle.fill" : "square")
                }
                if model.selecting {
                    Button("全选") { model.selectAll() }
                    Button("反选") { model.invertSelection() }
                    Button("导出 (\(model.checked.count))") { model.exportSelected() }
                        .disabled(model.checked.isEmpty)
                }
                Spacer()
                Text("已选 \(model.checked.count)").font(.caption2).foregroundColor(.secondary)
            }
            Divider()
            if model.candidates.isEmpty {
                Text("候选表为空 · 先 rescan").foregroundColor(.secondary).font(.caption)
            } else {
                // 本轮意见2：表头（idx / indexCount 可点击排序）
                HeaderRow()
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(model.sortedCandidates) { c in
                            CandidateRow(c: c)
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                .frame(height: 320)
            }
            Divider()
            Button(action: { model.toggleGate() }) {
                HStack {
                    Image(systemName: model.enabled ? "bolt.fill" : "bolt")
                    Text(model.enabled ? "SKIP 开启中 · 点击关闭" : "SKIP 关闭 · 点击开启")
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            Text("命令 → /tmp/zzz_hunt_cmd · 状态 → /tmp/zzz_hunt_state · 门控 → /tmp/zzz_hunt_skip")
                .font(.caption2).foregroundColor(.secondary)
        }
        .padding(12)
        .frame(width: 460)
    }
}

// MARK: - 表头（列名居中；行号列不排序；count/hits/顶点可排序）
struct HeaderRow: View {
    @EnvironmentObject var model: HuntModel

    private func indicator(_ key: SortKey) -> String {
        guard model.sortKey == key else { return "" }
        return model.sortAsc ? " ▲" : " ▼"
    }

    var body: some View {
        HStack(spacing: Grid.gap) {
            if model.selecting { Spacer().frame(width: Grid.check) }
            Text("行号")
                .font(.caption2).foregroundColor(.secondary)
                .frame(width: Grid.idx, alignment: .center)
            Text("标签")
                .font(.caption2).foregroundColor(.secondary)
                .frame(width: Grid.label, alignment: .center)
            Button { model.tapSort(.count) } label: {
                Text("indexCount\(indicator(.count))")
                    .font(.system(.caption2, design: .monospaced))
                    .foregroundColor(model.sortKey == .count ? .accentColor : .secondary)
            }
            .buttonStyle(.plain)
            .frame(width: Grid.count, alignment: .center)
            Button { model.tapSort(.hits) } label: {
                Text("hits\(indicator(.hits))")
                    .font(.system(.caption2, design: .monospaced))
                    .foregroundColor(model.sortKey == .hits ? .accentColor : .secondary)
            }
            .buttonStyle(.plain)
            .frame(width: Grid.hits, alignment: .center)
            Button { model.tapSort(.vcount) } label: {
                Text("顶点\(indicator(.vcount))")
                    .font(.system(.caption2, design: .monospaced))
                    .foregroundColor(model.sortKey == .vcount ? .accentColor : .secondary)
            }
            .buttonStyle(.plain)
            .frame(width: Grid.vcount, alignment: .center)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - 单行（固定列宽；行高 36；乐观点击）
// v0.5：行号 / 标签 / indexCount / hits / 顶点；len 不在表格展示（导出保留）
struct CandidateRow: View {
    @EnvironmentObject var model: HuntModel
    let c: Candidate

    var body: some View {
        HStack(spacing: Grid.gap) {
            if model.selecting {
                Image(systemName: model.checked.contains(c.index) ? "checkmark.square.fill" : "square")
                    .foregroundColor(.accentColor)
                    .frame(width: Grid.check)
                    .onTapGesture {
                        if model.checked.contains(c.index) { model.checked.remove(c.index) }
                        else { model.checked.insert(c.index) }
                    }
            }
            Text("\(c.index)")
                .frame(width: Grid.idx, alignment: .center)
                .font(.system(.caption2, design: .monospaced))
            TextField("未备注", text: Binding(
                get: { model.labels[c.count] ?? "" },
                set: { model.setLabel($0, for: c.count) }
            ))
            .textFieldStyle(.roundedBorder)
            .frame(width: Grid.label)
            .font(.caption)
            Text("\(c.count)")
                .frame(width: Grid.count, alignment: .center)
                .font(.system(.caption2, design: .monospaced))
                .lineLimit(1)
                .foregroundColor(.secondary)
            Text("\(c.hits)")
                .frame(width: Grid.hits, alignment: .center)
                .font(.system(.caption2, design: .monospaced))
                .foregroundColor(.secondary)
            Text(c.vcount > 0 ? "\(c.vcount)" : "—")
                .frame(width: Grid.vcount, alignment: .center)
                .font(.system(.caption2, design: .monospaced))
                .foregroundColor(.secondary)
        }
        .frame(height: 36)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture { model.clickSelect(c) }
        .background(
            RoundedRectangle(cornerRadius: 4)
                .fill(c.count == model.selected ? Color.accentColor.opacity(0.18) : Color.clear)
        )
    }
}
