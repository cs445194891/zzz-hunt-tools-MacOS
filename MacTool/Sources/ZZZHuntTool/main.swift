import SwiftUI

// MARK: - 通信协议（探针 v7 与本工具共用）
enum Proto {
    static let statePath = "/tmp/zzz_hunt_state"   // 探针写：候选表 + 状态
    static let cmdPath   = "/tmp/zzz_hunt_cmd"     // 工具写：命令
    static let gatePath  = "/tmp/zzz_hunt_skip"    // 工具写：skip 总门控（首字节 1 启用）
}

// MARK: - 候选条目
struct Candidate: Identifiable, Equatable {
    let index: Int        // 冻结列表编号
    let count: UInt64     // indexCount（资源指纹）
    let hits: Int         // 最近 2 秒命中次数
    var id: Int { index }

    var label: String {
        switch count {
        case 62316: return "主体 / 衣服"
        case 4329:  return "配件 A"
        case 3930:  return "配件 B"
        case 24033: return "配件 C"
        case 180:   return "配件 D"
        default:    return "未分类"
        }
    }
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

    private var timer: Timer? = nil

    init() {
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    func refresh() {
        guard let text = try? String(contentsOfFile: Proto.statePath, encoding: .utf8) else {
            connected = false
            status = "未检测到 v7 探针（状态文件不存在）"
            return
        }
        connected = true
        var cs: [Candidate] = []
        for line in text.split(separator: "\n") {
            let p = line.split(separator: " ")
            guard let key = p.first else { continue }
            switch key {
            case "ENABLED":
                enabled = p.count > 1 && p[1] == "1"
            case "SELECTED":
                if p.count > 1 { selected = UInt64(p[1]) ?? 0 }
            case "UPDATED":
                updated = p.dropFirst().joined(separator: " ")
            case "CAND":
                if p.count >= 4,
                   let idx = Int(p[1]),
                   let cnt = UInt64(p[2]),
                   let hits = Int(p[3]) {
                    cs.append(Candidate(index: idx, count: cnt, hits: hits))
                }
            default:
                break
            }
        }
        candidates = cs
        status = connected ? "已连接 · \(cs.count) 个候选 · \(updated)" : "未连接"
    }

    func send(_ cmd: String) {
        try? cmd.write(toFile: Proto.cmdPath, atomically: true, encoding: .utf8)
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
}

// MARK: - 普通窗口 App（菜单栏图标在 macOS 27 未渲染，改用标准窗口）
@main
struct ZZZHuntToolApp: App {
    @StateObject private var model = HuntModel()

    var body: some Scene {
        WindowGroup {
            MenuContent().environmentObject(model)
        }
        .windowStyle(.automatic)
    }
}

struct MenuContent: View {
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
            if model.candidates.isEmpty {
                Text("候选表为空 · 先 rescan").foregroundColor(.secondary).font(.caption)
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(model.candidates) { c in
                            HStack(spacing: 6) {
                                Text("\(c.index)").frame(width: 18, alignment: .trailing)
                                Text(c.label)
                                Spacer()
                                Text("idx \(c.count)").foregroundColor(.secondary)
                                Text("\(c.hits)").foregroundColor(.secondary).frame(width: 40, alignment: .trailing)
                            }
                            .font(.system(.caption, design: .monospaced))
                            .contentShape(Rectangle())
                            .onTapGesture { model.send("sel:\(c.index)") }
                            .background(c.count == model.selected ? Color.accentColor.opacity(0.18) : Color.clear)
                            .cornerRadius(4)
                        }
                    }
                }
                .frame(height: 300)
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
            Text("命令 → /tmp/zzz_hunt_cmd · 门控 → /tmp/zzz_hunt_skip")
                .font(.caption2).foregroundColor(.secondary)
        }
        .padding(12)
        .frame(width: 380)
    }
}
