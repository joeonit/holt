// HoltBar: holt in the macOS menu bar. It shows accounts, limits, machines, running work and what
// needs you, and it manages them: add accounts and machines, set roles and limits, answer workers,
// merge, cancel, discard, and keep usage history for the Stats tab.
// Every refresh runs `holt dash --json`; every change runs a holt command (no shell, no Terminal),
// except signing an account in, which is the vendor's own browser login and runs in Terminal.
// Build: macos/HoltBar/build.sh
import AppKit
import Charts
import ServiceManagement
import SwiftUI

// MARK: - Model (decoded loosely from `holt dash --json`, so new fields never break the app)

typealias JSON = [String: Any]

extension Dictionary where Key == String, Value == Any {
  func s(_ k: String) -> String? {
    if let v = self[k] as? String, !v.isEmpty { return v }
    if let v = self[k] as? NSNumber { return v.stringValue }
    return nil
  }
  func d(_ k: String) -> Double? { (self[k] as? NSNumber)?.doubleValue ?? (self[k] as? String).flatMap(Double.init) }
  func i(_ k: String) -> Int? { d(k).map { Int($0) } }
  func b(_ k: String) -> Bool? { self[k] as? Bool }
}

/// Limits an account can have of its own; anything not set follows the global setting.
let limitKeys = ["pause_5h", "pause_7d", "downgrade_5h", "no_fable_7d", "max_workers"]
let limitDefaults: [String: Int] = ["pause_5h": 90, "pause_7d": 95, "downgrade_5h": 75, "no_fable_7d": 80, "warn_amber": 50, "warn_red": 80]

struct Account: Identifiable {
  let raw: JSON
  var id: String { raw.s("account") ?? "?" }
  var vendor: String { raw.s("vendor") ?? "" }
  var machine: String { raw.s("machine") ?? "local" }
  var fiveHour: Double? { raw.d("five_hour") }
  var sevenDay: Double? { raw.d("seven_day") }
  var signedIn: Bool? { raw.b("signed_in") }
  var level: String { raw.s("level") ?? "unknown" }
  var running: Int { raw.i("running") ?? 0 }
  var email: String? { raw.s("email") }
  var lastEmail: String? { raw.s("last_email") }
  var plan: String? { raw.s("plan") }
  var fiveReset: Date? { Fmt.date(raw["five_resets_epoch"] ?? raw["five_resets"]) }
  var sevenReset: Date? { Fmt.date(raw["seven_resets_epoch"] ?? raw["seven_resets"]) }
  var usageAge: Int? { raw.i("usage_age_s") }
  var source: String? { raw.s("usage_source") }
  var role: String { raw.s("role") ?? "both" }
  var isDefault: Bool { raw.b("default") ?? false }
  var overrides: [String] { raw["overrides"] as? [String] ?? [] }
  func limit(_ k: String) -> Int? { (raw["limits"] as? JSON)?.i(k) }
  var takesWork: Bool { role == "both" || role == "worker" }
}

struct Machine: Identifiable {
  let raw: JSON
  var id: String { raw.s("name") ?? "?" }
  var host: String { raw.s("host") ?? "-" }
  var isLocal: Bool { host == "-" }
  var reachable: Bool { raw.b("reachable") ?? false }
  var slots: Int { raw.i("slots") ?? 0 }
  var running: Int { raw.i("running") ?? 0 }
  var memFreeGB: Double { (raw.d("mem_free_mb") ?? 0) / 1024 }
  var memTotalGB: Double { (raw.d("mem_total_mb") ?? 0) / 1024 }
  var diskFreeGB: Double? { raw.d("disk_free_mb").map { $0 / 1024 } }
  var diskTotalGB: Double? { raw.d("disk_total_mb").map { $0 / 1024 } }
  var load: String { raw.s("load") ?? "?" }
  var cpus: Int { raw.i("cpus") ?? 0 }
  var os: String { raw.s("os") ?? "" }
  var power: String { raw.s("power") ?? "" }
  var roles: [String] { raw["roles"] as? [String] ?? [] }
  var tmux: String { raw.s("tmux").flatMap { $0 == "-" ? nil : $0 } ?? "" }
  var onBattery: Bool { power.contains("Battery") }
  var versions: String {
    [("holt", raw.s("holt")), ("claude", raw.s("claude")), ("codex", raw.s("codex")), ("agy", raw.s("agy"))]
      .compactMap { n, v in v.map { "\(n) \($0)" } }.joined(separator: " · ")
  }
}

struct Job: Identifiable {
  let raw: JSON
  var id: String { (raw.s("machine") ?? "") + "/" + (raw.s("job") ?? "") }
  var task: String { raw.s("task") ?? "?" }
  var title: String { raw.s("title") ?? "" }
  var repo: String { raw.s("repo") ?? "" }
  var state: String { raw.s("state") ?? "?" }
  var account: String { raw.s("account") ?? "" }
  var machine: String { raw.s("machine") ?? "" }
  var model: String { [raw.s("model"), raw.s("effort")].compactMap { $0 }.joined(separator: " · ") }
  var activity: String { raw.s("activity") ?? "" }
  var started: Date? { Fmt.date(raw["started"]) }
  var idle: Int? { raw.i("idle_s") }
  var commits: Int { raw.i("ahead") ?? 0 }
  var cost: String { raw.s("cost") ?? "" }
}

struct Attention: Identifiable {
  let raw: JSON
  var id: String { (raw.s("root") ?? "") + "#" + (raw.s("id") ?? "") }
  var task: String { raw.s("id") ?? "?" }
  var title: String { raw.s("title") ?? "" }
  var repo: String { raw.s("repo") ?? "" }
  var root: String { raw.s("root") ?? "" }
  var status: String { raw.s("status") ?? "" }
  var summary: String { raw.s("summary") ?? "" }
  var account: String { raw.s("account") ?? "" }
}

struct TaskInfo: Identifiable {
  let raw: JSON
  var id: String { root + "#" + task }
  var task: String { raw.s("id") ?? "?" }
  var title: String { raw.s("title") ?? "" }
  var kind: String { raw.s("kind") ?? "" }
  var repo: String { raw.s("repo") ?? "" }
  var root: String { raw.s("root") ?? "" }
  var status: String { raw.s("status") ?? "" }
  var account: String { raw.s("account") ?? "" }
  var created: Date? { Fmt.date(raw["created"]) }
  var updated: Date? { Fmt.date(raw["updated"]) }
  var cost: String { raw.s("cost") ?? "" }
  /// "$1.23" -> 1.23
  var dollars: Double { cost.hasPrefix("$") ? Double(cost.dropFirst()) ?? 0 : 0 }
  /// "12k tok" -> 12000
  var tokens: Double { cost.hasSuffix("k tok") ? (Double(cost.dropLast(5)) ?? 0) * 1000 : 0 }
}

/// A Claude Code session someone has open (the lead, usually); not a holt worker.
struct ClaudeSession: Identifiable {
  let raw: JSON
  var id: String { machine + "/\(raw.i("pid") ?? 0)" }
  var name: String { raw.s("name") ?? "" }
  var dir: String { raw.s("dir") ?? "" }
  var machine: String { raw.s("machine") ?? "" }
  var busy: Bool { raw.s("status") == "busy" }
  var since: Date? { Fmt.date(raw["since"]) }
}

struct Sample: Codable { let t: Double; let f: Double?; let s: Double? }

enum Fmt {
  static let iso: ISO8601DateFormatter = { let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f }()
  static let isoPlain = ISO8601DateFormatter()
  static func date(_ v: Any?) -> Date? {
    if let n = v as? NSNumber { let x = n.doubleValue; return Date(timeIntervalSince1970: x > 1e11 ? x / 1000 : x) }
    guard let s = v as? String, !s.isEmpty else { return nil }
    return iso.date(from: s) ?? isoPlain.date(from: s)
  }
  static func dur(_ secs: Int) -> String {
    if secs < 60 { return "\(secs)s" }
    if secs < 3600 { return "\(secs / 60)m" }
    if secs < 86400 { return "\(secs / 3600)h \(secs % 3600 / 60)m" }
    return "\(secs / 86400)d \(secs % 86400 / 3600)h"
  }
  static func until(_ d: Date?) -> String? {
    guard let d else { return nil }
    let s = Int(d.timeIntervalSinceNow)
    return s <= 0 ? "reset" : "resets in \(dur(s))"
  }
  static func pct(_ v: Double?) -> String { v.map { "\(Int($0.rounded()))%" } ?? "?" }
  static func gb(_ v: Double) -> String { v >= 100 ? String(format: "%.0f GB", v) : String(format: "%.1f GB", v) }
  static func tokens(_ v: Double) -> String { v >= 1_000_000 ? String(format: "%.1fM tok", v / 1_000_000) : String(format: "%.0fk tok", v / 1000) }
}

func roleLabel(_ r: String) -> String {
  switch r {
  case "lead": return "Lead"
  case "worker": return "Worker"
  case "off": return "Off"
  default: return "Lead + worker"
  }
}

// MARK: - Store

enum Tab: String, CaseIterable, Identifiable {
  case now = "Now", accounts = "Accounts", machines = "Machines", stats = "Stats", settings = "Settings"
  var id: String { rawValue }
  var icon: String {
    switch self {
    case .now: return "bolt"
    case .accounts: return "person.2"
    case .machines: return "desktopcomputer"
    case .stats: return "chart.xyaxis.line"
    case .settings: return "gearshape"
    }
  }
}

struct Toast: Identifiable, Equatable { let id = UUID(); let text: String; let ok: Bool }

