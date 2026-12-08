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
    let index: Int          // 探针冻结槽位编号（供 sel:N 使用，不显示为行号）
    let count: UInt64       // indexCount（资源拓扑指纹）
    let hits: Int           // 最近 2 秒命中次数
    let ibHash: String      // FNV-1a first-window，16-hex
    let ibHashLast: String  // FNV-1a last-window
    let ibLen: UInt64       // indexBuffer 字节长度（表格不展示，导出保留）
    let vcount: UInt64      // v9：顶点数 = max index + 1
    var id: Int { index }
}

// MARK: - 排序字段（表头点击切换升 / 降序；行号列不参与）
enum SortKey {
    case count   // indexCount
    case hits    // 命中数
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

// MARK: - 导出记录（字段名与内容不参与语言切换）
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

// MARK: - 三语支持
enum Lang: String, CaseIterable {
    case en = "en"
    case zhCN = "zhCN"
    case zhTW = "zhTW"

    // 菜单与按钮文案三语恒定，不随当前语言变化
    var menuTitle: String {
        switch self {
        case .en:    return "EN"
        case .zhCN:  return "简体"
        case .zhTW:  return "繁體"
        }
    }
}

struct L10n {
    enum Key: String {
        case waiting, noFile, offline, online
        case rescan, next, prev, off
        case select, done, selectAll, invert, exportN, selectedN
        case noCandidates
        case row, label, indexCount, hits, vcount
        case unlabeled
        case skipOn, skipOff
        case pinOn, pinOff
        case paths
        case exportTitle
    }

    let lang: Lang

    func tr(_ key: Key, _ args: CVarArg...) -> String {
        let s = Self.table[key]?[lang] ?? key.rawValue
        return args.isEmpty ? s : String(format: s, arguments: args)
    }

    private static let table: [Key: [Lang: String]] = [
        .waiting:      [.en: "Waiting for probe",
                        .zhCN: "等待探针状态",
                        .zhTW: "等待探針狀態"],
        .noFile:       [.en: "v9 probe not detected (state file missing)",
                        .zhCN: "未检测到 v9 探针（状态文件不存在）",
                        .zhTW: "未偵測到 v9 探針（狀態檔不存在）"],
        .offline:      [.en: "Probe offline (state file stale by %ds)",
                        .zhCN: "探针已离线（状态文件 %ds 未更新）",
                        .zhTW: "探針已離線（狀態檔 %ds 未更新）"],
        .online:       [.en: "Connected · %d candidates · %@",
                        .zhCN: "已连接 · %d 个候选 · %@",
                        .zhTW: "已連線 · %d 個候選 · %@"],
        .rescan:       [.en: "Rescan",   .zhCN: "重新扫描", .zhTW: "重新掃描"],
        .next:         [.en: "Next",     .zhCN: "下一项",   .zhTW: "下一項"],
        .prev:         [.en: "Prev",     .zhCN: "上一项",   .zhTW: "上一項"],
        .off:          [.en: "Off",      .zhCN: "取消",     .zhTW: "取消"],
        .select:       [.en: "Select",   .zhCN: "选择",     .zhTW: "選擇"],
        .done:         [.en: "Done",     .zhCN: "退出选择", .zhTW: "結束選擇"],
        .selectAll:    [.en: "Select All", .zhCN: "全选",   .zhTW: "全選"],
        .invert:       [.en: "Invert",   .zhCN: "反选",     .zhTW: "反選"],
        .exportN:      [.en: "Export (%d)", .zhCN: "导出 (%d)", .zhTW: "匯出 (%d)"],
        .selectedN:    [.en: "%d selected", .zhCN: "已选 %d",  .zhTW: "已選 %d"],
        .noCandidates: [.en: "No candidates · run Rescan first",
                        .zhCN: "候选表为空 · 请先重新扫描",
                        .zhTW: "候選表為空 · 請先重新掃描"],
        .row:          [.en: "Row",         .zhCN: "行号",     .zhTW: "行號"],
        .label:        [.en: "Label",       .zhCN: "标签",     .zhTW: "標籤"],
        .indexCount:   [.en: "Index Count", .zhCN: "索引数",   .zhTW: "索引數"],
        .hits:         [.en: "Hits",        .zhCN: "命中数",   .zhTW: "命中數"],
        .vcount:       [.en: "Vertices",    .zhCN: "顶点数",   .zhTW: "頂點數"],
        .unlabeled:    [.en: "Unlabeled",   .zhCN: "未备注",   .zhTW: "未備註"],
        .skipOn:       [.en: "SKIP on · click to disable",
                        .zhCN: "SKIP 开启中 · 点击关闭",
                        .zhTW: "SKIP 開啟中 · 點擊關閉"],
        .skipOff:      [.en: "SKIP off · click to enable",
                        .zhCN: "SKIP 关闭 · 点击开启",
                        .zhTW: "SKIP 關閉 · 點擊開啟"],
        .pinOn:        [.en: "Keep window on top · click to disable",
                        .zhCN: "窗口已置顶 · 点击取消",
                        .zhTW: "視窗已置頂 · 點擊取消"],
        .pinOff:       [.en: "Keep window on top",
                        .zhCN: "窗口置顶",
                        .zhTW: "視窗置頂"],
        .paths:        [.en: "Cmd → /tmp/zzz_hunt_cmd · State → /tmp/zzz_hunt_state · Gate → /tmp/zzz_hunt_skip",
                        .zhCN: "命令 → /tmp/zzz_hunt_cmd · 状态 → /tmp/zzz_hunt_state · 门控 → /tmp/zzz_hunt_skip",
                        .zhTW: "指令 → /tmp/zzz_hunt_cmd · 狀態 → /tmp/zzz_hunt_state · 門控 → /tmp/zzz_hunt_skip"],
        .exportTitle:  [.en: "Export Selected", .zhCN: "导出选中元素", .zhTW: "匯出選取項目"],
    ]
}

// MARK: - 状态模型
@MainActor
final class HuntModel: ObservableObject {
    @Published var candidates: [Candidate] = []
    @Published var selected: UInt64 = 0
    @Published var enabled = false
    @Published var updated = ""
    @Published var connected = false
    @Published var statusKind: StatusKind = .waiting

