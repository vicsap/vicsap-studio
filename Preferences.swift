import Cocoa
import UniformTypeIdentifiers

func customIcon(_ key: String) -> NSImage? {
  guard let data = defaults.data(forKey: "image." + key) else { return nil }
  return NSImage(data: data)
}
let colors = ["Мята", "Лазурь", "Персик", "Сирень", "Коралл", "Лайм", "Роза", "Янтарь", "Серебро"]
let modules = [
  "CPU", "MEMORY", "DISKS", "UPTIME", "TEMPS", "PROCESSES", "FANS", "NETWORK", "BATTERY",
]
let widths: [Double] = [112, 166, 244, 144, 148, 210, 158, 186, 148]
let names = [
  "Процессор", "Память", "Диски", "Время работы", "Температуры", "Процессы", "Вентиляторы", "Сеть",
  "Батарея",
]

func val(_ k: String) -> Int { defaults.integer(forKey: k) }
func order() -> [Int] { defaults.array(forKey: "order") as? [Int] ?? Array(modules.indices) }
func active(_ mini: Bool) -> [Int] {
  let list = order().filter { val((mini ? "mini" : "full") + String($0)) == 0 }
  return list.isEmpty ? [0] : list
}
func columns(_ mini: Bool) -> Int {
  min(active(mini).count, val(mini ? "miniStyle" : "style") == 1 ? (mini ? 1 : 2) : 3)
}
func dimensions(_ mini: Bool) -> NSSize {
  let c = columns(mini)
  let n = (active(mini).count + c - 1) / c
  return NSSize(
    width: max(mini ? 355 : 565, CGFloat(c) * (mini ? 168 : 340)),
    height: (mini ? 86 : 114) + CGFloat(n) * (mini ? 132 : 204))
}
class Preferences: NSObject {
  let panel = NSPanel(
    contentRect: NSRect(x: 0, y: 0, width: 440, height: 680),
    styleMask: [.titled, .closable, .utilityWindow], backing: .buffered, defer: false)
  let tabs = NSSegmentedControl(
    labels: ["Вид", "Модули", "Данные"], trackingMode: .selectOne, target: nil, action: nil)
  let list = NSView()
  var changed: (() -> Void)?
  var data = Sample()
  var scanning = false, checking = false, smartDate = Date.distantPast
  let smartLabel = NSTextField(labelWithString: "Статус ещё не запрашивался")
  var y = 0.0
  override init() {
    super.init()
    panel.title = "Vicsap Studio   ·   Настройки"
    panel.isReleasedWhenClosed = false
    panel.appearance = NSAppearance(named: .darkAqua)
    panel.hidesOnDeactivate = false
    panel.level = .floating
    panel.backgroundColor = rgb(0x171e2b)
    tabs.frame = NSRect(x: 18, y: 630, width: 404, height: 32)
    tabs.selectedSegment = 0
    tabs.target = self
    tabs.action = #selector(refresh)
    let scroll = NSScrollView(frame: NSRect(x: 14, y: 55, width: 412, height: 564))
    scroll.drawsBackground = false
    scroll.hasVerticalScroller = true
    scroll.documentView = list
    let done = NSButton(
      title: "Готово", target: panel, action: #selector(NSWindow.performClose(_:)))
    done.frame = NSRect(x: 315, y: 11, width: 110, height: 32)
    done.keyEquivalent = "\r"
    for v in [tabs, scroll, done] { panel.contentView?.addSubview(v) }
    panel.center()
  }
  func show(_ s: Sample) {
    data = s
    refresh()
    NSApp.activate(ignoringOtherApps: true)
    panel.makeKeyAndOrderFront(nil)
  }
  func text(_ title: String, _ x: Double = 8, _ width: Double = 188, _ bold: Bool = false) {
    let t = NSTextField(labelWithString: title)
    t.frame = NSRect(x: x, y: y, width: width, height: 22)
    t.font = .systemFont(ofSize: 13, weight: bold ? .bold : .regular)
    t.textColor = bold ? palette[val("theme")] : .white
    list.addSubview(t)
  }
  func choice(
    _ label: String, _ key: String, _ items: [String], _ x: Double = 194, _ w: Double = 194
  ) {
    text(label)
    let b = NSPopUpButton(frame: NSRect(x: x, y: y - 2, width: w, height: 28))
    b.addItems(withTitles: items)
    b.selectItem(at: min(val(key), items.count - 1))
    b.identifier = NSUserInterfaceItemIdentifier(key)
    b.target = self
    b.action = #selector(change(_:))
    list.addSubview(b)
    y -= 32
  }
  func heading(_ title: String) {
    text(title, 8, 388, true)
    y -= 28
  }
  @objc func change(_ sender: NSPopUpButton) {
    let key = sender.identifier!.rawValue
    let selected =
      key.hasPrefix("icon.") && !hasPack
      ? (sender.indexOfSelectedItem == 1 ? 4 : 0) : sender.indexOfSelectedItem
    if key.hasPrefix("icon.") && selected == 4 {
      let picker = NSOpenPanel()
      picker.allowedContentTypes = [.image]
      picker.canChooseDirectories = false
      guard picker.runModal() == .OK, let url = picker.url,
        let source = CGImageSourceCreateWithURL(url as CFURL, nil),
        let thumb = CGImageSourceCreateThumbnailAtIndex(
          source, 0,
          [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 128,
            kCGImageSourceCreateThumbnailWithTransform: true,
          ] as CFDictionary),
        let png = NSBitmapImageRep(cgImage: thumb).representation(using: .png, properties: [:])
      else {
        sender.selectItem(at: hasPack ? val(key) : (val(key) == 4 ? 1 : 0))
        return
      }
      defaults.set(png, forKey: "image." + key)
      sender.item(at: hasPack ? 4 : 1)?.image = customIcon(key)
      sender.item(at: hasPack ? 4 : 1)?.image?.size = NSSize(width: 20, height: 20)
    }
    defaults.set(selected, forKey: key)
    changed?()
    if key == "theme" { refresh() }
    if key == "smart" && selected > 0 { runSMART(false) }
  }
  @objc func tick(_ b: NSButton) {
    let k = b.identifier!.rawValue
    defaults.set(b.state == .on ? 0 : 1, forKey: k)
    if (k.hasPrefix("mini") || k.hasPrefix("full"))
      && modules.indices.allSatisfy({ val(String(k.prefix(4)) + String($0)) == 1 })
    {
      defaults.set(0, forKey: k)
      b.state = .on
      NSSound.beep()
    }
    changed?()
  }
  func check(_ k: String, _ x: Double, _ title: String = "") {
    let b = NSButton(checkboxWithTitle: title, target: self, action: #selector(tick(_:)))
    b.identifier = NSUserInterfaceItemIdentifier(k)
    b.frame = NSRect(x: x, y: y, width: title.isEmpty ? 24 : 180, height: 23)
    b.state = val(k) == 0 ? .on : .off
    list.addSubview(b)
  }
  @objc func move(_ b: NSButton) {
    var ids = order()
    ids.swapAt(b.tag, b.tag - 1)
    defaults.set(ids, forKey: "order")
    refresh()
    changed?()
  }
  @objc func refresh() {
    list.subviews.forEach { $0.removeFromSuperview() }
    y = 0
    let tab = tabs.selectedSegment
    if tab == 0 {
      heading("ОСНОВНЫЕ")
      choice("Температура", "unit", ["Цельсий", "Фаренгейт", "Кельвин"])
      choice("Сортировка процессов", "sort", ["Загрузка CPU", "Память (RSS)"])
      choice("Основная панель", "style", ["Горизонтально", "Вертикально"])
      choice("Живой виджет", "miniStyle", ["Горизонтально", "Вертикально"])
      choice("Цвет", "theme", colors)
      choice("Обновлять каждые", "rate", ["2 секунды", "1 секунду", "5 секунд", "10 секунд"])
      choice("Значки дисков", "icons", ["По дискам", "Системные", "Скрыть"])
      choice("Размер виджета", "zoom", ["100%", "75%", "125%", "150%"])
      heading("СОСТОЯНИЕ ДИСКОВ")
      choice("Таймер SMART", "smart", ["Выкл.", "5 минут", "15 минут", "60 минут"])
      action("Проверить SMART сейчас", #selector(smartNow))
      y -= 32
      smartLabel.frame = NSRect(x: 8, y: y, width: 373, height: 22)
      smartLabel.lineBreakMode = .byTruncatingTail
      list.addSubview(smartLabel)
      y -= 32
      heading("ОБНОВЛЕНИЯ   ·   GITHUB")
      choice("Проверка релизов", "updates", ["Выкл.", "Ежедневно"])
      action("Проверить обновления", #selector(updateNow))
      y -= 32
      action(repo.isEmpty ? "Выбрать репозиторий…" : repo, #selector(configureRepo))
      y -= 32
    } else if tab == 1 {
      text("МОДУЛЬ", 8, 110, true)
      text("Панель", 146, 70, true)
      text("Виджет", 232, 70, true)
      text("Вверх", 323, 64, true)
      y -= 29
      for (j, i) in order().enumerated() {
        text(names[i], 8, 137)
        check("full" + String(i), 158)
        check("mini" + String(i), 249)
        if j > 0 {
          let b = NSButton(title: "↑", target: self, action: #selector(move(_:)))
          b.tag = j
          b.frame = NSRect(x: 320, y: y - 2, width: 46, height: 26)
          list.addSubview(b)
        }
        y -= 30
      }
      choice("CPU", "cpuStyle", ["График", "Полосы"])
      choice("Память", "memStyle", ["Простой вид", "Подробно"])
      text("Меняйте порядок перетаскиванием заголовков.", 8, 385)
    } else {
      heading("ДИСКИ   ·   ПОКАЗАТЬ И ВЫБРАТЬ ЗНАЧОК")
      for d in data.disks {
        let k = d.key

        choice("", k, hasPack ? iconNames : ["Системный", "Своя картинка…"])
        check(d.hidden, 8, (d.remote ? "↔ " : "") + d.name)
        if let b = list.subviews.compactMap({ $0 as? NSPopUpButton }).last {
          if !hasPack { b.selectItem(at: val(k) == 4 ? 1 : 0) }
          for j in 0..<b.numberOfItems {
            let image = diskIcon(!hasPack && j == 1 ? 4 : j, k)?.copy() as? NSImage
            image?.size = NSSize(width: 20, height: 20)
            b.item(at: j)?.image = image
          }
        }
        y += 32
        list.subviews.last?.frame.origin.y = y
        y -= 32
      }
      heading("ТЕМПЕРАТУРЫ")
      for (j, t) in data.temps.enumerated() {
        check("temp." + t.0, 8 + Double(j % 2) * 190, t.0)
        if j % 2 == 1 { y -= 25 }
      }
      heading("ВЕНТИЛЯТОРЫ")
      for (j, f) in data.fans.enumerated() {
        check(
          "fan." + f.0, 8 + Double(j % 2) * 190,
          [
            "Fan 1": "Текущая скорость", "Min": "Минимальная", "Max": "Максимальная",
            "Target": "Целевая", "Fan 2": "Второй вентилятор",
          ][f.0] ?? f.0)
        if j % 2 == 1 { y -= 25 }
      }
      if data.fans.count % 2 == 1 { y -= 25 }
      heading("СЕТЬ")
      text("Интерфейс")
      let ports = NSPopUpButton(frame: NSRect(x: 194, y: y - 2, width: 194, height: 28))
      let chosen = defaults.string(forKey: "port") ?? ""
      ports.addItems(withTitles: ["Авто"] + data.ports)
      if !chosen.isEmpty {
        if !data.ports.contains(chosen) { ports.addItem(withTitle: chosen) }
        ports.selectItem(withTitle: chosen)
      }
      ports.target = self
      ports.action = #selector(choosePort(_:))
      list.addSubview(ports)
      y -= 32
      action("Сбросить трафик активного интерфейса", #selector(resetTraffic))
      y -= 32
      choice("Сеть", "network", ["Только трафик", "Адрес и трафик"])
      heading("ПРОЦЕССЫ")
      choice("Виджеты", "widgetFilter", ["Показывать", "Исключить"])
      choice("Число процессов", "count", ["5", "4", "3", "2", "1"])
    }
    let height = max(564, 38 - y)
    list.frame = NSRect(x: 0, y: 0, width: 392, height: height)
    for v in list.subviews { v.frame.origin.y += height - 33 }
    list.scroll(NSPoint(x: 0, y: height - 564))
  }
}