@MainActor
final class Store: ObservableObject {
  @Published var accounts: [Account] = []
  @Published var machines: [Machine] = []
  @Published var jobs: [Job] = []
  @Published var attention: [Attention] = []
  @Published var tasks: [TaskInfo] = []
  @Published var sessions: [ClaudeSession] = []
  @Published var config: JSON = [:]
  @Published var summary: JSON = [:]
  @Published var updated: Date?
  @Published var error: String?
  @Published var loading = false
  @Published var tab: Tab = .now
  @Published var busy: Set<String> = []
  @Published var toast: Toast?
  @Published var history: [String: [Sample]] = [:]
  /// Account or machine whose editor is open (also set from the Now tab's "Manage…").
  @Published var focus: String?
  @AppStorage("refreshSeconds") var refreshSeconds: Double = 30
  @AppStorage("notify") var notify = true
  @AppStorage("holtPath") var holtPathSetting = ""

  /// Snapshot mode: expand every row, write nothing.
  var expandAll = false
  private var timer: Timer?
  private var seenAttention: Set<String> = []
  private var firstLoad = true
  private var refreshAgain = false

  init(autoRefresh: Bool = true) {
    loadHistory()
    if autoRefresh {
      refresh()
      schedule()
    }
  }

  /// Synchronous refresh (snapshot mode).
  func refreshNow() {
    guard let holt = holtPath else { error = "holt not found"; return }
    apply(Store.run(holt, ["dash", "--json"]))
  }

  func schedule() {
    timer?.invalidate()
    timer = Timer.scheduledTimer(withTimeInterval: max(10, refreshSeconds), repeats: true) { [weak self] _ in
      Task { @MainActor in self?.refresh() }
    }
  }

  var holtPath: String? {
    var c: [String] = []
    if !holtPathSetting.isEmpty { c.append((holtPathSetting as NSString).expandingTildeInPath) }
    if let p = ProcessInfo.processInfo.environment["HOLT_BIN"] { c.append(p) }
    c.append(Store.home + "/.local/bin/holt")
    if let p = Bundle.main.object(forInfoDictionaryKey: "HoltPath") as? String { c.append(p) }
    c += ["/opt/homebrew/bin/holt", "/usr/local/bin/holt"]
    return c.first { FileManager.default.isExecutableFile(atPath: $0) }
  }

  /// $HOME as holt sees it (the demo world sets it), else the user's home folder.
  nonisolated static var home: String { ProcessInfo.processInfo.environment["HOME"] ?? NSHomeDirectory() }

  nonisolated static var shellPath: String {
    "\(home)/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
  }

  func refresh() {
    if loading { refreshAgain = true; return }
    guard let holt = holtPath else {
      error = "holt not found. Run `holt install` from the holt repo, or set its path in Settings."
      return
    }
    loading = true
    DispatchQueue.global(qos: .utility).async {
      let r = Store.run(holt, ["dash", "--json"])
      DispatchQueue.main.async { self.apply(r) }
    }
  }

  nonisolated static func run(_ exe: String, _ args: [String], cwd: String? = nil) -> (Int32, Data, String) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: exe)
    p.arguments = args
    var env = ProcessInfo.processInfo.environment
    // Keep the caller's PATH (it wins) and add the usual tool folders a GUI app doesn't get.
    env["PATH"] = [env["PATH"], shellPath].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ":")
    env["NO_COLOR"] = "1"
    p.environment = env
    p.currentDirectoryURL = URL(fileURLWithPath: cwd.flatMap { $0.isEmpty ? nil : $0 } ?? home)
    let out = Pipe(), err = Pipe()
    p.standardOutput = out
    p.standardError = err
    p.standardInput = FileHandle.nullDevice
    do { try p.run() } catch { return (-1, Data(), error.localizedDescription) }
    // Read stderr on its own thread so a chatty command can't fill one pipe and stall.
    var errData = Data()
    let g = DispatchGroup()
    g.enter()
    DispatchQueue.global().async { errData = err.fileHandleForReading.readDataToEndOfFile(); g.leave() }
    let data = out.fileHandleForReading.readDataToEndOfFile()
    g.wait()
    p.waitUntilExit()
    return (p.terminationStatus, data, String(data: errData, encoding: .utf8) ?? "")
  }

  private func apply(_ r: (Int32, Data, String)) {
    loading = false
    defer { if refreshAgain { refreshAgain = false; refresh() } }
    guard r.0 == 0, let obj = try? JSONSerialization.jsonObject(with: r.1) as? JSON else {
      error = r.2.isEmpty ? "holt dash failed (exit \(r.0))" : r.2.trimmingCharacters(in: .whitespacesAndNewlines)
      return
    }
    error = nil
    accounts = (obj["accounts"] as? [JSON] ?? []).map(Account.init)
    machines = (obj["machines"] as? [JSON] ?? []).map(Machine.init)
    jobs = (obj["jobs"] as? [JSON] ?? []).map(Job.init)
    attention = (obj["attention"] as? [JSON] ?? []).map(Attention.init)
    tasks = (obj["tasks"] as? [JSON] ?? []).map(TaskInfo.init)
    sessions = (obj["sessions"] as? [JSON] ?? []).map(ClaudeSession.init)
    config = obj["config"] as? JSON ?? [:]
    summary = obj["summary"] as? JSON ?? [:]
    updated = Date()
    record()
    notifyNew()
  }

  private func notifyNew() {
    let now = Set(attention.map { $0.id + ":" + $0.status })
    if !firstLoad && notify {
      for a in attention where !seenAttention.contains(a.id + ":" + a.status) {
        let what: String
        switch a.status {
        case "review": what = "finished, ready for review"
        case "input-required": what = "has a question"
        case "failed": what = "failed"
        case "limited": what = "hit its account limit"
        case "lost": what = "was lost"
        default: what = a.status
        }
        Store.notification(title: "\(a.task) \(what)", body: "\(a.title) · \(a.repo)")
      }
    }
    seenAttention = now
    firstLoad = false
  }

  nonisolated static func notification(title: String, body: String) {
    let esc = { (s: String) in s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") }
    _ = run("/usr/bin/osascript", ["-e", "display notification \"\(esc(body))\" with title \"holt\" subtitle \"\(esc(title))\""])
  }

  // MARK: Usage history (kept by HoltBar, next to holt's own state)

  nonisolated static var historyURL: URL {
    let env = ProcessInfo.processInfo.environment
    let dir = env["HOLT_STATE_DIR"] ?? ((env["XDG_STATE_HOME"] ?? home + "/.local/state") + "/holt")
    return URL(fileURLWithPath: dir + "/holtbar-usage.json")
  }

  private func loadHistory() {
    guard let d = try? Data(contentsOf: Store.historyURL), let h = try? JSONDecoder().decode([String: [Sample]].self, from: d) else { return }
    history = h
  }

  /// One sample per account every 5 minutes at most; 8 days kept.
  private func record() {
    guard !expandAll else { return }
    let now = Date().timeIntervalSince1970
    var h = history, changed = false
    for a in accounts where a.fiveHour != nil || a.sevenDay != nil {
      var arr = h[a.id] ?? []
      if let last = arr.last, now - last.t < 300 { continue }
      arr.append(Sample(t: now, f: a.fiveHour, s: a.sevenDay))
      arr.removeAll { now - $0.t > 8 * 86400 }
      h[a.id] = arr
      changed = true
    }
    guard changed else { return }
    history = h
    if let d = try? JSONEncoder().encode(h) {
      try? FileManager.default.createDirectory(at: Store.historyURL.deletingLastPathComponent(), withIntermediateDirectories: true)
      try? d.write(to: Store.historyURL, options: .atomic)
    }
  }

  // MARK: Menu-bar label numbers

  var running: Int { summary.i("running") ?? jobs.filter { $0.state == "working" }.count }
  var needsYou: Int { summary.i("attention") ?? attention.count }
  /// Tasks on a board that no worker has started yet.
  var queued: [TaskInfo] { tasks.filter { $0.status == "open" } }
  var worstClaude: Double? {
    accounts.filter { $0.vendor == "claude" }.compactMap { $0.fiveHour }.max()
  }
  var anyProblem: Bool {
    error != nil || accounts.contains { $0.level == "signed_out" || $0.level == "limit" } || machines.contains { !$0.reachable }
  }
  func cfg(_ k: String) -> Int? { config.i(k) ?? limitDefaults[k] }
  func root(repo: String, task: String) -> String? { tasks.first { $0.repo == repo && $0.task == task }?.root }

  // MARK: Actions

  /// Run holt commands in order (stopping at the first that fails), show the outcome, refresh.
  func act(_ key: String, _ steps: [[String]], cwd: String? = nil, success: String? = nil, done: ((Bool) -> Void)? = nil) {
    guard let holt = holtPath else { show("holt not found: set its path in Settings", ok: false); return }
    busy.insert(key)
    DispatchQueue.global(qos: .userInitiated).async {
      var ok = true, msg = ""
      for args in steps {
        let r = Store.run(holt, args, cwd: cwd)
        let out = String(data: r.1, encoding: .utf8) ?? ""
        if r.0 != 0 { ok = false; msg = Store.tail(r.2.isEmpty ? out : r.2); break }
        msg = Store.tail(out)
      }
      DispatchQueue.main.async {
        self.busy.remove(key)
        self.show(ok ? (success ?? (msg.isEmpty ? "Done" : msg)) : (msg.isEmpty ? "Failed" : msg), ok: ok)
        done?(ok)
        self.refresh()
      }
    }
  }

  /// Run one holt command and hand back everything it printed (for results and logs).
  func output(_ args: [String], cwd: String?, _ done: @escaping (String) -> Void) {
    guard let holt = holtPath else { done("holt not found"); return }
    DispatchQueue.global(qos: .userInitiated).async {
      let r = Store.run(holt, args, cwd: cwd)
      let text = (String(data: r.1, encoding: .utf8) ?? "") + (r.0 == 0 ? "" : r.2)
      DispatchQueue.main.async { done(text.trimmingCharacters(in: .whitespacesAndNewlines)) }
    }
  }

  func show(_ text: String, ok: Bool) {
    let t = Toast(text: text, ok: ok)
    toast = t
    if ok { DispatchQueue.main.asyncAfter(deadline: .now() + 6) { if self.toast == t { self.toast = nil } } }
  }

  nonisolated static func tail(_ s: String) -> String {
    s.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.suffix(3)
      .map { $0.hasPrefix("holt: ") ? String($0.dropFirst(6)) : $0 }.joined(separator: "\n")
  }

  func copy(_ s: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(s, forType: .string)
  }

  func openTerminal(_ command: String, in dir: String? = nil) {
    let cd = dir.map { "cd \(Store.shq($0)) && " } ?? ""
    let script = "tell application \"Terminal\" to do script \"\(cd)\(command)\"\ntell application \"Terminal\" to activate"
    DispatchQueue.global().async { _ = Store.run("/usr/bin/osascript", ["-e", script.replacingOccurrences(of: "\\", with: "\\\\")]) }
  }

  nonisolated static func shq(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }
}