    enum StatusKind {
        case waiting
        case noFile
        case offline(Int)
        case online(Int)
    }

    // 首次启动默认英文，之后从 UserDefaults 恢复用户选择
    @Published var lang: Lang = {
        let key = "ZZZHuntTool.lang"
        if let s = UserDefaults.standard.string(forKey: key), let l = Lang(rawValue: s) { return l }
        return .en
    }()

    var l10n: L10n { L10n(lang: lang) }

    func setLang(_ l: Lang) {
        lang = l
        UserDefaults.standard.set(l.rawValue, forKey: "ZZZHuntTool.lang")
        refresh()
    }

    var statusText: String {
        switch statusKind {
        case .waiting:          return l10n.tr(.waiting)
        case .noFile:           return l10n.tr(.noFile)
        case .offline(let age): return l10n.tr(.offline, age)
        case .online(let n):    return l10n.tr(.online, n, updated)
        }
    }

    // 手填标签，持久化到 Application Support；空值显示为当前语言的「未备注」
    @Published var labels: [UInt64: String] = [:]
    private var labelsURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("ZZZHuntTool", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("labels.json")
    }

    // 乐观点击：点击后 2 秒内不回读 SELECTED，避免闪回
    private var optimisticUntil = Date.distantPast

    @Published var selecting = false
    @Published var checked: Set<Int> = []

    // 默认 indexCount 降序（大网格在前，便于定位主体）。行号列不参与排序。
    @Published var sortKey: SortKey = .count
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
    // 仅供导出使用：默认占位固定为旧值「未备注」，不随 UI 语言变化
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
    // 按状态文件修改时间判活：探针每秒重写；超过 5 秒未更新即视为离线。
    private func stateAgeSeconds() -> TimeInterval? {
        let fm = FileManager.default
        guard let attrs = try? fm.attributesOfItem(atPath: Proto.statePath),
              let mod = attrs[.modificationDate] as? Date else { return nil }
        return Date().timeIntervalSince(mod)
    }

    func refresh() {
        guard let text = try? String(contentsOfFile: Proto.statePath, encoding: .utf8) else {
            connected = false
            statusKind = .noFile
            return
        }
        let age = stateAgeSeconds() ?? .infinity
        guard age <= 5 else {
            connected = false
            statusKind = .offline(Int(age))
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
        if let s = readSelected, Date() > optimisticUntil { selected = s }
        statusKind = .online(cs.count)
    }

    func send(_ cmd: String) {
        try? cmd.write(toFile: Proto.cmdPath, atomically: true, encoding: .utf8)
    }

    // 再次点击已选中项 → 取消，发 off（不动 SKIP 总门控）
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

    // 表头点击排序；同列再点翻转方向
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

    // MARK: 选择模式与导出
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
        panel.title = l10n.tr(.exportTitle)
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

    // 打开指定语言的 README；三个菜单项并列，与当前界面语言解耦
    private func openReadme(_ name: String) {
        let url = Bundle.main.url(forResource: name, withExtension: "md")
            ?? Bundle.main.url(forResource: name, withExtension: "md", subdirectory: "Resources")
        guard let url = url else { return }
        NSWorkspace.shared.open(url)
    }

    var body: some Scene {
        WindowGroup {
            MainView().environmentObject(model)
        }
        .windowStyle(.automatic)
        .commands {
            CommandGroup(replacing: .help) {
                Button("README (English)") { openReadme("README") }
                Button("README (简体中文)") { openReadme("README.zh-CN") }
                Button("README (繁體中文)") { openReadme("README.zh-TW") }
            }
        }
    }
}

struct MainView: View {
    @EnvironmentObject var model: HuntModel
    // 窗口置顶仅本次运行有效，不持久化
    @State private var pinned = false

