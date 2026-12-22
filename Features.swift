import Cocoa

func output(_ path: String, _ args: [String]) -> Data? {
  let p = Process()
  let pipe = Pipe()
  p.executableURL = URL(fileURLWithPath: path)
  p.arguments = args
  p.standardOutput = pipe
  p.standardError = FileHandle.nullDevice
  p.standardInput = FileHandle.nullDevice
  do { try p.run() } catch { return nil }
  let data = pipe.fileHandleForReading.readDataToEndOfFile()
  p.waitUntilExit()
  return p.terminationStatus == 0 ? data : nil
}
func diskInfo(_ args: [String]) -> [String: Any]? {
  guard let data = output("/usr/sbin/diskutil", args) else { return nil }
  return try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
}
func smartReport() -> String {
  let all =
    diskInfo(["list", "-plist", "physical"])?["AllDisksAndPartitions"] as? [[String: Any]] ?? []
  let results = all.compactMap { item -> String? in
    guard let id = item["DeviceIdentifier"] as? String, let d = diskInfo(["info", "-plist", id])
    else { return nil }
    let status = d["SMARTStatus"] as? String ?? "Unsupported"
    return id + " "
      + ([
        "Verified": "в норме", "Failing": "сбой", "Unsupported": "недоступно",
        "Not Supported": "недоступно",
      ][status] ?? status)
  }
  return results.isEmpty ? "SMART недоступен" : results.joined(separator: " · ")
}
var repo: String { defaults.string(forKey: "releaseRepo") ?? "" }
extension Preferences {
  @objc func configureRepo() {
    let a = NSAlert()
    a.messageText = "Источник обновлений"
    a.informativeText =
      "Репозиторий GitHub для сборок Studio в формате владелец/проект. Пустое поле отключает проверку."
    let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 26))
    input.stringValue = repo
    a.accessoryView = input
    a.addButton(withTitle: "Сохранить")
    a.addButton(withTitle: "Отмена")
    guard a.runModal() == .alertFirstButtonReturn else { return }
    let path = input.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
    guard
      path.isEmpty
        || path.range(
          of: "^[A-Za-z0-9][A-Za-z0-9_.-]*/[A-Za-z0-9][A-Za-z0-9_.-]*$", options: .regularExpression
        ) != nil
    else {
      message("Неверный адрес", "Используйте формат владелец/проект.", false)
      return
    }
    defaults.set(path, forKey: "releaseRepo")
    defaults.removeObject(forKey: "lastCheck")
    refresh()
  }
}
func latestVersion() -> String? {
  for path in ["/opt/homebrew/bin/gh", "/usr/local/bin/gh"]
  where FileManager.default.isExecutableFile(atPath: path) {
    if let data = output(path, ["api", "repos/" + repo + "/releases/latest", "--jq", ".tag_name"]) {
      let tag = String(decoding: data, as: UTF8.self).trimmingCharacters(
        in: .whitespacesAndNewlines)
      if tag.range(of: "^v?[0-9]+[.][0-9]+[.][0-9]+$", options: .regularExpression) != nil {
        return tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
      }
    }
  }
  return nil
}
func widgetProcess(_ name: String) -> Bool {
  let lower = name.lowercased()
  return lower.contains("widget") || lower == "dashboardclient" || lower == "dashboard"
}
func totalBytes(_ value: Double, _ id: String, _ index: Int) -> Double {
  let key = "traffic.\(id).\(index)"
  let base = defaults.double(forKey: key)
  if base > value {
    defaults.removeObject(forKey: key)
    return value
  }
  return value - base
}
extension Preferences {
  func action(_ title: String, _ sel: Selector, _ x: CGFloat = 8, _ width: CGFloat = 375) {
    let b = NSButton(title: title, target: self, action: sel)
    b.frame = NSRect(x: x, y: y - 3, width: width, height: 29)
    list.addSubview(b)
  }
  @objc func resetTraffic() {
    let s = controller.board.s
    guard !s.port.isEmpty else {
      NSSound.beep()
      return
    }
    for i in 0...1 { defaults.set(s.bytes[i], forKey: "traffic.\(s.port).\(i)") }
    controller.board.s.net = Array(s.net.prefix(4)) + [("Total In", "0 Б"), ("Total Out", "0 Б")]
    controller.small.s.net = controller.board.s.net
    changed?()
  }
  @objc func smartNow() { runSMART(true) }
  @objc func updateNow() { runUpdate(true) }
  @objc func choosePort(_ sender: NSPopUpButton) {
    defaults.set(
      sender.indexOfSelectedItem == 0 ? "" : sender.titleOfSelectedItem ?? "", forKey: "port")
    changed?()
  }
  func runSMART(_ manual: Bool) {
    guard !scanning else { return }
    scanning = true
    smartDate = Date()
    smartLabel.stringValue = "Идёт проверка…"
    DispatchQueue.global(qos: .utility).async {
      let report = smartReport()
      DispatchQueue.main.async { [self] in
        scanning = false
        smartLabel.stringValue = Date().formatted(date: .omitted, time: .shortened) + " · " + report
        smartLabel.toolTip = report
        if manual && report.count > 42 { message("SMART", report, false) }
      }
    }
  }
  func message(_ title: String, _ body: String, _ link: Bool) {
    let a = NSAlert()
    a.messageText = title
    a.informativeText = body
    if link {
      a.addButton(withTitle: "Открыть релизы")
      a.addButton(withTitle: "Закрыть")
    }
    if a.runModal() == .alertFirstButtonReturn && link {
      NSWorkspace.shared.open(URL(string: "https://github.com/" + repo + "/releases/latest")!)
    }
  }
  func runUpdate(_ manual: Bool) {
    guard !repo.isEmpty else {
      if manual { configureRepo() }
      return
    }
    guard !checking else { return }
    checking = true
    defaults.set(Date(), forKey: "lastCheck")
    DispatchQueue.global(qos: .utility).async {
      let tag = latestVersion()
      DispatchQueue.main.async { [self] in
        checking = false
        guard let tag = tag else {
          if manual {
            message(
              "Проверка недоступна",
              "Нужны GitHub CLI, вход в аккаунт и доступ к релизам " + repo + ".", true)
          }
          return
        }
        let current = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
        let newer = tag.compare(current, options: .numeric) == .orderedDescending
        if manual || newer {
          message(
            newer ? "Вышла версия " + tag : "Установлена актуальная версия",
            "Установлена " + current + " · GitHub " + tag, true)
        }
      }
    }
  }
  func periodic() {
    let delay = [0, 5, 15, 60][val("smart")]
    if delay > 0 && Date().timeIntervalSince(smartDate) > Double(delay * 60) { runSMART(false) }
    if !repo.isEmpty && val("updates") == 1
      && Date().timeIntervalSince(defaults.object(forKey: "lastCheck") as? Date ?? .distantPast)
        > 86400
    {
      runUpdate(false)
    }
  }
}