// MARK: - Small views

struct Bar: View {
  let value: Double?
  var max: Double = 100
  var warn: Double = 50
  var red: Double = 80
  var body: some View {
    GeometryReader { g in
      ZStack(alignment: .leading) {
        Capsule().fill(Color.secondary.opacity(0.18))
        Capsule().fill(color).frame(width: g.size.width * CGFloat(Swift.min(max, Swift.max(0, value ?? 0)) / max))
      }
    }
    .frame(height: 5)
  }
  var color: Color {
    guard let v = value else { return .gray }
    let p = v / max * 100
    return p >= red ? .red : p >= warn ? .orange : .green
  }
}

struct SectionHeader: View {
  let title: String
  var trailing: String? = nil
  var body: some View {
    HStack {
      Text(title.uppercased()).font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
      Spacer()
      if let trailing { Text(trailing).font(.system(size: 10)).foregroundStyle(.secondary) }
    }
    .padding(.top, 6)
  }
}

struct Badge: View {
  let text: String
  let color: Color
  var body: some View {
    Text(text).font(.system(size: 9, weight: .bold)).padding(.horizontal, 5).padding(.vertical, 1)
      .background(color.opacity(0.18)).foregroundStyle(color).clipShape(RoundedRectangle(cornerRadius: 3))
  }
}

struct Card<Content: View>: View {
  @ViewBuilder var content: Content
  var body: some View {
    VStack(alignment: .leading, spacing: 4) { content }
      .padding(7).frame(maxWidth: .infinity, alignment: .leading)
      .background(RoundedRectangle(cornerRadius: 7).fill(Color.secondary.opacity(0.07)))
  }
}

/// A small bordered button that shows a spinner while its action's key is busy.
struct ActButton: View {
  @EnvironmentObject var store: Store
  let title: String
  var icon: String? = nil
  var busyKey: String? = nil
  var prominent = false
  let action: () -> Void
  var isBusy: Bool { busyKey.map { store.busy.contains($0) } ?? false }
  var body: some View {
    Button(action: action) {
      HStack(spacing: 3) {
        if isBusy { ProgressView().controlSize(.mini) } else if let icon { Image(systemName: icon) }
        Text(title)
      }
      .font(.system(size: 11))
    }
    .modifier(Prominence(on: prominent))
    .controlSize(.small)
    .disabled(isBusy)
  }
}

struct Prominence: ViewModifier {
  let on: Bool
  func body(content: Content) -> some View {
    if on { content.buttonStyle(.borderedProminent) } else { content.buttonStyle(.bordered) }
  }
}

/// A button that asks inline before it does something hard to undo (no alerts: they close the menu).
struct ConfirmButton: View {
  @EnvironmentObject var store: Store
  let title: String
  var icon: String? = nil
  let question: String
  var confirm = "Yes"
  var busyKey: String? = nil
  var destructive = false
  let action: () -> Void
  @State private var asking = false
  var body: some View {
    if asking {
      VStack(alignment: .leading, spacing: 4) {
        Text(question).font(.system(size: 11)).fixedSize(horizontal: false, vertical: true)
        HStack {
          Button(confirm) { asking = false; action() }.buttonStyle(.borderedProminent).controlSize(.small)
            .tint(destructive ? .red : .accentColor)
          Button("Cancel") { asking = false }.buttonStyle(.bordered).controlSize(.small)
        }
      }
      .padding(6).background(RoundedRectangle(cornerRadius: 6).fill((destructive ? Color.red : Color.accentColor).opacity(0.08)))
    } else {
      ActButton(title: title, icon: icon, busyKey: busyKey) { asking = true }
    }
  }
}

struct OutputBox: View {
  let text: String
  var body: some View {
    ScrollView {
      Text(text.isEmpty ? "(nothing)" : text).font(.system(size: 10, design: .monospaced)).textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading).padding(6)
    }
    .frame(maxHeight: 180)
    .background(RoundedRectangle(cornerRadius: 6).fill(Color.black.opacity(0.06)))
  }
}

/// A percentage (or count) setting with a stepper.
struct NumberRow: View {
  let label: String
  @Binding var value: Int
  var range: ClosedRange<Int> = 0...100
  var step = 5
  var suffix = "%"
  var help: String? = nil
  var body: some View {
    HStack {
      Text(label).font(.system(size: 11))
      Spacer()
      Text("\(value)\(suffix)").font(.system(size: 11, weight: .medium).monospacedDigit()).frame(minWidth: 34, alignment: .trailing)
      Stepper("", value: $value, in: range, step: step).labelsHidden()
    }
    .help(help ?? "")
  }
}

func statusColor(_ s: String) -> Color {
  switch s {
  case "working": return .blue
  case "review", "completed", "merged": return .green
  case "input-required": return .orange
  case "failed", "lost": return .red
  case "limited": return .purple
  default: return .gray
  }
}

// MARK: - Now tab

struct AttentionRow: View {
  @EnvironmentObject var store: Store
  let a: Attention
  @State private var open = false
  @State private var reply = ""
  @State private var output: String?
  @State private var loadingOutput = false
  var expanded: Bool { open || store.expandAll }
  var key: String { "task:" + a.id }

  var body: some View {
    VStack(alignment: .leading, spacing: 5) {
      VStack(alignment: .leading, spacing: 2) {
        HStack(spacing: 6) {
          Badge(text: a.status == "input-required" ? "QUESTION" : a.status.uppercased(), color: statusColor(a.status))
          Text("\(a.task)  \(a.title)").font(.system(size: 12, weight: .medium)).lineLimit(1)
          Spacer()
          Text(a.repo).font(.system(size: 10)).foregroundStyle(.secondary)
          Image(systemName: expanded ? "chevron.up" : "chevron.down").font(.system(size: 9)).foregroundStyle(.secondary)
        }
        if !a.summary.isEmpty {
          Text(a.summary).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(expanded ? 6 : 2)
        }
      }
      .contentShape(Rectangle())
      .onTapGesture { withAnimation(.easeOut(duration: 0.15)) { open.toggle() } }
      if expanded { actions }
    }
    .padding(6).background(RoundedRectangle(cornerRadius: 6).fill(Color.secondary.opacity(0.07)))
    .help("Click for actions")
    .contextMenu {
      Button("Show result in Terminal") { store.openTerminal("holt result \(a.task)", in: a.root) }
      Button("Follow log in Terminal") { store.openTerminal("holt logs \(a.task)", in: a.root) }
      Button("Copy: holt result \(a.task)") { store.copy("cd \(Store.shq(a.root)) && holt result \(a.task)") }
      Button("Open repo in Finder") { NSWorkspace.shared.open(URL(fileURLWithPath: a.root)) }
    }
  }

