// HoltBar: a macOS menu-bar view of holt (accounts, limits, machines, running work, what needs you).
// It only reads: every refresh runs `holt dash --json` and draws the result. Build: macos/HoltBar/build.sh
import AppKit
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
  var plan: String? { raw.s("plan") }
  var fiveReset: Date? { Fmt.date(raw["five_resets_epoch"] ?? raw["five_resets"]) }
  var sevenReset: Date? { Fmt.date(raw["seven_resets_epoch"] ?? raw["seven_resets"]) }
  var usageAge: Int? { raw.i("usage_age_s") }
  var source: String? { raw.s("usage_source") }
}

struct Machine: Identifiable {
  let raw: JSON
  var id: String { raw.s("name") ?? "?" }
  var host: String { raw.s("host") ?? "-" }
  var reachable: Bool { raw.b("reachable") ?? false }
  var slots: Int { raw.i("slots") ?? 0 }
  var running: Int { raw.i("running") ?? 0 }
  var memFreeGB: Double { (raw.d("mem_free_mb") ?? 0) / 1024 }
  var memTotalGB: Double { (raw.d("mem_total_mb") ?? 0) / 1024 }
  var load: String { raw.s("load") ?? "?" }
  var cpus: Int { raw.i("cpus") ?? 0 }
  var power: String { raw.s("power") ?? "" }
  var roles: [String] { raw["roles"] as? [String] ?? [] }
  var onBattery: Bool { power.contains("Battery") }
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
}

// MARK: - Store

@MainActor
final class Store: ObservableObject {
  @Published var accounts: [Account] = []
  @Published var machines: [Machine] = []
  @Published var jobs: [Job] = []
  @Published var attention: [Attention] = []
  @Published var summary: JSON = [:]
  @Published var updated: Date?
  @Published var error: String?
  @Published var loading = false
  @AppStorage("refreshSeconds") var refreshSeconds: Double = 30
  @AppStorage("notify") var notify = true
  @AppStorage("holtPath") var holtPathSetting = ""

  private var timer: Timer?
  private var seenAttention: Set<String> = []
  private var firstLoad = true

  init(autoRefresh: Bool = true) {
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
    c.append(NSHomeDirectory() + "/.local/bin/holt")
    if let p = Bundle.main.object(forInfoDictionaryKey: "HoltPath") as? String { c.append(p) }
    c += ["/opt/homebrew/bin/holt", "/usr/local/bin/holt"]
    return c.first { FileManager.default.isExecutableFile(atPath: $0) }
  }

  nonisolated static var shellPath: String {
    let h = NSHomeDirectory()
    return "\(h)/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
  }

