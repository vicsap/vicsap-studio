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
let officialRepo = "vicsap/vicsap-studio"
var repo: String { defaults.string(forKey: "releaseRepo") ?? officialRepo }
extension Preferences {
  @objc func configureRepo() {
    let a = NSAlert()
    a.messageText = "Источник обновлений"
    a.informativeText =
      "Публичный GitHub-репозиторий в формате владелец/проект. Официальный источник — vicsap/vicsap-studio. Пустое поле отключает проверку."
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
struct PublishedRelease: Decodable {
  struct Asset: Decodable { let name: String }
  let tag_name: String
  let assets: [Asset]
  let draft: Bool
  let prerelease: Bool
  var version: String? {
    guard !draft && !prerelease,
      tag_name.range(of: "^v?[0-9]+[.][0-9]+[.][0-9]+$", options: .regularExpression) != nil
    else { return nil }
    return tag_name.hasPrefix("v") ? String(tag_name.dropFirst()) : tag_name
  }
  func download(_ source: String) -> URL? {
    guard
      let file = assets.first(where: {
        $0.name.range(of: "^Vicsap-Studio-[0-9.]+[.]zip$", options: .regularExpression) != nil
      }), version != nil
    else { return nil }
    return URL(
      string: "https://github.com/" + source + "/releases/download/" + tag_name + "/" + file.name)
  }
}
func latestRelease(_ source: String, completion: @escaping (PublishedRelease?) -> Void) {
  guard let url = URL(string: "https://api.github.com/repos/" + source + "/releases/latest") else {
    completion(nil)
    return
  }
  var request = URLRequest(
    url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
  request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
  request.setValue("Vicsap-Studio", forHTTPHeaderField: "User-Agent")
  let session = URLSession(configuration: .ephemeral)
  session.dataTask(with: request) { data, response, _ in
    guard (response as? HTTPURLResponse)?.statusCode == 200, let data = data,
      let release = try? JSONDecoder().decode(PublishedRelease.self, from: data),
      release.version != nil
    else {
      completion(nil)
      return
    }
    completion(release)
  }.resume()
  session.finishTasksAndInvalidate()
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
    let source = repo
    defaults.set(Date(), forKey: "lastCheck")
    latestRelease(source) { release in
      DispatchQueue.main.async { [self] in
        checking = false
        guard source == repo else { return }
        guard let release = release, let tag = release.version else {
          if manual {
            message(
              "Не удалось проверить обновления",
              "Проверьте интернет и доступность релизов " + source + ".", true)
          }
          return
        }
        let current = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
        let newer = tag.compare(current, options: .numeric) == .orderedDescending
        guard newer || manual else { return }
        let a = NSAlert()
        a.messageText = newer ? "Доступна Vicsap Studio " + tag : "Обновлений нет"
        a.informativeText = "Установлена " + current + " · GitHub " + tag + "\n" + source
        let file = release.download(source)
        if newer && file != nil {
          a.addButton(withTitle: "Скачать ZIP")
          a.informativeText += "\nРаспакуйте архив, завершите Studio и замените приложение."
        }
        a.addButton(withTitle: "Открыть релиз")
        a.addButton(withTitle: "Закрыть")
        NSApp.activate(ignoringOtherApps: true)
        let selected =
          a.runModal().rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
        if newer, let file = file, selected == 0 {
          NSWorkspace.shared.open(file)
        } else if selected == (newer && file != nil ? 1 : 0),
          let url = URL(
            string: "https://github.com/" + source + "/releases/tag/" + release.tag_name)
        {
          NSWorkspace.shared.open(url)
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