  @ViewBuilder var actions: some View {
    let workers = store.accounts.filter(\.takesWork)
    if a.status == "input-required" || a.status == "review" {
      HStack(spacing: 4) {
        TextField(a.status == "review" ? "Ask for changes…" : "Your answer…", text: $reply, axis: .vertical)
          .textFieldStyle(.roundedBorder).font(.system(size: 11)).lineLimit(1...4)
          .onSubmit(send)
        ActButton(title: "Send", icon: "paperplane", busyKey: key + ":send", prominent: a.status == "input-required", action: send)
          .disabled(reply.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      }
    }
    HStack(spacing: 4) {
      if a.status == "review" {
        ConfirmButton(title: "Merge", icon: "arrow.triangle.merge",
          question: "Merge \(a.task) into your current branch in \(a.repo)? Its done-test runs first; then its worktree is removed.",
          confirm: "Merge", busyKey: key + ":merge") {
          store.act(key + ":merge", [["merge", a.task, "--clean"]], cwd: a.root, success: "Merged \(a.task) into \(a.repo)")
        }
      }
      if ["limited", "lost", "failed"].contains(a.status) {
        ActButton(title: "Continue", icon: "play", busyKey: key + ":send") {
          store.act(key + ":send", [["send", a.task, "continue"]], cwd: a.root, success: "\(a.task) is working again")
        }
        Menu {
          ForEach(workers) { w in
            Button("\(w.id) @ \(w.machine) · 5h \(Fmt.pct(w.fiveHour))") {
              store.act(key + ":spawn", [["spawn", a.task, "--as", w.id]], cwd: a.root, success: "\(a.task) started again on \(w.id)")
            }
          }
        } label: { Text("Start again on…").font(.system(size: 11)) }
          .menuStyle(.borderlessButton).fixedSize().controlSize(.small)
      }
      ActButton(title: output == nil ? (a.status == "review" || a.status == "input-required" ? "Result" : "Log") : "Hide", icon: "doc.text") {
        if output != nil { output = nil; return }
        loadingOutput = true
        let args = a.status == "review" || a.status == "input-required" ? ["result", a.task] : ["logs", a.task, "-n", "40"]
        store.output(args, cwd: a.root) { output = $0; loadingOutput = false }
      }
      Spacer()
      ConfirmButton(title: "Discard", icon: "trash",
        question: "Throw away \(a.task)'s work? Its branch and worktree are deleted; the task is marked dropped.",
        confirm: "Discard", busyKey: key + ":discard", destructive: true) {
        store.act(key + ":discard", [["clean", a.task, "--discard", "--yes"]], cwd: a.root, success: "Discarded \(a.task)")
      }
    }
    if loadingOutput { ProgressView().controlSize(.small) }
    if let output { OutputBox(text: output) }
  }

  func send() {
    let msg = reply.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !msg.isEmpty else { return }
    store.act(key + ":send", [["send", a.task, msg]], cwd: a.root, success: "Sent to \(a.task); it's working again") { ok in
      if ok { reply = "" }
    }
  }
}

struct JobRow: View {
  @EnvironmentObject var store: Store
  let j: Job
  var body: some View {
    let root = store.root(repo: j.repo, task: j.task)
    let key = "job:" + j.id
    VStack(alignment: .leading, spacing: 2) {
      HStack(spacing: 6) {
        Circle().fill(statusColor(j.state)).frame(width: 7, height: 7)
        Text("\(j.task)  \(j.title.isEmpty ? j.repo : j.title)").font(.system(size: 12, weight: .medium)).lineLimit(1)
        Spacer()
        if let s = j.started, j.state == "working" { Text(Fmt.dur(Int(-s.timeIntervalSinceNow))).font(.system(size: 10).monospacedDigit()).foregroundStyle(.secondary) }
        if root != nil {
          if j.state == "working" {
            ConfirmButton(title: "Stop", icon: "stop.circle", question: "Stop \(j.task)? Its work so far stays on its branch.", confirm: "Stop", busyKey: key, destructive: true) {
              store.act(key, [["cancel", j.task]], cwd: root, success: "Stopped \(j.task)")
            }
          } else {
            ActButton(title: "Clean", icon: "sparkles", busyKey: key) {
              store.act(key, [["clean", j.task]], cwd: root, success: "Cleaned \(j.task)")
            }
            .help("Remove its worktree. Work that isn't merged is kept unless you discard it.")
          }
        }
      }
      HStack(spacing: 4) {
        Text("\(j.repo) · \(j.account) @ \(j.machine) · \(j.model)")
        if j.commits > 0 { Text("· \(j.commits) commit\(j.commits == 1 ? "" : "s")") }
        if !j.cost.isEmpty { Text("· \(j.cost)") }
        if let idle = j.idle, idle > 120, j.state == "working" { Text("· quiet \(Fmt.dur(idle))").foregroundStyle(.orange) }
      }
      .font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
      if !j.activity.isEmpty || j.state == "working" {
        Text(j.activity.isEmpty ? "starting…" : j.activity).font(.system(size: 10, design: .monospaced)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
      }
    }
    .padding(.vertical, 3)
    .contextMenu {
      Button("Follow log in Terminal") { store.openTerminal("holt logs \(j.task) -f", in: root) }
      Button("Copy: holt logs \(j.task) -f") { store.copy("holt logs \(j.task) -f") }
    }
  }
}

struct SessionRow: View {
  let s: ClaudeSession
  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      HStack(spacing: 6) {
        Circle().fill(Color.indigo).frame(width: 7, height: 7)
        Text(s.name.isEmpty ? s.dir : s.name).font(.system(size: 12, weight: .medium)).lineLimit(1)
        Spacer()
        if let d = s.since { Text(Fmt.dur(max(0, Int(-d.timeIntervalSinceNow)))).font(.system(size: 10).monospacedDigit()).foregroundStyle(.secondary) }
      }
      Text("\(s.dir) · Claude @ \(s.machine) · working").font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
    }
    .padding(.vertical, 3)
    .help("A Claude Code session you have open, not a holt worker")
  }
}

/// A task on a board that no worker has started yet. The lead starts it, so there is nothing to press.
struct QueuedRow: View {
  @EnvironmentObject var store: Store
  let t: TaskInfo
  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      HStack(spacing: 6) {
        Circle().strokeBorder(Color.secondary, lineWidth: 1.5).frame(width: 7, height: 7)
        Text("\(t.task)  \(t.title)").font(.system(size: 12, weight: .medium)).lineLimit(1)
        Spacer()
        if let c = t.created { Text(Fmt.dur(max(0, Int(-c.timeIntervalSinceNow)))).font(.system(size: 10).monospacedDigit()).foregroundStyle(.secondary) }
      }
      Text([t.repo, t.account.isEmpty ? "" : "for \(t.account)", "not started"].filter { !$0.isEmpty }.joined(separator: " · "))
        .font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
    }
    .padding(.vertical, 3)
    .help("On the board, but no worker has started it yet")
    .contextMenu {
      Button("Show the task in Terminal") { store.openTerminal("holt task show \(t.task)", in: t.root) }
      Button("Copy: holt spawn \(t.task)") { store.copy("holt spawn \(t.task)") }
    }
  }
}

struct AccountRow: View {
  @EnvironmentObject var store: Store
  let a: Account
  var showRole = true
  /// Show the email without a click (the account's editor is open).
  var alwaysEmail = false
  @State private var emailOpen = false
  var showEmail: Bool { emailOpen || alwaysEmail || store.expandAll }
  var body: some View {
    VStack(alignment: .leading, spacing: 3) {
      HStack(spacing: 6) {
        Circle().fill(dot).frame(width: 7, height: 7).help(dotHelp)
        Text(a.id).font(.system(size: 12, weight: .medium))
        Text("@ \(a.machine)").font(.system(size: 10)).foregroundStyle(.secondary)
        Button { emailOpen.toggle() } label: {
          Image(systemName: showEmail ? "person.crop.circle.fill" : "person.crop.circle").font(.system(size: 11))
        }
        .buttonStyle(.borderless).disabled(alwaysEmail).help("Which email this account is signed in with")
        if showRole && a.role != "both" { Badge(text: roleLabel(a.role).uppercased(), color: a.role == "off" ? .gray : a.role == "lead" ? .indigo : .teal) }
        if a.isDefault { Image(systemName: "star.fill").font(.system(size: 9)).foregroundStyle(.yellow).help("Default worker") }
        if a.running > 0 { Badge(text: "▶ \(a.running)", color: .blue) }
        if a.level == "limit" { Badge(text: "AT LIMIT", color: .red) }
        if a.signedIn == false { Badge(text: "SIGNED OUT", color: .red) }
        Spacer()
        if let plan = a.plan { Text(plan).font(.system(size: 10)).foregroundStyle(.secondary) }
      }
      if showEmail { emailLine }
      if a.signedIn == false {
        Text("Sign in to see its usage").font(.system(size: 10)).foregroundStyle(.secondary)
      } else if a.fiveHour != nil || a.sevenDay != nil {
        HStack(spacing: 8) {
          meter("5h", a.fiveHour, a.fiveReset)
          meter("7d", a.sevenDay, a.sevenReset)
        }
      } else {
        Text(a.source ?? "no usage yet").font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
      }
    }
    .padding(.vertical, 2)
    .help([a.email, a.source.map { "usage: \($0)" }, a.usageAge.map { "read \(Fmt.dur($0)) ago" }].compactMap { $0 }.joined(separator: "\n"))
    .contextMenu {
      Button("Manage \(a.id)…") { store.focus = a.id; store.tab = .accounts }
      Button("Refresh usage") { store.act("acct:" + a.id + ":usage", [["usage", a.id, "--refresh"]], success: "Usage of \(a.id) refreshed") }
      Button("Sign in again (Terminal)") { store.openTerminal("holt account login \(a.id)") }
    }
  }

  var emailLine: some View {
    HStack(spacing: 5) {
      if let e = a.email {
        Text(e).font(.system(size: 11)).textSelection(.enabled).lineLimit(1).truncationMode(.middle)
      } else if let e = a.lastEmail {
        Text("last signed in as \(e)").font(.system(size: 11)).foregroundStyle(.secondary).textSelection(.enabled).lineLimit(1).truncationMode(.middle)
      } else {
        Text(a.signedIn == false ? "signed out" : "email not known").font(.system(size: 11)).foregroundStyle(.secondary)
      }
      if let e = a.email ?? a.lastEmail {
        Button { store.copy(e) } label: { Image(systemName: "doc.on.doc").font(.system(size: 9)) }
          .buttonStyle(.borderless).help("Copy the email")
      }
      Spacer()
      Button(a.signedIn == false ? "Sign in…" : "Change…") { store.openTerminal("holt account login \(a.id)") }
        .buttonStyle(.borderless).font(.system(size: 10))
        .help("Sign \(a.id) in, with this or another email. Opens the vendor's sign-in from Terminal.")
    }
  }

  func meter(_ label: String, _ v: Double?, _ reset: Date?) -> some View {
    VStack(alignment: .leading, spacing: 1) {
      HStack {
        Text("\(label) \(Fmt.pct(v))").font(.system(size: 10, weight: .medium).monospacedDigit())
        Spacer()
        if let r = Fmt.until(reset) { Text(r).font(.system(size: 9)).foregroundStyle(.secondary) }
      }
      Bar(value: v, warn: Double(store.cfg("warn_amber") ?? 50), red: Double(store.cfg("warn_red") ?? 80))
    }
  }

  var dot: Color {
    switch a.level {
    case "signed_out", "limit": return .red
    case "red": return .red
    case "amber": return .orange
    case "ok": return .green
    default: return .gray
    }
  }
  var dotHelp: String { a.signedIn == false ? "not signed in" : a.level }
}

