import Cocoa

func rgb(_ n: Int) -> NSColor {
  NSColor(
    srgbRed: Double(n >> 16) / 255, green: Double(n >> 8 & 255) / 255, blue: Double(n & 255) / 255,
    alpha: 1)
}
let palette = [
  0x65e4c1, 0x94beff, 0xfcae83, 0xc6a9ff, 0xff8582, 0xbbe675, 0xff93c2, 0xffcf70, 0xbec9de,
].map(rgb)
let muted = rgb(0xa6b3c8)
let ink = rgb(0xf0f4fc)
let surface = rgb(0x171e2b)
let chrome = rgb(0x111926)
let divider = rgb(0x293241)
let vio = rgb(0xb3a0ff)
let blue = rgb(0x6cbcff)
let orange = rgb(0xffb27b)
let symbols = [
  "cpu", "memorychip", "externaldrive", "clock", "thermometer.medium", "waveform.path.ecg",
  "fanblades", "wifi", "battery.75",
]
let physical = Double(ProcessInfo.processInfo.physicalMemory)
let model: String = {
  var length = 0
  sysctlbyname("machdep.cpu.brand_string", nil, &length, nil, 0)
  guard length > 0 else { return "Mac" }
  var bytes = [CChar](repeating: 0, count: length)
  sysctlbyname("machdep.cpu.brand_string", &bytes, &length, nil, 0)
  return String(cString: bytes)
}()
func diskSize(_ bytes: Double) -> String {
  let formatter = ByteCountFormatter()
  formatter.countStyle = .decimal
  formatter.allowedUnits = [.useMB, .useGB, .useTB]
  return formatter.string(fromByteCount: Int64(min(Double(Int64.max / 2), max(0, bytes))))
    .replacingOccurrences(of: "GB", with: "ГБ").replacingOccurrences(of: "MB", with: "МБ")
    .replacingOccurrences(of: "TB", with: "ТБ")
}
func decimal(_ n: Double) -> String { fmt(n).replacingOccurrences(of: ".", with: ",") }
func tileRect(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> NSRect {
  NSRect(x: x, y: y, width: w, height: h)
}
func box(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ color: NSColor, _ r: Double = 0) {
  color.setFill()
  NSBezierPath(roundedRect: tileRect(x, y, w, h), xRadius: r, yRadius: r).fill()
}
@discardableResult func label(
  _ text: String, _ x: Double, _ y: Double, _ width: Double, _ size: Double = 13,
  _ color: NSColor = ink, _ weight: NSFont.Weight = .regular, _ align: NSTextAlignment = .left
) -> Double {
  let p = NSMutableParagraphStyle()
  p.lineBreakMode = .byTruncatingTail
  p.alignment = align
  let f = NSFont.systemFont(ofSize: size, weight: weight)
  let a: [NSAttributedString.Key: Any] = [.font: f, .foregroundColor: color, .paragraphStyle: p]
  let str = text as NSString
  str.draw(in: tileRect(x, y, max(1, width), size * 1.45), withAttributes: a)
  return ceil(str.size(withAttributes: a).width)
}
func drawImage(_ image: NSImage?, _ x: Double, _ y: Double, _ n: Double) {
  guard let image = image, image.size.width > 0 else { return }
  let scale = n / max(image.size.width, image.size.height)
  let w = image.size.width * scale
  let h = image.size.height * scale
  image.draw(
    in: tileRect(x + (n - w) / 2, y + (n - h) / 2, w, h), from: .zero, operation: .sourceOver,
    fraction: 1, respectFlipped: true, hints: nil)
}
private var cache = [String: NSImage]()
func glyph(_ name: String, _ x: Double, _ y: Double, _ n: Double, _ c: NSColor = muted) {
  let key = name + c.description
  if cache[key] == nil, let icon = NSImage(systemSymbolName: name, accessibilityDescription: nil) {
    let result = NSImage(size: NSSize(width: 52, height: 52), flipped: false) { r in
      let factor = 50 / max(icon.size.width, icon.size.height)
      let w = icon.size.width * factor
      let h = icon.size.height * factor
      icon.draw(in: tileRect((52 - w) / 2, (52 - h) / 2, w, h))
      c.setFill()
      r.fill(using: .sourceAtop)
      return true
    }
    result.isTemplate = false
    cache[key] = result
  }
  drawImage(cache[key], x, y, n)
}
func shape(_ points: [NSPoint], _ color: NSColor, _ width: Double) {
  guard let p = points.first else { return }
  let path = NSBezierPath()
  path.move(to: p)
  points.dropFirst().forEach { path.line(to: $0) }
  path.lineJoinStyle = .round
  path.lineCapStyle = .round
  path.lineWidth = width
  color.setStroke()
  path.stroke()
}
func bar(
  _ x: Double, _ y: Double, _ width: Double, _ h: Double, _ fraction: Double, _ color: NSColor
) {
  box(x, y, width, h, rgb(0x313b4b), h / 2)
  if fraction > 0 { box(x, y, max(1, min(1, fraction) * width), h, color, h / 2) }
}
func graph(
  _ x: Double, _ y: Double, _ w: Double, _ h: Double, _ streams: [([Double], NSColor)],
  _ limit: Double = 1, _ bars: Bool = false
) {
  for i in 1...3 {
    let p = NSBezierPath()
    p.move(to: NSPoint(x: x, y: y + h * Double(i) / 3))
    p.line(to: NSPoint(x: x + w, y: y + h * Double(i) / 3))
    p.setLineDash([3, 5], count: 2, phase: 0)
    p.lineWidth = 1
    divider.setStroke()
    p.stroke()
  }
  for (raw, c) in streams {
    let data = Array(raw.suffix(40))
    if data.isEmpty { continue }
    let pts = data.enumerated().map { j, n in
      NSPoint(
        x: x + w * Double(j) / Double(max(1, data.count - 1)),
        y: y + h - 2 - (h - 4) * min(1, max(0, n / limit)))
    }
    if bars {
      let step = w / Double(data.count)
      for (j, p) in pts.enumerated() {
        box(x + Double(j) * step, p.y, max(1, step - 2), y + h - p.y, c, 1)
      }
    } else if pts.count == 1 {
      box(x, pts[0].y - 2, 5, 5, c, 2.5)
    } else {
      let area = NSBezierPath()
      area.move(to: NSPoint(x: x, y: y + h))
      pts.forEach { area.line(to: $0) }
      area.line(to: NSPoint(x: x + w, y: y + h))
      area.close()
      NSGraphicsContext.saveGraphicsState()
      area.addClip()
      NSGradient(starting: c.withAlphaComponent(0.36), ending: c.withAlphaComponent(0.02))!.draw(
        from: NSPoint(x: x, y: area.bounds.minY), to: NSPoint(x: x, y: y + h), options: [])
      NSGraphicsContext.restoreGraphicsState()
      shape(pts, c, 1.9)
    }
  }
}
func metricValue(_ n: String, _ unit: String, _ x: Double, _ y: Double, _ mini: Bool) {
  let w = label(n, x, y, 145, mini ? 23 : 35, ink, .medium)
  label(unit, x + w + 4, y + (mini ? 9 : 17), 64, mini ? 12 : 16, muted)
}
func sensorLabel(_ n: Double) -> String {
  let u = val("unit")
  return String(Int((u == 1 ? n * 1.8 + 32 : u == 2 ? n + 273.15 : n).rounded()))
    + ["°C", "°F", " K"][u]
}
func dial(_ n: Double, _ x: Double, _ y: Double) {
  func arc(_ f: Double, _ color: NSColor) {
    let points = (0...90).map { i -> NSPoint in
      let a = (155 + 230 * f * Double(i) / 90) * Double.pi / 180
      return NSPoint(x: x + 52 + 44 * cos(a), y: y + 52 + 44 * sin(a))
    }
    shape(points, color, 8)
  }
  arc(1, rgb(0x343e4f))
  arc(max(0, min(1, n / 100)), orange)
  label(sensorLabel(n), x, y + 34, 104, 23, ink, .semibold, .center)
}
class Board: NSView {
  override var isFlipped: Bool { true }
  var s = Sample(), theme = 0, mini = false, menuAction: (() -> Void)?
  var tips = [NSString]()
  var areas = [(NSRect, Int)](), hits = [(NSRect, () -> Void)](), drag: Int?, over: Int?,
    page = [Int: Int]()
  var accent: NSColor { palette[theme] }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override func rightMouseDown(with event: NSEvent) { menuAction?() }
  override func mouseDown(with event: NSEvent) {
    let p = convert(event.locationInWindow, from: nil)
    if let hit = hits.first(where: { $0.0.contains(p) }) {
      hit.1()
      return
    }
    if let a = areas.first(where: { $0.0.contains(p) && p.y < $0.0.minY + 39 }) {
      drag = a.1
      NSCursor.closedHand.set()
      return
    }
    window?.performDrag(with: event)
  }
  override func mouseDragged(with event: NSEvent) {
    guard drag != nil else { return }
    let p = convert(event.locationInWindow, from: nil)
    over = areas.first { $0.0.contains(p) }?.1
    needsDisplay = true
  }
  override func mouseUp(with event: NSEvent) {
    defer {
      drag = nil
      over = nil
      NSCursor.arrow.set()
      needsDisplay = true
    }
    guard let a = drag, let b = over, a != b else { return }
    var ids = order()
    if let i = ids.firstIndex(of: a), let j = ids.firstIndex(of: b) {
      ids.remove(at: i)
      ids.insert(a, at: j)
      defaults.set(ids, forKey: "order")
      controller.apply()
      controller.prefs.refresh()
    }
  }
  override func resetCursorRects() {
    super.resetCursorRects()
    for (r, _) in areas { addCursorRect(tileRect(r.minX, r.minY, r.width, 39), cursor: .openHand) }
    for (r, _) in hits { addCursorRect(r, cursor: .pointingHand) }
  }
  func button(_ r: NSRect, _ title: String, _ action: @escaping () -> Void) {
    tips.append(title as NSString)
    hits.append((r, action))
    addToolTip(r, owner: tips.last!, userData: nil)
  }
  func drawChrome(_ w: Double, _ h: Double, _ top: Double) {
    let cy = top / 2
    if !mini {
      for (idx, c) in [0xff605c, 0xffbd44, 0x30c94b].enumerated() {
        let x = 22 + Double(idx) * 20
        box(x, cy - 6, 12, 12, rgb(c), 6)
        button(
          tileRect(x - 3, cy - 9, 18, 18),
          ["Скрыть панель", "Свернуть в виджет", "Изменить масштаб"][idx]
        ) {
          if idx == 0 {
            controller.win.orderOut(nil)
          } else if idx == 1 {
            controller.switchPanel()
          } else {
            controller.resize()
          }
        }
      }
    }
    let start = mini ? 16.0 : 97.0
    let k = mini ? 0.8 : 1.0
    let logo = [(1, 5), (11, 23), (14, 23), (23, 5), (18, 5), (12, 17), (9, 12), (5, 12)].map {
      NSPoint(x: start + Double($0.0) * k, y: cy + Double($0.1 - 14) * k)
    }
    shape(logo, accent, 2 * k)
    box(start + 10 * k, cy - 9 * k, 3 * k, 3 * k, accent, 1.5)
    label(
      "Vicsap Studio", start + 31 * k, cy - (mini ? 9 : 11), 159, mini ? 14 : 17, ink, .semibold)
    glyph(mini ? "macwindow" : "rectangle.split.2x1", w - 154, cy - 9, 18, ink)
    label(mini ? "Панель" : "Виджет", w - 129, cy - 9, 63, 14, ink, .medium)
    button(tileRect(w - 166, cy - 17, 100, 34), "Переключить вид") { [weak self] in
      if self === controller.small { controller.showFull() } else { controller.switchPanel() }
    }
    box(w - 65, cy - 10, 1, 20, divider)
    glyph("slider.horizontal.3", w - 45, cy - 10, 20, ink)
    button(tileRect(w - 58, cy - 18, 46, 36), "Настройки") { controller.settings() }
    let y = h - (mini ? 18 : 23)
    box(23, y - 3.5, 7, 7, controller.paused ? orange : accent, 3.5)
    label(
      controller.paused ? "Пауза" : "Каждые " + String([2, 1, 5, 10][val("rate")]) + " с", 38,
      y - 8, 90, 12, muted)
    glyph(controller.paused ? "play.fill" : "pause.fill", 121, y - 5, 10, muted)
    button(tileRect(12, y - 15, 130, 30), controller.paused ? "Продолжить" : "Приостановить") {
      controller.pause()
    }
    if !mini && s.up.count > 1 {
      box(149, y - 8, 1, 16, divider)
      label("В работе  " + s.up[1].1, 164, y - 8, 197, 12, muted)
    }
    label(
      model + "  ·  " + String(Int(physical / 1_073_741_824)) + " ГБ", w - 226, y - 8, 204, 12,
      muted, .regular, .right)
  }
  override func draw(_ dirtyRect: NSRect) {
    let w = bounds.width
    let h = bounds.height
    let top = mini ? 50.0 : 68.0
    let r = mini ? 17.0 : 22.0
    let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: r, yRadius: r)
    NSGraphicsContext.saveGraphicsState()
    path.addClip()
    chrome.setFill()
    bounds.fill()
    hits = []
    areas = []
    removeAllToolTips()
    tips = []
    drawChrome(w, h, top)
    let list = active(mini)
    let c = columns(mini)
    let height = mini ? 132.0 : 204.0
    box(0, top, w, h - top - (mini ? 36 : 46), divider)
    for (i, id) in list.enumerated() {
      let cols = min(c, list.count - (i / c) * c)
      let width = w / Double(cols)
      let r = tileRect(Double(i % c) * width, top + Double(i / c) * height, width, height)
      areas.append((r, id))
      box(r.minX, r.minY + 1, width - 1, height - 1, over == id ? rgb(0x233349) : surface)
      NSGraphicsContext.saveGraphicsState()
      NSBezierPath(rect: r).addClip()
      module(id, r)
      NSGraphicsContext.restoreGraphicsState()
    }
    NSGraphicsContext.restoreGraphicsState()
    NSColor.white.withAlphaComponent(0.24).setStroke()
    path.lineWidth = 1
    path.stroke()
    window?.invalidateCursorRects(for: self)
  }
  func module(_ id: Int, _ r: NSRect) {
    let pad = mini ? 14.0 : 24.0
    let x = r.minX + pad
    let y = r.minY + (mini ? 15 : 21)
    let w = r.width - 2 * pad
    let color = id == 1 ? vio : id == 7 ? blue : id == 4 ? orange : accent
    glyph(symbols[id], x, y, mini ? 15 : 18, color)
    label(
      id == 4 ? "Температура" : names[id], x + (mini ? 21 : 27), y - 1, w - 20, mini ? 12 : 14, ink,
      .medium)
    func right(_ t: String, _ offset: Double = 0, _ c: NSColor = muted, _ z: Double = 12) {
      label(t, x, y + offset, w, z, c, .regular, .right)
    }
    func pair(_ a: String, _ b: String, _ offset: Double, _ z: Double = 13) {
      label(a, x, y + offset, w * 0.56, z, muted)
      right(b, offset, ink, z)
    }
    func hint(_ t: String) { if !mini { right(t, 1) } }
    func pagination(_ total: Int, _ capacity: Int) -> Int {
      let pages = max(1, (total + capacity - 1) / capacity)
      let current = (page[id] ?? 0) % pages
      if pages > 1 {
        right("\(current+1)/\(pages) ›", 0, color, mini ? 10 : 12)
        button(tileRect(x + w - 48, y - 5, 54, 24), "Следующая страница") { [weak self] in
          self?.page[id] = (current + 1) % pages
          self?.needsDisplay = true
        }
      }
      return current * capacity
    }
    let lineY = y + (mini ? 58 : 69)
    let gh = mini ? 39.0 : 67.0
    switch id {
    case 0:
      hint("\(ProcessInfo.processInfo.activeProcessorCount) ядер")
      metricValue(
        s.history.last.map { String(Int(($0 * 100).rounded())) } ?? "—", "%", x,
        y + (mini ? 23 : 28), mini)
      if !mini && s.times.count > 1 {
        right("За \(Int((s.times.last!-s.times.suffix(40).first!).rounded())) с", 47)
      }
      graph(x, lineY, w, gh, [(s.history, color)], 1, val("cpuStyle") == 1)
      if !mini && !s.history.isEmpty {
        label("Пользователь  " + decimal(s.user) + "%", x, y + 148, w * 0.61, 12, muted)
        right("Система  " + decimal(s.system) + "%", 148, ink)
      }
    case 1:
      hint("\(Int(physical/1_073_741_824)) ГБ")
      if val("memStyle") == 1 {
        let rows = Array(s.mem.prefix(mini ? 4 : 6))
        for (i, t) in rows.enumerated() {
          pair(
            ["Ядро", "Активно", "Неактивно", "Свободно", "Сжато", "Своп"][i], t.1,
            (mini ? 23 : 27) + Double(i) * (mini ? 19 : 23), mini ? 10 : 12)
        }
      } else {
        metricValue(
          s.ram.isEmpty ? "—" : decimal(s.memoryUsed / 1_073_741_824), "ГБ", x,
          y + (mini ? 23 : 28), mini)
        if !mini { right("\(Int((s.memoryUsed/physical*100).rounded()))% занято", 47) }
        graph(x, lineY, w, gh, [(s.ram, color)])
        if !mini {
          label(
            "Остаток ≈ " + size(max(0, physical - s.memoryUsed)), x, y + 148, w * 0.63, 12, muted)
          right("Своп  " + size(s.swap), 148, ink)
        }
      }
    case 7:
      hint(s.port.isEmpty ? "Нет сети" : s.port)
      let limit = max(1, max(s.incoming.max() ?? 0, s.outgoing.max() ?? 0) * 1.12)
      for (i, data) in [s.incoming, s.outgoing].enumerated() {
        if mini && i == 1 { continue }
        let left = x + Double(i) * w * 0.51
        let speed = data.last.map { size($0) } ?? "—"
        let a = speed.components(separatedBy: " ")
        glyph(
          i == 0 ? "arrow.down" : "arrow.up", left, y + (mini ? 28 : 42), mini ? 14 : 17,
          i == 0 ? blue : vio)
        let n = label(a[0], left + 19, y + (mini ? 23 : 32), 98, mini ? 19 : 24, ink, .medium)
        if a.count > 1 { label(a[1] + "/с", left + 22 + n, y + (mini ? 30 : 43), 59, 11, muted) }
      }
      graph(x, lineY, w, gh, [(s.incoming, blue), (s.outgoing, vio)], limit)
      if !mini && s.net.count >= 6 {
        label("Вход  " + s.net[4].1, x, y + 148, w * 0.54, 12, muted)
        right("Выход  " + s.net[5].1, 148, ink)
        if val("network") == 1 { right(s.net[1].1, 20, muted, 11) }
      }
    case 2:
      let disks = s.disks.filter { val($0.hidden) == 0 }
      let start = pagination(disks.count, 2)
      if disks.count <= 2 { hint("Томов: \(disks.count)") }
      if disks.isEmpty { label("Нет томов", x, y + 32, w, 12, muted) }
      for (i, d) in disks.dropFirst(start).prefix(2).enumerated() {
        let dy = y + (mini ? 26 : 40) + Double(i) * (mini ? 40 : 63)
        let show = val("icons") != 2
        let xx = show ? (mini ? 20.0 : 26.0) : 0
        if show {
          let j = val(d.key)
          if val("icons") == 0 && (hasPack || j == 4), let img = diskIcon(j, d.key) {
            drawImage(img, x, dy - 3, mini ? 18 : 24)
          } else {
            glyph(d.remote ? "network" : "externaldrive", x, dy, mini ? 14 : 18)
          }
        }
        let capacity =
          d.total > 0
          ? (mini
            ? "\(Int(100*(1-d.free/d.total)))%"
            : diskSize(d.total - d.free) + " / " + diskSize(d.total)) : "—"
        let cap = label(capacity, x, dy + 1, w, mini ? 10 : 12, muted, .regular, .right)
        label(d.name, x + xx, dy, w - xx - cap - 6, mini ? 11 : 13, ink, .medium)
        bar(
          x, dy + (mini ? 21 : 29), w, mini ? 4 : 6, d.total > 0 ? 1 - d.free / d.total : 0, color)
      }
    case 4:
      let ids = [0, 4, 6, 1, 2, 3, 5, 7].filter {
        $0 < s.temps.count && val("temp." + s.temps[$0].0) == 0 && s.degrees[$0] != nil
      }
      let start = pagination(ids.count, 3)
      if ids.count <= 3 { hint("Датчики") }
      if ids.isEmpty {
        label("Нет датчиков", x, y + 27, w, 12, muted)
      } else {
        if !mini { dial(s.degrees[ids[start]]!, x, y + 30) }
        let left = mini ? 0.0 : w * 0.47
        for (i, j) in ids.dropFirst(start).prefix(3).enumerated() {
          let offset = (mini ? 26.0 : 37.0) + Double(i) * (mini ? 23 : 26)
          label(
            ["CPU", "CPU макс.", "P-ядра", "E-ядра", "GPU", "У памяти", "SSD", "Wi-Fi"][j],
            x + left, y + offset, w - left - 52, mini ? 11 : 13, muted)
          right(sensorLabel(s.degrees[j]!), offset, ink, mini ? 11 : 13)
        }
      }
      if !mini, let f = s.fans.first(where: { val("fan." + $0.0) == 0 }) {
        box(x, y + 128, w, 1, divider)
        glyph("fanblades", x, y + 141, 16)
        label(f.0 == "Fan 1" ? "Вентилятор" : f.0, x + 23, y + 141, 145, 12, muted)
        right(f.1.replacingOccurrences(of: "rpm", with: "об/мин"), 141, ink)
      }
    case 5:
      hint(s.byMemory ? "Память" : "CPU")
      let rows = s.proc.prefix(min(mini ? 3 : 5, 5 - val("count")))
      if rows.isEmpty { label("Нет данных", x, y + 33, w, 12, muted) }
      for (i, t) in rows.enumerated() {
        let dy = y + (mini ? 25 : 32) + Double(i) * (mini ? 24 : 27)
        if !mini {
          let key = t.0.lowercased()
          let symbol =
            key.contains("window")
            ? "macwindow"
            : key.contains("webkit") || key.contains("safari")
              ? "safari"
              : key.contains("vm")
                ? "desktopcomputer"
                : key.contains("audio") || key.contains("music")
                  ? "music.note"
                  : key.contains("code")
                    ? "chevron.left.forwardslash.chevron.right"
                    : key.contains("monitor") || key.contains("vicsap")
                      ? "waveform.path.ecg" : "gearshape"
          glyph(symbol, x, dy, 16)
        }
        let space = mini ? (s.byMemory ? 65.0 : 49.0) : 156.0
        label(t.0, x + (mini ? 0 : 23), dy, w - space, mini ? 11 : 13, ink)
        right(t.1.replacingOccurrences(of: ".", with: ","), dy - y, ink, mini ? 10 : 12)
        if !mini {
          bar(
            x + w - 126, dy + 7, 49, 4, s.processLevels[i] / max(1, s.processLevels.first ?? 1),
            i == 0 ? accent : muted)
        }
      }
    case 6:
      let fans = s.fans.filter { val("fan." + $0.0) == 0 }
      let offset = pagination(fans.count, mini ? 3 : 5)
      if fans.isEmpty { label("Нет данных", x, y + 32, w, 12, muted) }
      for (i, f) in fans.dropFirst(offset).prefix(mini ? 3 : 5).enumerated() {
        let title =
          [
            "Fan 1": "Текущая", "Fan 2": "Второй", "Min": "Минимум", "Max": "Максимум",
            "Target": "Целевая",
          ][f.0] ?? f.0
        pair(
          title, f.1.replacingOccurrences(of: "rpm", with: mini ? "" : "об/мин"),
          (mini ? 24.0 : 34.0) + Double(i) * (mini ? 23 : 27), mini ? 11 : 13)
      }
    case 3:
      if s.up.count > 5 {
        if mini {
          label(s.up[1].1, x, y + 29, w, 16, ink, .medium)
          label(s.up[5].1, x, y + 65, w, 11, muted)
        } else {
          label(s.up[1].1, x, y + 31, w, 29, ink, .medium)
          pair("Процессы", s.up[3].1, 94)
          pair("Загрузка 1/5/15 мин", s.up[5].1, 129, 12)
        }
      }
    default:
      if let power = s.battery.first {
        label(power.1.isEmpty ? power.0 : power.1, x, y + 28, w, mini ? 16 : 25)
        if s.battery.count > 1 { label(s.battery[1].1, x, y + 69, w, 12, muted) }
      }
    }
  }
}
