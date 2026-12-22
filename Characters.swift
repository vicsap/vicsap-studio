import Cocoa

private let directory =
  CommandLine.arguments.contains("--no-pack")
  ? URL(fileURLWithPath: "/dev/null")
  : FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    .appendingPathComponent("Vicsap Studio/Icons")
private let slots = (0..<9).map { directory.appendingPathComponent("icon-\($0).icns") }
let hasPack = FileManager.default.fileExists(atPath: slots[0].path)
let portraits: [NSImage?] = slots.map {
  NSImage(contentsOf: $0)
    ?? NSImage(systemSymbolName: "externaldrive.fill", accessibilityDescription: nil)
}
let iconNames: [String] = {
  var names =
    (try? String(contentsOf: directory.appendingPathComponent("names.txt"), encoding: .utf8))?
    .components(separatedBy: "\n") ?? []
  if names.count < 9 { names = (1...9).map { "Значок \($0)" } }
  names = Array(names.prefix(9))
  names.insert("Своя картинка…", at: 4)
  return names
}()
func defaultIcon(_ position: Int) -> Int {
  let i = position % portraits.count
  return i < 4 ? i : i + 1
}
func diskIcon(_ index: Int, _ key: String) -> NSImage? {
  if index == 4 { return customIcon(key) }
  let i = index < 4 ? index : index - 1
  return portraits.indices.contains(i) ? portraits[i] : portraits.first ?? nil
}
let driveSymbols: [NSImage?] = ["externaldrive.fill", "network"].map { name in
  guard let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil) else {
    return nil
  }
  let result = NSImage(size: NSSize(width: 32, height: 32), flipped: false) { rect in
    let height = 32 * symbol.size.height / symbol.size.width
    symbol.draw(in: NSRect(x: 0, y: (32 - height) / 2, width: 32, height: height))
    NSColor(white: 0.88, alpha: 1).setFill()
    rect.fill(using: .sourceAtop)
    return true
  }
  result.isTemplate = false
  return result
}