struct MachineRow: View {
  @EnvironmentObject var store: Store
  let m: Machine
  var body: some View {
    HStack(spacing: 6) {
      Circle().fill(m.reachable ? Color.green : Color.red).frame(width: 7, height: 7)
      Text(m.id).font(.system(size: 12, weight: .medium))
      if m.reachable {
        Text("\(m.running)/\(m.slots) slots").font(.system(size: 10).monospacedDigit())
        Text(String(format: "%.1f/%.0f GB free", m.memFreeGB, m.memTotalGB)).font(.system(size: 10).monospacedDigit()).foregroundStyle(.secondary)
        Text("load \(m.load)").font(.system(size: 10).monospacedDigit()).foregroundStyle(.secondary)
        Spacer()
        if m.onBattery {
          Label(m.power.replacingOccurrences(of: "Battery Power", with: "battery"), systemImage: "battery.50")
            .font(.system(size: 10)).foregroundStyle(.orange)
        } else if !m.power.isEmpty {
          Image(systemName: "powerplug").font(.system(size: 10)).foregroundStyle(.secondary).help(m.power)
        }
      } else {
        Text("unreachable · \(m.host)").font(.system(size: 10)).foregroundStyle(.red)
        Spacer()
      }
    }
    .padding(.vertical, 2)
    .help("\(m.isLocal ? "this Mac" : "ssh \(m.host)") · roles: \(m.roles.joined(separator: ", "))")
    .contextMenu {
      Button("Manage \(m.id)…") { store.focus = "machine:" + m.id; store.tab = .machines }
      if !m.isLocal { Button("SSH in Terminal") { store.openTerminal("ssh \(m.host)") } }
    }
  }
}

struct NowTab: View {
  @EnvironmentObject var store: Store
  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      SectionHeader(title: "Needs you", trailing: store.attention.isEmpty ? "nothing" : "\(store.attention.count)")
      ForEach(store.attention) { AttentionRow(a: $0) }

      let running = store.jobs.filter { $0.state == "working" }
      SectionHeader(title: "Running", trailing: running.isEmpty ? "nothing" : "\(running.count)")
      ForEach(running) { JobRow(j: $0) }

      if !store.sessions.isEmpty {
        let busy = store.sessions.filter(\.busy)
        SectionHeader(title: "Claude sessions", trailing: "\(busy.count) working · \(store.sessions.count - busy.count) idle")
        ForEach(busy) { SessionRow(s: $0) }
      }

      if !store.queued.isEmpty {
        SectionHeader(title: "Queued", trailing: "\(store.queued.count)")
        ForEach(store.queued) { QueuedRow(t: $0) }
      }

      SectionHeader(title: "Accounts", trailing: "\(store.accounts.count)")
      ForEach(store.accounts) { AccountRow(a: $0) }

      SectionHeader(title: "Machines", trailing: "\(store.machines.filter(\.reachable).count)/\(store.machines.count) up")
      ForEach(store.machines) { MachineRow(m: $0) }

      let shown = Set(store.attention.map { "\($0.repo)#\($0.task)" })
      let idle = store.jobs.filter { $0.state != "working" && !shown.contains("\($0.repo)#\($0.task)") }
      if !idle.isEmpty {
        SectionHeader(title: "Finished, not cleaned", trailing: "\(idle.count)")
        ForEach(idle) { JobRow(j: $0) }
      }
    }
  }
}

// MARK: - Accounts tab

struct AccountsTab: View {
  @EnvironmentObject var store: Store
  @State private var adding = false
  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack {
        SectionHeader(title: "Accounts", trailing: nil)
        Spacer()
        ActButton(title: adding ? "Close" : "Add account", icon: adding ? "xmark" : "plus") { adding.toggle() }.padding(.top, 6)
      }
      if adding || (store.expandAll && store.accounts.isEmpty) { AddAccountForm { adding = false } }
      Text("Lead: the account your orchestrator runs on (Claude Code, Codex, any agent); holt gives it no worker tasks. Worker: takes tasks only. Off: no new work.")
        .font(.system(size: 10)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      ForEach(store.accounts) { AccountCard(a: $0) }
    }
  }
}

struct AccountCard: View {
  @EnvironmentObject var store: Store
  let a: Account
  var open: Bool { store.focus == a.id || store.expandAll }
  var body: some View {
    Card {
      HStack(alignment: .top) {
        AccountRow(a: a, alwaysEmail: open)
        Button { store.focus = open ? nil : a.id } label: {
          Image(systemName: open ? "chevron.up" : "slider.horizontal.3").font(.system(size: 11))
        }
        .buttonStyle(.borderless).help(open ? "Close" : "Role, limits and actions")
      }
      if open { AccountEditor(a: a).id(a.raw.description) }
    }
  }
}

struct AccountEditor: View {
  @EnvironmentObject var store: Store
  let a: Account
  @State private var own: [String: Bool] = [:]
  @State private var value: [String: Int] = [:]
  @State private var loaded = false
  var key: String { "acct:" + a.id }

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      Divider()
      HStack {
        Text("Role").font(.system(size: 11)).fixedSize()
        Picker("", selection: Binding(get: { a.role }, set: { r in
          store.act(key + ":role", [["account", "set", a.id, "role", r]], success: "\(a.id): \(roleLabel(r))")
        })) {
          Text("Lead + worker").tag("both"); Text("Worker").tag("worker"); Text("Lead").tag("lead"); Text("Off").tag("off")
        }
        .pickerStyle(.segmented).labelsHidden().controlSize(.small)
      }
      Toggle("Default worker for new tasks", isOn: Binding(get: { a.isDefault }, set: { on in
        store.act(key + ":default", [on ? ["account", "default", a.id] : ["config", "unset", "default_worker"]],
                  success: on ? "\(a.id) is the default worker" : "No default worker")
      }))
      .font(.system(size: 11)).disabled(!a.takesWork && !a.isDefault)

      Text("LIMITS FOR THIS ACCOUNT").font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary).padding(.top, 2)
      limitRow("Pause new work at 5h", "pause_5h")
      limitRow("Pause new work at 7d", "pause_7d")
      if a.vendor == "claude" {
        limitRow("Drop to Sonnet at 5h", "downgrade_5h")
        limitRow("No Fable at 7d", "no_fable_7d")
      }
      limitRow("Workers at once", "max_workers", range: 1...10, step: 1, suffix: "")
      if dirty {
        HStack {
          Spacer()
          Button("Revert") { load() }.buttonStyle(.bordered).controlSize(.small)
          ActButton(title: "Save limits", icon: "checkmark", busyKey: key + ":limits", prominent: true, action: save)
        }
      }

      Divider()
      HStack(spacing: 4) {
        ActButton(title: "Refresh usage", icon: "arrow.clockwise", busyKey: key + ":usage") {
          store.act(key + ":usage", [["usage", a.id, "--refresh"]], success: "Usage of \(a.id) refreshed")
        }
        ActButton(title: a.signedIn == false ? "Sign in…" : "Sign in again…", icon: "person.badge.key", prominent: a.signedIn == false) {
          store.openTerminal("holt account login \(a.id)")
        }
        .help("Opens the vendor's browser sign-in. It runs in Terminal because the vendor's CLI asks for it there.")
        Spacer()
        ConfirmButton(title: "Remove", icon: "trash", question: "Remove \(a.id) from holt? Its profile folder and sign-in stay on \(a.machine).",
                      confirm: "Remove", busyKey: key + ":rm", destructive: true) {
          store.act(key + ":rm", [["account", "rm", a.id]], success: "Removed \(a.id)")
        }
      }
    }
    .onAppear { if !loaded { load() } }
  }

  func global(_ k: String) -> Int? {
    if k == "max_workers" { return store.config.i("max_workers") }
    return store.cfg(k)
  }

  @ViewBuilder func limitRow(_ label: String, _ k: String, range: ClosedRange<Int> = 0...100, step: Int = 5, suffix: String = "%") -> some View {
    let isOwn = own[k] ?? false
    HStack {
      Toggle(isOn: Binding(get: { isOwn }, set: { own[k] = $0 })) { Text(label).font(.system(size: 11)) }
        .toggleStyle(.checkbox)
      Spacer()
      if isOwn {
        Text("\(value[k] ?? 0)\(suffix)").font(.system(size: 11, weight: .medium).monospacedDigit())
        Stepper("", value: Binding(get: { value[k] ?? 0 }, set: { value[k] = $0 }), in: range, step: step).labelsHidden()
      } else {
        Text(global(k).map { "global \($0)\(suffix)" } ?? "no cap").font(.system(size: 10)).foregroundStyle(.secondary)
      }
    }
    .help("Ticked: this account has its own value. Unticked: it follows the global setting (Settings tab).")
  }

  func load() {
    for k in limitKeys {
      own[k] = a.overrides.contains(k)
      value[k] = a.limit(k) ?? global(k) ?? (k == "max_workers" ? 2 : 90)
    }
    loaded = true
  }

  var dirty: Bool {
    limitKeys.contains { k in
      let was = a.overrides.contains(k)
      let now = own[k] ?? false
      return was != now || (now && value[k] != a.limit(k))
    }
  }

  func save() {
    var steps: [[String]] = []
    for k in limitKeys {
      let was = a.overrides.contains(k), now = own[k] ?? false
      if now, !was || value[k] != a.limit(k) { steps.append(["account", "set", a.id, k, String(value[k] ?? 0)]) }
      if was, !now { steps.append(["account", "unset", a.id, k]) }
    }
    store.act(key + ":limits", steps, success: "Limits of \(a.id) saved")
  }
}

struct AddAccountForm: View {
  @EnvironmentObject var store: Store
  var close: () -> Void
  @State private var vendor = "claude"
  @State private var name = ""
  @State private var machine = "local"
  @State private var role = "worker"
  @State private var added: String?