  func refresh() {
    guard !loading else { return }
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
    p.currentDirectoryURL = URL(fileURLWithPath: cwd ?? NSHomeDirectory())
    let out = Pipe(), err = Pipe()
    p.standardOutput = out
    p.standardError = err
    p.standardInput = FileHandle.nullDevice
    do { try p.run() } catch { return (-1, Data(), error.localizedDescription) }
    let data = out.fileHandleForReading.readDataToEndOfFile()
    let e = String(data: err.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
    p.waitUntilExit()
    return (p.terminationStatus, data, e)
  }

  private func apply(_ r: (Int32, Data, String)) {
    loading = false
    guard r.0 == 0, let obj = try? JSONSerialization.jsonObject(with: r.1) as? JSON else {
      error = r.2.isEmpty ? "holt dash failed (exit \(r.0))" : r.2.trimmingCharacters(in: .whitespacesAndNewlines)
      return
    }
    error = nil
    accounts = (obj["accounts"] as? [JSON] ?? []).map(Account.init)
    machines = (obj["machines"] as? [JSON] ?? []).map(Machine.init)
    jobs = (obj["jobs"] as? [JSON] ?? []).map(Job.init)
    attention = (obj["attention"] as? [JSON] ?? []).map(Attention.init)
    summary = obj["summary"] as? JSON ?? [:]
    updated = Date()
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

  // Menu-bar label numbers
  var running: Int { summary.i("running") ?? jobs.filter { $0.state == "working" }.count }
  var needsYou: Int { summary.i("attention") ?? attention.count }
  var worstClaude: Double? {
    accounts.filter { $0.vendor == "claude" }.compactMap { $0.fiveHour }.max()
  }
  var anyProblem: Bool {
    error != nil || accounts.contains { $0.level == "signed_out" || $0.level == "limit" } || machines.contains { !$0.reachable }
  }

  // Actions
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

// MARK: - Views

struct Bar: View {
  let value: Double?
  var body: some View {
    GeometryReader { g in
      ZStack(alignment: .leading) {
        Capsule().fill(Color.secondary.opacity(0.18))
        Capsule().fill(color).frame(width: g.size.width * CGFloat(min(100, max(0, value ?? 0)) / 100))
      }
    }
    .frame(height: 5)
  }
  var color: Color {
    guard let v = value else { return .gray }
    return v >= 80 ? .red : v >= 50 ? .orange : .green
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

func statusColor(_ s: String) -> Color {
  switch s {
  case "working": return .blue
  case "review", "completed": return .green
  case "input-required": return .orange
  case "failed", "lost": return .red
  case "limited": return .purple
  default: return .gray
  }
}

struct AttentionRow: View {
  @EnvironmentObject var store: Store
  let a: Attention
  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      HStack(spacing: 6) {
        Badge(text: a.status == "input-required" ? "QUESTION" : a.status.uppercased(), color: statusColor(a.status))
        Text("\(a.task)  \(a.title)").font(.system(size: 12, weight: .medium)).lineLimit(1)
        Spacer()
        Text(a.repo).font(.system(size: 10)).foregroundStyle(.secondary)
      }
      if !a.summary.isEmpty {
        Text(a.summary).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(2)
      }
    }
    .padding(6).background(RoundedRectangle(cornerRadius: 6).fill(Color.secondary.opacity(0.07)))
    .contentShape(Rectangle())
    .onTapGesture { store.openTerminal("holt result \(a.task)", in: a.root) }
    .help("Click: open `holt result \(a.task)` in Terminal")
    .contextMenu {
      Button("Show result in Terminal") { store.openTerminal("holt result \(a.task)", in: a.root) }
      Button("Show log in Terminal") { store.openTerminal("holt logs \(a.task)", in: a.root) }
      Button("Copy: holt result \(a.task)") { store.copy("cd \(Store.shq(a.root)) && holt result \(a.task)") }
      Button("Open repo in Finder") { NSWorkspace.shared.open(URL(fileURLWithPath: a.root)) }
    }
  }
}

struct JobRow: View {
  @EnvironmentObject var store: Store
  let j: Job
  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      HStack(spacing: 6) {
        Circle().fill(statusColor(j.state)).frame(width: 7, height: 7)
        Text("\(j.task)  \(j.title.isEmpty ? j.repo : j.title)").font(.system(size: 12, weight: .medium)).lineLimit(1)
        Spacer()
        if let s = j.started { Text(Fmt.dur(Int(-s.timeIntervalSinceNow))).font(.system(size: 10).monospacedDigit()).foregroundStyle(.secondary) }
      }
      HStack(spacing: 4) {
        Text("\(j.repo) · \(j.account) @ \(j.machine) · \(j.model)")
        if j.commits > 0 { Text("· \(j.commits) commit\(j.commits == 1 ? "" : "s")") }
        if let idle = j.idle, idle > 120, j.state == "working" { Text("· quiet \(Fmt.dur(idle))").foregroundStyle(.orange) }
      }
      .font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
      if !j.activity.isEmpty || j.state == "working" {
        Text(j.activity.isEmpty ? "starting…" : j.activity).font(.system(size: 10, design: .monospaced)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
      }
    }
    .padding(.vertical, 3)
    .contextMenu {
      Button("Follow log in Terminal") { store.openTerminal("holt logs \(j.task) -f") }
      Button("Copy: holt logs \(j.task) -f") { store.copy("holt logs \(j.task) -f") }
      Button("Copy: holt cancel \(j.task)") { store.copy("holt cancel \(j.task)") }
    }
  }
}

struct AccountRow: View {
  @EnvironmentObject var store: Store
  let a: Account
  var body: some View {
    VStack(alignment: .leading, spacing: 3) {
      HStack(spacing: 6) {
        Circle().fill(dot).frame(width: 7, height: 7).help(dotHelp)
        Text(a.id).font(.system(size: 12, weight: .medium))
        Text("@ \(a.machine)").font(.system(size: 10)).foregroundStyle(.secondary)
        if a.running > 0 { Badge(text: "▶ \(a.running)", color: .blue) }
        if a.level == "limit" { Badge(text: "AT LIMIT", color: .red) }
        if a.signedIn == false { Badge(text: "SIGNED OUT", color: .red) }
        Spacer()
        if let plan = a.plan { Text(plan).font(.system(size: 10)).foregroundStyle(.secondary) }
      }
      if a.fiveHour != nil || a.sevenDay != nil {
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
      Button("Sign in again (Terminal)") { store.openTerminal("holt account login \(a.id)") }
      Button("Refresh usage (Terminal)") { store.openTerminal("holt usage \(a.id) --refresh") }
    }
  }

  func meter(_ label: String, _ v: Double?, _ reset: Date?) -> some View {
    VStack(alignment: .leading, spacing: 1) {
      HStack {
        Text("\(label) \(Fmt.pct(v))").font(.system(size: 10, weight: .medium).monospacedDigit())
        Spacer()
        if let r = Fmt.until(reset) { Text(r).font(.system(size: 9)).foregroundStyle(.secondary) }
      }
      Bar(value: v)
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
    .help("\(m.host == "-" ? "this Mac" : "ssh \(m.host)") · roles: \(m.roles.joined(separator: ", "))")
    .contextMenu {
      if m.host != "-" { Button("SSH in Terminal") { store.openTerminal("ssh \(m.host)") } }
      Button("holt machines (Terminal)") { store.openTerminal("holt machines") }
    }
  }
}

struct Panel: View {
  @EnvironmentObject var store: Store
  @State private var showSettings = false
  var snapshot = false

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      header
      Divider()
      if snapshot { content } else { ScrollView { content }.frame(maxHeight: 560) }
      Divider()
      footer
      if showSettings { SettingsView().padding(.top, 4) }
    }
    .padding(10)
    .frame(width: 400)
  }

  var content: some View {
        VStack(alignment: .leading, spacing: 4) {
          if let e = store.error {
            Text(e).font(.system(size: 11)).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
              .padding(6).background(RoundedRectangle(cornerRadius: 6).fill(Color.red.opacity(0.08)))
          }
          SectionHeader(title: "Needs you", trailing: store.attention.isEmpty ? "nothing" : "\(store.attention.count)")
          ForEach(store.attention) { AttentionRow(a: $0) }

          let running = store.jobs.filter { $0.state == "working" }
          SectionHeader(title: "Running", trailing: running.isEmpty ? "nothing" : "\(running.count)")
          ForEach(running) { JobRow(j: $0) }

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
        .padding(.horizontal, 2)
  }

  var header: some View {
    HStack(spacing: 6) {
      Image(systemName: "square.stack.3d.up.fill").foregroundStyle(.tint)
      Text("holt").font(.system(size: 13, weight: .bold))
      Text("\(store.accounts.count) accounts · \(store.running) running").font(.system(size: 11)).foregroundStyle(.secondary)
      Spacer()
      if snapshot {
        Image(systemName: "arrow.clockwise").foregroundStyle(.secondary)
      } else {
        if store.loading { ProgressView().controlSize(.small) }
        Button { store.refresh() } label: { Image(systemName: "arrow.clockwise") }
          .buttonStyle(.borderless).help("Refresh now")
      }
    }
  }

  var footer: some View {
    HStack {
      if let u = store.updated {
        Text("updated \(u.formatted(date: .omitted, time: .shortened))").font(.system(size: 10)).foregroundStyle(.secondary)
      }
      Spacer()
      if snapshot {
        Text("Dashboard").font(.system(size: 11)).foregroundStyle(.tint)
        Image(systemName: "gearshape").foregroundStyle(.secondary)
        Image(systemName: "power").foregroundStyle(.secondary)
      } else {
      Button("Dashboard") { store.openTerminal("holt dash") }.buttonStyle(.borderless).font(.system(size: 11))
      Button { showSettings.toggle() } label: { Image(systemName: "gearshape") }.buttonStyle(.borderless)
      Button { NSApp.terminate(nil) } label: { Image(systemName: "power") }.buttonStyle(.borderless).help("Quit HoltBar")
      }
    }
  }
}

struct SettingsView: View {
  @EnvironmentObject var store: Store
  @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
  @State private var loginError: String?
  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack {
        Text("Refresh every").font(.system(size: 11))
        Picker("", selection: Binding(get: { store.refreshSeconds }, set: { store.refreshSeconds = $0; store.schedule() })) {
          Text("15 s").tag(15.0); Text("30 s").tag(30.0); Text("1 min").tag(60.0); Text("5 min").tag(300.0)
        }
        .labelsHidden().frame(width: 90)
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
    }
    .padding(8).background(RoundedRectangle(cornerRadius: 6).fill(Color.secondary.opacity(0.07)))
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
  // `HoltBar --snapshot out.png` renders the panel once to a PNG and exits (for docs and tests).
  static func main() {
    let args = CommandLine.arguments
    if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count {
      MainActor.assumeIsolated { snapshot(to: args[i + 1]) }
      return
    }
    HoltBarApp.main()
  }

  @MainActor static func snapshot(to path: String) {
    let store = Store(autoRefresh: false)
    store.refreshNow()
    let view = Panel(snapshot: true).environmentObject(store).background(Color(nsColor: .windowBackgroundColor))
    let r = ImageRenderer(content: view)
    r.scale = 2
    guard let img = r.nsImage, let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
      let png = rep.representation(using: .png, properties: [:])
    else { FileHandle.standardError.write("render failed\n".data(using: .utf8)!); exit(1) }
    try? png.write(to: URL(fileURLWithPath: path))
    print("wrote \(path)")
  }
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