    private func togglePin() {
        pinned.toggle()
        let win = NSApp.keyWindow ?? NSApp.windows.first(where: { $0.isVisible })
        win?.level = pinned ? .floating : .normal
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: model.connected ? "wifi" : "wifi.slash")
                Text(model.statusText).font(.caption).lineLimit(1)
                Spacer()
                Button(action: { togglePin() }) {
                    Image(systemName: pinned ? "pin.fill" : "pin")
                        .rotationEffect(.degrees(45))
                }
                .buttonStyle(.borderless)
                .help(model.l10n.tr(pinned ? .pinOn : .pinOff))
                Menu {
                    ForEach(Lang.allCases, id: \.self) { l in
                        Button {
                            model.setLang(l)
                        } label: {
                            if l == model.lang {
                                Label(l.menuTitle, systemImage: "checkmark")
                            } else {
                                Text(l.menuTitle)
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 2) {
                        Image(systemName: "globe")
                        Text(model.lang.menuTitle)
                    }
                    .font(.caption2)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
            Divider()
            HStack(spacing: 6) {
                Button(model.l10n.tr(.rescan)) { model.send("rescan") }
                Button(model.l10n.tr(.next))   { model.send("next") }
                Button(model.l10n.tr(.prev))   { model.send("prev") }
                Button(model.l10n.tr(.off))    { model.send("off") }
            }
            Divider()
            HStack(spacing: 6) {
                Button(action: { model.toggleSelecting() }) {
                    Label(model.selecting ? model.l10n.tr(.done) : model.l10n.tr(.select),
                          systemImage: model.selecting ? "checkmark.circle.fill" : "square")
                }
                if model.selecting {
                    Button(model.l10n.tr(.selectAll)) { model.selectAll() }
                    Button(model.l10n.tr(.invert)) { model.invertSelection() }
                    Button(model.l10n.tr(.exportN, model.checked.count)) { model.exportSelected() }
                        .disabled(model.checked.isEmpty)
                }
                Spacer()
                Text(model.l10n.tr(.selectedN, model.checked.count))
                    .font(.caption2).foregroundColor(.secondary)
            }
            Divider()
            if model.candidates.isEmpty {
                Text(model.l10n.tr(.noCandidates))
                    .foregroundColor(.secondary).font(.caption)
            } else {
                HeaderRow()
                ScrollView {
                    LazyVStack(spacing: 2) {
                        // 行号按当前排序位置重新编号；底层 c.index 保留供 sel:N 使用
                        ForEach(Array(model.sortedCandidates.enumerated()), id: \.element.index) { position, c in
                            CandidateRow(c: c, row: position + 1)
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
                    Text(model.enabled ? model.l10n.tr(.skipOn) : model.l10n.tr(.skipOff))
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            Text(model.l10n.tr(.paths))
                .font(.caption2).foregroundColor(.secondary)
        }
        .padding(12)
        .frame(width: 460)
    }
}

// MARK: - 表头（列名居中；行号列不排序；其余三列可排序）
struct HeaderRow: View {
    @EnvironmentObject var model: HuntModel

    private func indicator(_ key: SortKey) -> String {
        guard model.sortKey == key else { return "" }
        return model.sortAsc ? " ▲" : " ▼"
    }

    var body: some View {
        HStack(spacing: Grid.gap) {
            if model.selecting { Spacer().frame(width: Grid.check) }
            Text(model.l10n.tr(.row))
                .font(.caption2).foregroundColor(.secondary)
                .frame(width: Grid.idx, alignment: .center)
            Text(model.l10n.tr(.label))
                .font(.caption2).foregroundColor(.secondary)
                .frame(width: Grid.label, alignment: .center)
            Button { model.tapSort(.count) } label: {
                Text(model.l10n.tr(.indexCount) + indicator(.count))
                    .font(.system(.caption2, design: .monospaced))
                    .foregroundColor(model.sortKey == .count ? .accentColor : .secondary)
            }
            .buttonStyle(.plain)
            .frame(width: Grid.count, alignment: .center)
            Button { model.tapSort(.hits) } label: {
                Text(model.l10n.tr(.hits) + indicator(.hits))
                    .font(.system(.caption2, design: .monospaced))
                    .foregroundColor(model.sortKey == .hits ? .accentColor : .secondary)
            }
            .buttonStyle(.plain)
            .frame(width: Grid.hits, alignment: .center)
            Button { model.tapSort(.vcount) } label: {
                Text(model.l10n.tr(.vcount) + indicator(.vcount))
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
struct CandidateRow: View {
    @EnvironmentObject var model: HuntModel
    let c: Candidate
    let row: Int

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
            Text("\(row)")
                .frame(width: Grid.idx, alignment: .center)
                .font(.system(.caption2, design: .monospaced))
            TextField(model.l10n.tr(.unlabeled), text: Binding(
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