  var account: String { "\(vendor):\(name.trimmingCharacters(in: .whitespaces).lowercased())" }
  var valid: Bool {
    let n = name.trimmingCharacters(in: .whitespaces).lowercased()
    return !n.isEmpty && n.allSatisfy { $0.isLowercase || $0.isNumber || $0 == "-" || $0 == "_" } && !store.accounts.contains { $0.id == account }
  }

  var body: some View {
    Card {
      if let added {
        Label("\(added) added", systemImage: "checkmark.circle.fill").font(.system(size: 12, weight: .medium)).foregroundStyle(.green)
        Text("Now sign it in. That opens the vendor's browser login, so make sure the browser is signed in to the account you want for \(added). This one step runs in Terminal, where the vendor's CLI asks for it.")
          .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        HStack {
          ActButton(title: "Sign in \(added)…", icon: "person.badge.key", prominent: true) { store.openTerminal("holt account login \(added)") }
          Button("Done") { close() }.buttonStyle(.bordered).controlSize(.small)
        }
      } else {
        Text("NEW ACCOUNT").font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary)
        Picker("Vendor", selection: $vendor) { Text("Claude").tag("claude"); Text("Codex").tag("codex"); Text("Antigravity").tag("agy") }
          .pickerStyle(.segmented).controlSize(.small)
          .onChange(of: vendor) { v in if v == "agy" { name = "main" } }
        HStack {
          Text("Name").font(.system(size: 11)).frame(width: 60, alignment: .leading)
          Text("\(vendor):").font(.system(size: 11, design: .monospaced)).foregroundStyle(.secondary)
          TextField(vendor == "agy" ? "main" : "b", text: $name).textFieldStyle(.roundedBorder).font(.system(size: 11))
        }
        HStack {
          Text("Machine").font(.system(size: 11)).frame(width: 60, alignment: .leading)
          Picker("", selection: $machine) { ForEach(store.machines) { Text($0.id).tag($0.id) } }.labelsHidden().controlSize(.small)
        }
        HStack {
          Text("Role").font(.system(size: 11)).frame(width: 60, alignment: .leading)
          Picker("", selection: $role) { Text("Worker").tag("worker"); Text("Lead + worker").tag("both"); Text("Lead").tag("lead") }
            .pickerStyle(.segmented).labelsHidden().controlSize(.small)
        }
        Text(hint).font(.system(size: 10)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        HStack {
          Spacer()
          Button("Cancel") { close() }.buttonStyle(.bordered).controlSize(.small)
          ActButton(title: "Add", icon: "plus", busyKey: "add-account", prominent: true) {
            let acct = account
            var steps = [["account", "add", acct, "--on", machine, "--no-login"]]
            if role != "both" { steps.append(["account", "set", acct, "role", role]) }
            store.act("add-account", steps, success: "Added \(acct)") { ok in if ok { added = acct } }
          }
          .disabled(!valid)
        }
      }
    }
  }

  var hint: String {
    switch vendor {
    case "claude": return machine == "local" ? "Makes ~/.claude-\(name.isEmpty ? "NAME" : name) sharing your settings, skills and plugins, with its own sign-in." : "The profile lives on \(machine); sign it in there next."
    case "codex": return "Uses ~/.codex-\(name.isEmpty ? "NAME" : name) (codex:main is ~/.codex)."
    default: return "Antigravity has one Google login per machine: one agy account per machine."
    }
  }
}

// MARK: - Machines tab

struct MachinesTab: View {
  @EnvironmentObject var store: Store
  @State private var adding = false
  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack {
        SectionHeader(title: "Machines", trailing: nil)
        Spacer()
        ActButton(title: adding ? "Close" : "Add machine", icon: adding ? "xmark" : "plus") { adding.toggle() }.padding(.top, 6)
      }
      if adding { AddMachineForm { adding = false } }
      ForEach(store.machines) { MachineCard(m: $0) }
    }
  }
}

struct MachineCard: View {
  @EnvironmentObject var store: Store
  let m: Machine
  @State private var slots = 2
  @State private var roles = ""
  @State private var loaded = false
  var open: Bool { store.focus == "machine:" + m.id || store.expandAll }
  var key: String { "machine:" + m.id }

  var body: some View {
    Card {
      HStack(alignment: .top) {
        MachineRow(m: m)
        Button { store.focus = open ? nil : key } label: {
          Image(systemName: open ? "chevron.up" : "slider.horizontal.3").font(.system(size: 11))
        }
        .buttonStyle(.borderless)
      }
      if m.reachable {
        meter("RAM", used: m.memTotalGB - m.memFreeGB, total: m.memTotalGB)
        if let free = m.diskFreeGB, let total = m.diskTotalGB, total > 0 { meter("Disk", used: total - free, total: total) }
      }
      if open { editor }
    }
    .onAppear { if !loaded { slots = max(1, m.slots); roles = m.roles.joined(separator: ","); loaded = true } }
  }

  func meter(_ label: String, used: Double, total: Double) -> some View {
    HStack(spacing: 6) {
      Text(label).font(.system(size: 10)).foregroundStyle(.secondary).frame(width: 30, alignment: .leading)
      Bar(value: used, max: max(total, 0.001), warn: 75, red: 90)
      Text("\(Fmt.gb(total - used)) free of \(Fmt.gb(total))").font(.system(size: 10).monospacedDigit()).foregroundStyle(.secondary)
        .frame(width: 140, alignment: .trailing)
    }
  }

  @ViewBuilder var editor: some View {
    Divider()
    Text([m.isLocal ? "this Mac" : "ssh \(m.host)", m.os, m.cpus > 0 ? "\(m.cpus) CPUs" : "", m.tmux.isEmpty ? "" : "tmux \(m.tmux)"]
      .filter { !$0.isEmpty }.joined(separator: " · ")).font(.system(size: 10)).foregroundStyle(.secondary)
    if !m.versions.isEmpty { Text(m.versions).font(.system(size: 10, design: .monospaced)).foregroundStyle(.secondary).lineLimit(1) }
    NumberRow(label: "Worker slots", value: $slots, range: 1...16, step: 1, suffix: "", help: "How many workers may run here at once")
    HStack {
      Text("Roles").font(.system(size: 11))
      TextField("worker,heavy,browser", text: $roles).textFieldStyle(.roundedBorder).font(.system(size: 11))
    }
    if slots != m.slots || roles != m.roles.joined(separator: ",") {
      HStack {
        Spacer()
        Button("Revert") { slots = m.slots; roles = m.roles.joined(separator: ",") }.buttonStyle(.bordered).controlSize(.small)
        ActButton(title: "Save", icon: "checkmark", busyKey: key + ":set", prominent: true) {
          var steps: [[String]] = []
          if slots != m.slots { steps.append(["machine", "set", m.id, "slots", String(slots)]) }
          let r = roles.replacingOccurrences(of: " ", with: "")
          if r != m.roles.joined(separator: ","), !r.isEmpty { steps.append(["machine", "set", m.id, "roles", r]) }
          store.act(key + ":set", steps, success: "\(m.id) saved")
        }
      }
    }
    HStack(spacing: 4) {
      if !m.isLocal {
        ActButton(title: m.reachable ? "Update holt there" : "Install holt there", icon: "square.and.arrow.down", busyKey: key + ":install") {
          store.act(key + ":install", [["machine", "install", m.id]], success: "holt installed on \(m.id)")
        }
        ActButton(title: "SSH…", icon: "terminal") { store.openTerminal("ssh \(m.host)") }
      }
      Spacer()
      if !m.isLocal {
        ConfirmButton(title: "Remove", icon: "trash", question: "Remove \(m.id) from holt? Nothing on \(m.id) is deleted.",
                      confirm: "Remove", busyKey: key + ":rm", destructive: true) {
          store.act(key + ":rm", [["machine", "rm", m.id]], success: "Removed \(m.id)")
        }
      }
    }
  }
}

struct AddMachineForm: View {
  @EnvironmentObject var store: Store
  var close: () -> Void
  @State private var name = ""
  @State private var host = ""
  @State private var slots = 2
  @State private var roles = "worker"
  @State private var tmux = ""

  var valid: Bool {
    let n = name.trimmingCharacters(in: .whitespaces)
    return !n.isEmpty && !host.trimmingCharacters(in: .whitespaces).isEmpty && !n.contains(" ") && !store.machines.contains { $0.id == n }
  }

  var body: some View {
    Card {
      Text("NEW MACHINE").font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary)
      field("Name", "air", $name)
      field("SSH host", "my-air.local or me@server", $host)
      NumberRow(label: "Worker slots", value: $slots, range: 1...16, step: 1, suffix: "")
      field("Roles", "worker,browser,heavy", $roles)
      field("tmux", "optional: GUI tmux session (Macs running agy)", $tmux)
      Text("This Mac must reach it over SSH without a password prompt. holt copies itself there after adding it.")
        .font(.system(size: 10)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      HStack {
        Spacer()
        Button("Cancel") { close() }.buttonStyle(.bordered).controlSize(.small)
        ActButton(title: "Add and install", icon: "plus", busyKey: "add-machine", prominent: true) {
          let n = name.trimmingCharacters(in: .whitespaces)
          var add = ["machine", "add", n, host.trimmingCharacters(in: .whitespaces), "--slots", String(slots),
                     "--roles", roles.replacingOccurrences(of: " ", with: "").isEmpty ? "worker" : roles.replacingOccurrences(of: " ", with: "")]
          if !tmux.trimmingCharacters(in: .whitespaces).isEmpty { add += ["--tmux", tmux.trimmingCharacters(in: .whitespaces)] }
          store.act("add-machine", [add, ["machine", "install", n]], success: "Added \(n) and installed holt there") { ok in if ok { close() } }
        }
        .disabled(!valid)
      }
    }
  }

