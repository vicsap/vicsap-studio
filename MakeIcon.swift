import Cocoa

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
for size in [16, 32, 128, 256, 512] {
  for factor in [1, 2] {
    let n = size * factor
    let image = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8, samplesPerPixel: 4,
      hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
    let t = NSAffineTransform()
    t.scale(by: CGFloat(n) / 100)
    t.concat()
    let bg = NSBezierPath(
      roundedRect: NSRect(x: 6, y: 6, width: 88, height: 88), xRadius: 21, yRadius: 21)
    NSGradient(
      starting: NSColor(srgbRed: 0.06, green: 0.09, blue: 0.16, alpha: 1),
      ending: NSColor(srgbRed: 0.18, green: 0.27, blue: 0.35, alpha: 1))!.draw(in: bg, angle: 65)
    NSColor.white.withAlphaComponent(0.28).setStroke()
    bg.lineWidth = 0.6
    bg.stroke()
    let p = NSBezierPath()
    p.move(to: NSPoint(x: 20, y: 72))
    for (x, y) in [(46, 26), (55, 26), (81, 72), (68, 72), (50, 41), (43, 53), (31, 53)] {
      p.line(to: NSPoint(x: x, y: y))
    }
    p.lineWidth = 5
    p.lineJoinStyle = .round
    p.lineCapStyle = .round
    NSColor(srgbRed: 0.38, green: 0.94, blue: 0.79, alpha: 1).setStroke()
    p.stroke()
    NSColor.white.setFill()
    NSBezierPath(ovalIn: NSRect(x: 45, y: 65, width: 9, height: 9)).fill()
    NSGraphicsContext.current = nil
    let name = "icon_\(size)x\(size)" + (factor == 2 ? "@2x" : "") + ".png"
    try image.representation(using: .png, properties: [:])!.write(
      to: folder.appendingPathComponent(name))
  }
}
func block(_ type: String, _ data: Data) -> Data {
  var length = UInt32(data.count + 8).bigEndian
  return Data(type.utf8) + Data(bytes: &length, count: 4) + data
}
var icons = Data()
for (i, type) in ["icp4", "ic11", "icp5", "ic12", "ic07", "ic13", "ic08", "ic14", "ic09", "ic10"]
  .enumerated()
{
  let n = [16, 32, 128, 256, 512][i / 2]
  let file = "icon_\(n)x\(n)" + (i % 2 == 1 ? "@2x" : "") + ".png"
  icons.append(block(type, try Data(contentsOf: folder.appendingPathComponent(file))))
}
try block("icns", icons).write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
