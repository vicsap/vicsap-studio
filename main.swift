import Cocoa
import IOKit.ps

func batteryRows() -> Rows {
  guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
    let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
  else { return [] }
  for src in sources {
    if let d = IOPSGetPowerSourceDescription(info, src)?.takeUnretainedValue() as? [String: Any],
      let n = d[kIOPSCurrentCapacityKey] as? Int, let max = d[kIOPSMaxCapacityKey] as? Int, max > 0
    {
      return [("Заряд", "\(100*n/max)%"), ("", d[kIOPSPowerSourceStateKey] as? String ?? "")]
    }
  }
  return [("Нет батареи", "")]
}
func fmt(_ x: Double) -> String { String(format: "%.1f", x) }
func size(_ n: Double) -> String {
  var x = n
  for u in ["Б", "КБ", "МБ", "ГБ", "ТБ"] {
    if x < 1024 || u == "ТБ" { return fmt(x).replacingOccurrences(of: ".", with: ",") + " " + u }
    x /= 1024
  }
  return "—"
}
typealias Rows = [(String, String)]
struct Sample {
  var battery = Rows(), cpu = Rows(), mem = Rows(), temps = Rows(), fans = Rows(), net = Rows(),
    up = Rows(), proc = Rows()
  var disks = [Volume](), ports = [String](), port = "", bytes = [Double]()
  var history = [Double](), ram = [Double](), incoming = [Double](), outgoing = [Double](),
    times = [Double](), degrees = [Double?](), processLevels = [Double]()
  var memoryUsed = 0.0, swap = 0.0, user = 0.0, system = 0.0, byMemory = false
}
class Reader {
  var prev = [Double](repeating: 0, count: 15), last = 0.0, iface = "", s = Sample()
  func read() -> Sample {
    var v = [Double](repeating: 0, count: 15)
    var buf = [CChar](repeating: 0, count: 32)
    var available = [CChar](repeating: 0, count: 1024)
    collect(&v, &buf, defaults.string(forKey: "port") ?? "", &available)
    s.ports = Array(Set(String(cString: available).split(separator: ",").map(String.init))).sorted()
    let id = String(cString: buf)
    let now = ProcessInfo.processInfo.systemUptime
    let delta = (0..<4).map { v[$0] - prev[$0] }
    let total = max(1, delta.reduce(0, +))
    let pc = delta.map { 100 * $0 / total }
    if last > 0 {
      s.times = Array((s.times + [now]).suffix(60))
      s.user = pc[0] + pc[3]
      s.system = pc[1]
      s.cpu = [0, 1, 3, 2].map { (["User", "Sys", "Idle", "Nice"][$0], fmt(pc[$0]) + "%") }
      s.history = Array((s.history + [1 - pc[2] / 100]).suffix(60))
    }
    s.memoryUsed = v[4] + v[5] + v[8]
    s.swap = v[9]
    s.mem = (4...9).map {
      (["Wired", "Active", "Inactive", "Free", "Compressed", "Swap"][$0 - 4], size(v[$0]))
    }
    s.ram = Array(
      (s.ram + [(v[4] + v[5] + v[8]) / Double(ProcessInfo.processInfo.physicalMemory)]).suffix(60))
    let parts = id.split(separator: " ")
    s.net = [
      ("Interface", parts.first.map(String.init) ?? "—"),
      ("IP", parts.count > 1 ? String(parts[1]) : "—"),
    ]
    for i in 13...14 {
      s.net.append(
        (
          i == 13 ? "In" : "Out",
          id == iface && !id.isEmpty && last > 0
            ? size(max(0, v[i] - prev[i]) / max(0.1, now - last)) + "/s" : "—"
        ))
    }
    if id != iface || id.isEmpty {
      s.incoming = []
      s.outgoing = []
    } else if last > 0 {
      s.incoming = Array(
        (s.incoming + [max(0, v[13] - prev[13]) / max(0.1, now - last)]).suffix(60))
      s.outgoing = Array(
        (s.outgoing + [max(0, v[14] - prev[14]) / max(0.1, now - last)]).suffix(60))
    }
    s.port = parts.first.map(String.init) ?? ""
    s.bytes = [v[13], v[14]]
    for i in 0...1 {
      s.net.append(
        (
          i == 0 ? "Total In" : "Total Out",
          s.port.isEmpty ? "—" : size(totalBytes(s.bytes[i], s.port, i))
        ))
    }
    prev = v
    last = now
    iface = id
    s.disks = volumeList()
    func readings(_ keys: [String]) -> [Double] {
      keys.map { sensor($0) }.filter { $0.isFinite && $0 > 0 && $0 < 130 }
    }
    func average(_ values: [Double]) -> Double? {
      values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }
    let fast = readings(["Tp01", "Tp05", "Tp09", "Tp0D"])
    let eco = readings(["Te05", "Te0S", "Te09", "Te0H"])
    let gpu = readings(["Tg0G", "Tg0H", "Tg0K", "Tg0L", "Tg0d", "Tg0e", "Tg0j"])
    let groups: [(String, Double?)] = [
      ("CPU сред.", average(fast + eco)), ("CPU макс.", (fast + eco).max()),
      ("P-ядра", average(fast)), ("E-ядра", average(eco)), ("Графика", average(gpu)),
      ("У памяти", average(readings(["Tm0p", "Tm1p", "Tm2p"]))), ("SSD", readings(["TH0x"]).first),
      ("Wi-Fi", readings(["TW0P"]).first),
    ]
    s.degrees = groups.map { $0.1 }
    s.battery = batteryRows()
    let u = val("unit")
    s.temps = groups.map {
      (
        $0.0,
        $0.1.map { t in fmt(u == 1 ? t * 1.8 + 32 : u == 2 ? t + 273.15 : t) + ["°C", "°F", "K"][u]
        } ?? "—"
      )
    }
    s.fans = ["F0Ac", "F0Mn", "F0Mx", "F0Tg", "F1Ac"].enumerated().compactMap { i, key in
      let t = sensor(key)
      return t.isFinite && t >= 0 && t < 30000
        ? (["Fan 1", "Min", "Max", "Target", "Fan 2"][i], "\(Int(t)) rpm") : nil
    }
    let memory = val("sort") == 1
    let p = Process()
    let pipe = Pipe()
    p.executableURL = URL(fileURLWithPath: "/bin/ps")
    p.arguments = memory ? ["-Aco", "rss=,comm=", "-m"] : ["-Aco", "pcpu=,comm=", "-r"]
    p.standardOutput = pipe
    var lines = Rows()
    var levels = [Double]()
    s.byMemory = memory
    if (try? p.run()) != nil {
      let data = pipe.fileHandleForReading.readDataToEndOfFile()
      p.waitUntilExit()
      for line in String(decoding: data, as: UTF8.self).split(separator: "\n") {
        let a = line.trimmingCharacters(in: .whitespaces).split(separator: " ", maxSplits: 1)
        if a.count == 2 {
          levels.append(Double(a[0]) ?? 0)
          lines.append(
            (String(a[1]), memory ? size((Double(a[0]) ?? 0) * 1024) : String(a[0]) + "%"))
        }
      }
    }
    let omit = val("widgetFilter") == 1
    let top = lines.indices.filter { !omit || !widgetProcess(lines[$0].0) }.sorted {
      levels[$0] > levels[$1]
    }.prefix(5)
    s.proc = top.map { lines[$0] }
    s.processLevels = top.map { levels[$0] }
    let m = Int(now) / 60
    s.up = [
      ("Uptime", ""), ("", "\(m/1440) д \(m/60%24) ч \(m%60) мин"), ("Processes", ""),
      ("", String(lines.count)), ("Load Average", ""),
      ("", v[10...12].map(fmt).joined(separator: " ")),
    ]
    return s
  }
}
let tests = CommandLine.arguments.contains("--check")
let testDomain = "com.vicsap.studio.test." + UUID().uuidString
let defaults = tests ? UserDefaults(suiteName: testDomain)! : UserDefaults.standard
class Controller: NSObject, NSApplicationDelegate {
  let prefs = Preferences()
  @objc func settings() { prefs.show(board.s) }
  func fit(_ window: NSWindow, _ view: Board, _ mini: Bool) {
    let screen = (window.screen ?? NSScreen.main)!.visibleFrame
    let d = dimensions(mini)
    let scale = min(
      mini ? [1.0, 0.75, 1.25, 1.5][val("zoom")] : (large ? 1.25 : 1),
      (screen.width - 20) / d.width, (screen.height - 20) / d.height)
    let top = window.frame.maxY
    window.setContentSize(NSSize(width: d.width * scale, height: d.height * scale))
    view.bounds = NSRect(origin: .zero, size: d)
    window.setFrameTopLeftPoint(
      NSPoint(
        x: max(screen.minX, min(window.frame.minX, screen.maxX - window.frame.width)),
        y: min(screen.maxY, max(top, screen.minY + window.frame.height))))
    view.theme = val("theme")
    view.needsDisplay = true
  }
  func apply() {
    fit(win, board, board.mini)
    fit(widget, small, true)
  }
  let board = Board(frame: NSRect(x: 0, y: 0, width: 1176, height: 298)), reader = Reader()
  let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
  let win = NSPanel(
    contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
    defer: false)
  let small = Board(frame: NSRect(x: 0, y: 0, width: 546, height: 144))
  let widget = NSPanel(
    contentRect: NSRect(x: 0, y: 0, width: 546, height: 144),
    styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    win.orderFrontRegardless()
    return true
  }
  @objc func desktop(_ sender: NSMenuItem) {
    if widget.isVisible { widget.orderOut(nil) } else { widget.orderFrontRegardless() }
    sender.state = widget.isVisible ? .on : .off
    defaults.set(widget.isVisible, forKey: "desktop")
  }
  var large = false, paused = false
  @objc func pause() {
    paused.toggle()
    item.menu?.items[6].title = paused ? "Продолжить" : "Приостановить"
    board.needsDisplay = true
    small.needsDisplay = true
    if !paused { request() }
  }
  func request() {
    pending?.cancel()
    if !busy { sample() }
  }
  var pending: DispatchWorkItem?, busy = false
  func showFull() {
    board.mini = false
    apply()
    win.orderFrontRegardless()
  }
  @objc func switchPanel() {
    let center = NSPoint(x: win.frame.midX, y: win.frame.midY)
    board.mini.toggle()
    apply()
    if let screen = win.screen?.visibleFrame {
      let x = min(max(screen.minX, center.x - win.frame.width / 2), screen.maxX - win.frame.width)
      let y = min(max(screen.minY, center.y - win.frame.height / 2), screen.maxY - win.frame.height)
      win.setFrameOrigin(NSPoint(x: x, y: y))
    }
    win.orderFrontRegardless()
  }
  func applicationDidFinishLaunching(_ notification: Notification) {
    defaults.register(defaults: [
      "updates": 1,
      "order": [0, 1, 7, 2, 4, 5, 3, 6, 8], "full8": 1, "full3": 1, "full6": 1, "mini2": 1,
      "mini3": 1, "mini4": 1, "mini5": 1, "mini6": 1, "mini8": 1,
    ])
    prefs.changed = { [weak self] in
      self?.apply()
      self?.request()
    }
    item.button?.title = "V"
    item.button?.toolTip = "Vicsap Studio"
    let menu = NSMenu()
    for (title, action) in [
      ("Показать / скрыть", #selector(toggle)), ("Масштаб панели 125%", #selector(resize)),
      ("Поверх окон", #selector(pin)), ("Виджет на рабочем столе", #selector(desktop)),
      ("Настройки…", #selector(settings)), ("Завершить мониторинг", #selector(quit)),
      ("Приостановить", #selector(pause)),
    ] {
      let m = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
      m.target = self
    }
    item.menu = menu
    board.menuAction = { [weak self] in
      menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
      self?.board.needsDisplay = true
    }
    win.title = "Vicsap Studio"
    widget.title = "Vicsap Studio · Виджет"
    win.isReleasedWhenClosed = false
    small.mini = true
    small.menuAction = board.menuAction
    widget.contentView = small
    widget.isReleasedWhenClosed = false
    widget.isOpaque = false
    widget.backgroundColor = .clear
    widget.hidesOnDeactivate = false
    widget.hasShadow = true
    widget.isMovableByWindowBackground = true
    widget.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
    widget.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
    if let frame = NSScreen.main?.visibleFrame {
      widget.setFrameTopLeftPoint(NSPoint(x: frame.minX + 20, y: frame.maxY - 20))
    }
    if !CommandLine.arguments.contains("--check") {
      widget.setFrameAutosaveName("StudioDesktop")
      if defaults.bool(forKey: "desktop") { desktop(menu.items[3]) }
    }
    win.isOpaque = false
    win.backgroundColor = .clear
    win.hidesOnDeactivate = false
    win.hasShadow = true
    win.isMovableByWindowBackground = true
    win.contentView = board
    win.level = defaults.bool(forKey: "pin") ? .floating : .normal
    menu.items[2].state = win.level == .floating ? .on : .off
    layout()
    win.center()
    win.orderFrontRegardless()
    sample()
  }
  func layout() { apply() }
  @objc func resize() {
    board.mini = false
    large.toggle()
    item.menu?.items[1].state = large ? .on : .off
    layout()
    win.orderFrontRegardless()
  }
  @objc func pin(_ sender: NSMenuItem) {
    let on = win.level != .floating
    win.level = on ? .floating : .normal
    sender.state = on ? .on : .off
    defaults.set(on, forKey: "pin")
  }
  @objc func toggle() { if win.isVisible { win.orderOut(nil) } else { win.orderFrontRegardless() } }
  @objc func quit() { NSApp.terminate(nil) }
  func sample() {
    guard !paused && !busy else { return }
    busy = true
    DispatchQueue.global(qos: .utility).async { [self] in
      let s = reader.read()
      DispatchQueue.main.async { [self] in
        busy = false
        if !CommandLine.arguments.contains("--check") { prefs.periodic() }
        if board.s.ports != s.ports || board.s.disks.map({ $0.id }) != s.disks.map({ $0.id }) {
          assignIcons(s.disks, defaults)
          prefs.data = s
          if prefs.panel.isVisible && prefs.tabs.selectedSegment == 2 { prefs.refresh() }
        }
        board.s = s
        board.needsDisplay = true
        small.s = s
        small.theme = board.theme
        small.needsDisplay = true
        if let v = s.history.last { item.button?.title = "V  \(Int(v*100))%" }
        if CommandLine.arguments.contains("--check"), s.history.count >= 16 {
          verify(s)
          return
        }
        let task = DispatchWorkItem { [weak self] in self?.sample() }
        pending = task
        DispatchQueue.main.asyncAfter(
          deadline: .now()
            + (CommandLine.arguments.contains("--check")
              ? 0.4 : [2.0, 1.0, 5.0, 10.0][val("rate")]),
          execute: task)
      }
    }
  }
  func verify(_ s: Sample) {
    let root = URL(fileURLWithPath: CommandLine.arguments.last!)
    func snap(_ v: NSView, _ id: String) {
      let bmp = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
      v.cacheDisplay(in: v.bounds, to: bmp)
      try! bmp.representation(using: .png, properties: [:])!.write(
        to: root.appendingPathComponent(id + ".png"))
    }
    print(
      "CPU", s.history.last ?? -1, "RAM", s.memoryUsed, "net samples", s.incoming.count, "disks",
      s.disks.count, "temperatures", s.degrees.compactMap { $0 }.count, "fans", s.fans.count,
      "processes", s.proc.count)
    snap(board, "Dashboard")
    precondition(board.areas.count == 6 && small.mini)
    switchPanel()
    precondition(board.mini && board.bounds.width == 504)
    switchPanel()
    precondition(!board.mini)
    pause()
    precondition(paused)
    resize()
    resize()
    precondition(!large)
    paused = false
    widget.orderFrontRegardless()
    snap(small, "Compact")
    prefs.show(s)
    for i in 0...2 {
      prefs.tabs.selectedSegment = i
      prefs.refresh()
      let v = prefs.panel.contentView!
      v.wantsLayer = true
      v.layer?.backgroundColor = rgb(0x171e2b).cgColor
      v.layoutSubtreeIfNeeded()
      snap(v, "Settings" + String(i))
    }
    for i in modules.indices {
      defaults.set(0, forKey: "full" + String(i))
      defaults.set(0, forKey: "mini" + String(i))
    }
    defaults.set(1, forKey: "memStyle")
    defaults.set(1, forKey: "cpuStyle")
    defaults.set(1, forKey: "style")
    defaults.set(1, forKey: "miniStyle")
    defaults.set(1, forKey: "theme")
    defaults.set(1, forKey: "unit")
    defaults.set(1, forKey: "sort")
    let extra = reader.read()
    precondition(
      extra.byMemory && extra.temps[0].1.hasSuffix("°F")
        && extra.processLevels.sorted(by: >) == extra.processLevels)
    board.s = extra
    small.s = extra
    apply()
    snap(board, "Vertical")
    snap(small, "Tall")
    precondition(board.areas.count == 9 && small.areas.count == 9)
    if !extra.port.isEmpty {
      prefs.resetTraffic()
      precondition(totalBytes(extra.bytes[0], extra.port, 0) == 0)
    }
    print("Verified: all modules, compact toggle, scale, pause, units, sorting and traffic reset")
    defaults.removePersistentDomain(forName: testDomain)
    quit()
  }
}
if CommandLine.arguments.contains("--check-release") {
  let done = DispatchSemaphore(value: 0)
  latestRelease(officialRepo) { release in
    if let release = release, let version = release.version,
      let file = release.download(officialRepo)
    {
      print("Latest", version, file.absoluteString)
      done.signal()
    }
  }
  exit(done.wait(timeout: .now() + 20) == .success ? 0 : 1)
}
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let controller = Controller()
app.delegate = controller
app.run()