  func field(_ label: String, _ prompt: String, _ text: Binding<String>) -> some View {
    HStack {
      Text(label).font(.system(size: 11)).frame(width: 60, alignment: .leading)
      TextField(prompt, text: text).textFieldStyle(.roundedBorder).font(.system(size: 11))
    }
  }
}

// MARK: - Stats tab

struct StatsTab: View {
  @EnvironmentObject var store: Store
  @State private var days = 1

  var cutoff: Date { Date().addingTimeInterval(-Double(days) * 86400) }
  var recent: [TaskInfo] { store.tasks.filter { ($0.updated ?? $0.created ?? .distantPast) >= cutoff } }

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack {
        SectionHeader(title: "Stats", trailing: nil)
        Spacer()
        Picker("", selection: $days) { Text("24 hours").tag(1); Text("7 days").tag(7) }
          .pickerStyle(.segmented).labelsHidden().frame(width: 150).controlSize(.small).padding(.top, 6)
      }
      tiles
      spend
      SectionHeader(title: "Usage over time", trailing: "5h solid · 7d dashed · pause line red")
      if store.accounts.allSatisfy({ (store.history[$0.id] ?? []).count < 2 }) {
        Text("HoltBar records each account's usage as it refreshes; the lines fill in over the next hours.")
          .font(.system(size: 10)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      }
      ForEach(store.accounts) { a in UsageSpark(a: a, samples: (store.history[a.id] ?? []).filter { $0.t >= cutoff.timeIntervalSince1970 }, from: cutoff) }
      byAccount
    }
  }

  var tiles: some View {
    let merged = recent.filter { $0.status == "merged" }.count
    let failed = recent.filter { ["failed", "lost", "limited", "dropped", "canceled"].contains($0.status) }.count
    return HStack(spacing: 6) {
      tile("\(store.running)", "running now", .blue)
      tile("\(store.needsYou)", "need you", .orange)
      tile("\(merged)", "merged", .green)
      tile("\(failed)", "failed or dropped", .secondary)
    }
  }

  func tile(_ n: String, _ label: String, _ color: Color) -> some View {
    VStack(alignment: .leading, spacing: 1) {
      Text(n).font(.system(size: 18, weight: .semibold).monospacedDigit())
      HStack(spacing: 3) {
        Circle().fill(color).frame(width: 5, height: 5)
        Text(label).font(.system(size: 9)).foregroundStyle(.secondary).lineLimit(1)
      }
    }
    .padding(6).frame(maxWidth: .infinity, alignment: .leading)
    .background(RoundedRectangle(cornerRadius: 6).fill(Color.secondary.opacity(0.07)))
  }

  var spend: some View {
    let usd = recent.map(\.dollars).reduce(0, +), tok = recent.map(\.tokens).reduce(0, +)
    return HStack {
      Text("Worker spend").font(.system(size: 11))
      Spacer()
      Text(String(format: "$%.2f", usd)).font(.system(size: 11, weight: .medium).monospacedDigit())
      if tok > 0 { Text("· \(Fmt.tokens(tok))").font(.system(size: 11).monospacedDigit()).foregroundStyle(.secondary) }
    }
    .help("Claude workers report dollars at API prices (your plan covers them); Codex reports tokens. Tasks touched in this period.")
  }

  var byAccount: some View {
    VStack(alignment: .leading, spacing: 3) {
      SectionHeader(title: "By account", trailing: days == 1 ? "last 24 hours" : "last 7 days")
      Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 3) {
        GridRow {
          Text("Account"); Text("Tasks"); Text("Merged"); Text("Running"); Text("Spend")
        }
        .font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary)
        ForEach(store.accounts) { a in
          let mine = recent.filter { $0.account == a.id }
          let usd = mine.map(\.dollars).reduce(0, +), tok = mine.map(\.tokens).reduce(0, +)
          GridRow {
            Text(a.id).font(.system(size: 11))
            Text("\(mine.count)").monospacedDigit()
            Text("\(mine.filter { $0.status == "merged" }.count)").monospacedDigit()
            Text("\(a.running)").monospacedDigit()
            Text(tok > 0 && usd == 0 ? Fmt.tokens(tok) : String(format: "$%.2f", usd)).monospacedDigit()
          }
          .font(.system(size: 11))
        }
      }
    }
  }
}

struct UsageSpark: View {
  @EnvironmentObject var store: Store
  let a: Account
  let samples: [Sample]
  let from: Date

  var body: some View {
    HStack(spacing: 8) {
      VStack(alignment: .leading, spacing: 1) {
        Text(a.id).font(.system(size: 11, weight: .medium)).lineLimit(1)
        HStack(spacing: 6) {
          legend("5h", Fmt.pct(a.fiveHour), dashed: false)
          legend("7d", Fmt.pct(a.sevenDay), dashed: true)
        }
      }
      .frame(width: 108, alignment: .leading)
      Chart {
        ForEach(Array(samples.enumerated()), id: \.offset) { _, s in
          if let f = s.f {
            LineMark(x: .value("time", Date(timeIntervalSince1970: s.t)), y: .value("usage", f), series: .value("window", "5h"))
              .foregroundStyle(Color.blue).lineStyle(StrokeStyle(lineWidth: 2))
          }
        }
        ForEach(Array(samples.enumerated()), id: \.offset) { _, s in
          if let v = s.s {
            LineMark(x: .value("time", Date(timeIntervalSince1970: s.t)), y: .value("usage", v), series: .value("window", "7d"))
              .foregroundStyle(Color.purple).lineStyle(StrokeStyle(lineWidth: 1.5, dash: [3, 2]))
          }
        }
        RuleMark(y: .value("pause", a.limit("pause_5h") ?? store.cfg("pause_5h") ?? 90))
          .foregroundStyle(Color.red.opacity(0.75)).lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 2]))
      }
      .chartYScale(domain: 0...100)
      .chartXScale(domain: from...Date())
      .chartXAxis(.hidden)
      .chartYAxis { AxisMarks(values: [0, 50, 100]) { _ in AxisGridLine().foregroundStyle(Color.secondary.opacity(0.15)) } }
      .chartLegend(.hidden)
      .frame(height: 34)
      .overlay { if samples.count < 2 { Text("no history yet").font(.system(size: 9)).foregroundStyle(.secondary) } }
    }
    .padding(.vertical, 1)
  }

  func legend(_ w: String, _ v: String, dashed: Bool) -> some View {
    HStack(spacing: 3) {
      Path { p in p.move(to: CGPoint(x: 0, y: 3)); p.addLine(to: CGPoint(x: 10, y: 3)) }
        .stroke(dashed ? Color.purple : Color.blue, style: StrokeStyle(lineWidth: 2, dash: dashed ? [3, 2] : []))
        .frame(width: 10, height: 6)
      Text("\(w) \(v)").font(.system(size: 10).monospacedDigit()).foregroundStyle(.secondary)
    }
  }
}

// MARK: - Settings tab

struct SettingsTab: View {
  @EnvironmentObject var store: Store
  @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
  @State private var loginError: String?
  @State private var limits: [String: Int] = [:]
  @State private var maxWorkers = 0
  @State private var loaded = false
  let globalKeys = ["warn_amber", "warn_red", "downgrade_5h", "no_fable_7d", "pause_5h", "pause_7d"]

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      SectionHeader(title: "Workers")
      Card {
        HStack {
          Text("Default worker").font(.system(size: 11))
          Spacer()
          Picker("", selection: Binding(get: { store.config.s("default_worker") ?? "" }, set: { v in
            store.act("cfg:default", [v.isEmpty ? ["config", "unset", "default_worker"] : ["account", "default", v]],
                      success: v.isEmpty ? "No default worker" : "Default worker: \(v)")
          })) {
            Text("none (ask each time)").tag("")
            ForEach(store.accounts.filter(\.takesWork)) { Text($0.id).tag($0.id) }
          }
          .labelsHidden().frame(width: 170).controlSize(.small)
        }
        HStack {
          Text("Claude worker permissions").font(.system(size: 11))
          Spacer()
          Picker("", selection: Binding(get: { store.config.s("claude_permission_mode") ?? "auto" }, set: { v in
            store.act("cfg:perm", [["config", "set", "claude_permission_mode", v]], success: "Claude workers: \(v)")
          })) {
            Text("auto (classifier)").tag("auto"); Text("accept edits").tag("acceptEdits"); Text("don't ask").tag("dontAsk")
            if store.config.s("claude_permission_mode") == "bypassPermissions" { Text("bypass (set in config)").tag("bypassPermissions") }
          }
          .labelsHidden().frame(width: 170).controlSize(.small)
        }
        .help("How headless Claude workers get permission. git push and branch switches stay blocked either way.")
      }

      SectionHeader(title: "Limits, every account", trailing: "per-account limits: Accounts tab")
      Card {
        NumberRow(label: "Amber at", value: binding("warn_amber"), help: "usage colour")
        NumberRow(label: "Red at", value: binding("warn_red"), help: "usage colour")
        NumberRow(label: "Claude drops to Sonnet at 5h", value: binding("downgrade_5h"), help: "new Claude workers on Opus or Fable use Sonnet at medium effort")
        NumberRow(label: "No Fable at 7d", value: binding("no_fable_7d"))
        NumberRow(label: "Pause new work at 5h", value: binding("pause_5h"), help: "holt spawn refuses new work on the account (--force overrides)")
        NumberRow(label: "Pause new work at 7d", value: binding("pause_7d"))
        HStack {
          Text("Workers at once per account").font(.system(size: 11))
          Spacer()
          Text(maxWorkers == 0 ? "no cap" : "\(maxWorkers)").font(.system(size: 11, weight: .medium).monospacedDigit())
          Stepper("", value: $maxWorkers, in: 0...10).labelsHidden()
        }
        if dirty {
          HStack {
            Spacer()
            Button("Revert") { load() }.buttonStyle(.bordered).controlSize(.small)
            ActButton(title: "Save limits", icon: "checkmark", busyKey: "cfg:limits", prominent: true, action: save)
          }
        }
        Text("holt never moves work to another account on its own: at a limit it refuses, and you choose.")
          .font(.system(size: 10)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      }

      SectionHeader(title: "HoltBar")
      Card {
        HStack {
          Text("Refresh every").font(.system(size: 11))
          Spacer()
          Picker("", selection: Binding(get: { store.refreshSeconds }, set: { store.refreshSeconds = $0; store.schedule() })) {
            Text("15 s").tag(15.0); Text("30 s").tag(30.0); Text("1 min").tag(60.0); Text("5 min").tag(300.0)
          }
          .labelsHidden().frame(width: 90).controlSize(.small)
        }
        Toggle("Notify when a worker finishes, asks, fails or hits a limit", isOn: $store.notify).font(.system(size: 11))
        Toggle("Open at login", isOn: Binding(get: { launchAtLogin }, set: { on in
          do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            launchAtLogin = on; loginError = nil
          } catch { loginError = error.localizedDescription }
        })).font(.system(size: 11))
        if let loginError { Text(loginError).font(.system(size: 10)).foregroundStyle(.red) }
        HStack {
          Text("holt path").font(.system(size: 11))
          TextField(store.holtPath ?? "~/.local/bin/holt", text: $store.holtPathSetting).font(.system(size: 11)).textFieldStyle(.roundedBorder)
        }
        HStack(spacing: 4) {
          ActButton(title: "Open config file", icon: "doc") {
            store.output(["config", "path"], cwd: nil) { p in if !p.isEmpty { NSWorkspace.shared.open(URL(fileURLWithPath: p)) } }
          }
          ActButton(title: "holt doctor…", icon: "stethoscope") { store.openTerminal("holt doctor") }
        }
      }
    }
    .onAppear { if !loaded { load() } }
    .onChange(of: store.updated) { _ in if !loaded || !dirty { load() } }
  }

  func binding(_ k: String) -> Binding<Int> { Binding(get: { limits[k] ?? store.cfg(k) ?? 0 }, set: { limits[k] = $0 }) }

  func load() {
    for k in globalKeys { limits[k] = store.cfg(k) }
    maxWorkers = store.config.i("max_workers") ?? 0
    loaded = true
  }

  var dirty: Bool {
    globalKeys.contains { limits[$0] != store.cfg($0) } || maxWorkers != (store.config.i("max_workers") ?? 0)
  }

  func save() {
    var steps: [[String]] = []
    for k in globalKeys where limits[k] != store.cfg(k) { steps.append(["config", "set", k, String(limits[k] ?? 0)]) }
    if maxWorkers != (store.config.i("max_workers") ?? 0) {
      steps.append(maxWorkers == 0 ? ["config", "unset", "max_workers"] : ["config", "set", "max_workers", String(maxWorkers)])
    }
    store.act("cfg:limits", steps, success: "Limits saved")
  }
}

// MARK: - Panel

struct ContentHeight: PreferenceKey {
  static var defaultValue: CGFloat = 0
  static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

struct Panel: View {
  @EnvironmentObject var store: Store
  var snapshot = false
  /// The menu-bar window sizes itself from its content, and a ScrollView alone has no height of its
  /// own (it collapsed to nothing), so measure the content and give the scroll area that height.
  @State private var contentHeight: CGFloat = 300

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      header
      Picker("", selection: $store.tab) {
        ForEach(Tab.allCases) { t in Label(t.rawValue, systemImage: t.icon).tag(t) }
      }
      .pickerStyle(.segmented).labelsHidden().controlSize(.small)
      Divider()
      if snapshot { content } else {
        ScrollView {
          content.padding(.trailing, 6)
            .background(GeometryReader { g in Color.clear.preference(key: ContentHeight.self, value: g.size.height) })
        }
        .frame(height: min(max(contentHeight, 60), 580))
        .onPreferenceChange(ContentHeight.self) { h in if h > 0 { contentHeight = h } }
      }
      if let t = store.toast { toast(t) }
      Divider()
      footer
    }
    .padding(10)
    .frame(width: 440)
  }

  var content: some View {
    VStack(alignment: .leading, spacing: 4) {
      if let e = store.error {
        Text(e).font(.system(size: 11)).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
          .padding(6).background(RoundedRectangle(cornerRadius: 6).fill(Color.red.opacity(0.08)))
      }
      switch store.tab {
      case .now: NowTab()
      case .accounts: AccountsTab()
      case .machines: MachinesTab()
      case .stats: StatsTab()
      case .settings: SettingsTab()
      }
    }
    .padding(.horizontal, 2)
  }

  func toast(_ t: Toast) -> some View {
    HStack(alignment: .top, spacing: 6) {
      Image(systemName: t.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill").foregroundStyle(t.ok ? .green : .red)
      Text(t.text).font(.system(size: 11)).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
      Spacer()
      Button { store.toast = nil } label: { Image(systemName: "xmark").font(.system(size: 9)) }.buttonStyle(.borderless)
    }
    .padding(6).background(RoundedRectangle(cornerRadius: 6).fill((t.ok ? Color.green : Color.red).opacity(0.1)))
  }

  var header: some View {
    HStack(spacing: 6) {
      Image(systemName: "square.stack.3d.up.fill").foregroundStyle(.tint)
      Text("holt").font(.system(size: 13, weight: .bold))
      Text("\(store.accounts.count) accounts · \(store.running) running · \(store.needsYou) need you").font(.system(size: 11)).foregroundStyle(.secondary)
      Spacer()
      if store.loading || !store.busy.isEmpty { ProgressView().controlSize(.small) }
      Button { store.refresh() } label: { Image(systemName: "arrow.clockwise") }
        .buttonStyle(.borderless).help("Refresh now")
    }
  }

  var footer: some View {
    HStack {
      if let u = store.updated {
        Text("updated \(u.formatted(date: .omitted, time: .shortened))").font(.system(size: 10)).foregroundStyle(.secondary)
      }
      Spacer()
      Button("Dashboard in Terminal") { store.openTerminal("holt dash") }.buttonStyle(.borderless).font(.system(size: 11))
      Button { NSApp.terminate(nil) } label: { Image(systemName: "power") }.buttonStyle(.borderless).help("Quit HoltBar")
    }
  }
}

struct MenuLabel: View {
  @ObservedObject var store: Store
  var body: some View {
    // The menu bar shows: icon, running workers, tasks that need you, and the busiest Claude account's 5h usage.
    let icon = store.needsYou > 0 ? "exclamationmark.circle.fill" : store.anyProblem ? "exclamationmark.triangle" : store.running > 0 ? "bolt.circle" : "circle.hexagongrid"
    var parts: [String] = []
    if store.running > 0 { parts.append("▶\(store.running)") }
    if store.needsYou > 0 { parts.append("!\(store.needsYou)") }
    if let w = store.worstClaude { parts.append("\(Int(w.rounded()))%") }
    return HStack(spacing: 3) {
      Image(systemName: icon)
      if !parts.isEmpty { Text(parts.joined(separator: " ")).monospacedDigit() }
    }
  }
}

@main
enum Entry {
  // `HoltBar --snapshot out.png [--tab now|accounts|machines|stats|settings] [--expand] [--focus ID]`
  // renders the panel once to a PNG and exits (for docs and tests). --focus opens one account's
  // editor (claude:b) or one machine's (machine:air); --expand opens every row; --live lays it out
  // as the menu-bar window does (scrolling, 580 pt at most) to check sizing.
  static func main() {
    let args = CommandLine.arguments
    if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count {
      let tab = args.firstIndex(of: "--tab").flatMap { $0 + 1 < args.count ? Tab(rawValue: args[$0 + 1].capitalized) : nil } ?? .now
      let focus = args.firstIndex(of: "--focus").flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil }
      MainActor.assumeIsolated { snapshot(to: args[i + 1], tab: tab, expand: args.contains("--expand"), focus: focus, live: args.contains("--live")) }
      return
    }
    HoltBarApp.main()
  }

  /// Draws through a real (off-screen) window, so AppKit controls render too.
  @MainActor static func snapshot(to path: String, tab: Tab, expand: Bool, focus: String?, live: Bool = false) {
    _ = NSApplication.shared
    NSApp.setActivationPolicy(.prohibited)
    let store = Store(autoRefresh: false)
    store.expandAll = expand
    store.tab = tab
    store.focus = focus
    store.refreshNow()
    let host = NSHostingView(rootView: Panel(snapshot: !live).environmentObject(store).background(Color(nsColor: .windowBackgroundColor)))
    host.layoutSubtreeIfNeeded()
    RunLoop.current.run(until: Date().addingTimeInterval(0.2))  // let --live measure its content
    let size = host.fittingSize
    host.frame = NSRect(origin: .zero, size: size)
    let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
    window.contentView = host
    host.layoutSubtreeIfNeeded()
    RunLoop.current.run(until: Date().addingTimeInterval(0.3))
    // 2x, like a Retina screen.
    guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2),
      bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
    else { fail() }
    rep.size = size
    host.cacheDisplay(in: host.bounds, to: rep)
    guard let png = rep.representation(using: .png, properties: [:]) else { fail() }
    try? png.write(to: URL(fileURLWithPath: path))
    print("wrote \(path)")
  }

  static func fail() -> Never { FileHandle.standardError.write("render failed\n".data(using: .utf8)!); exit(1) }
}

struct HoltBarApp: App {
  @StateObject private var store = Store()
  var body: some Scene {
    MenuBarExtra {
      Panel().environmentObject(store)
    } label: {
      MenuLabel(store: store)
    }
    .menuBarExtraStyle(.window)
  }
}
