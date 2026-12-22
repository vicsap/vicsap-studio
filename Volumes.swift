import CryptoKit
import Foundation

struct Volume {
  let name: String, total: Double, free: Double, id: String, remote: Bool
  var key: String { "icon.v2." + id }
  var hidden: String { "disk.v2." + id }
}

func volumeList() -> [Volume] {
  var list: UnsafeMutablePointer<statfs>?
  let count = getmntinfo(&list, MNT_NOWAIT)
  guard let list = list, count > 0 else { return [] }
  var found = [Volume]()
  for i in 0..<Int(count) {
    var entry = list[i]
    let path = withUnsafeBytes(of: &entry.f_mntonname) {
      String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self)
    }
    let remote = entry.f_flags & UInt32(MNT_LOCAL) == 0
    if entry.f_flags & UInt32(MNT_DONTBROWSE) != 0 && path != "/" { continue }
    guard
      path == "/" || path.hasPrefix("/Volumes/")
        || (remote && entry.f_fstypename.0 != 0 && path.hasPrefix("/Users/"))
    else { continue }
    let url = URL(fileURLWithPath: path, isDirectory: true)
    let details =
      remote
      ? nil
      : try? url.resourceValues(forKeys: [
        .volumeUUIDStringKey, .volumeNameKey, .volumeTotalCapacityKey, .volumeAvailableCapacityKey,
      ])
    let name = details?.volumeName ?? url.lastPathComponent
    let source = withUnsafeBytes(of: &entry.f_mntfromname) {
      String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self)
    }
    let share = String(source.split(separator: "@").last ?? "").lowercased()
    let identity = remote ? "net:" + share : "local:" + (details?.volumeUUIDString ?? name)
    let id = SHA256.hash(data: Data(identity.utf8)).map { String(format: "%02x", $0) }.joined()
    let total =
      details?.volumeTotalCapacity.map(Double.init) ?? Double(entry.f_blocks)
      * Double(entry.f_bsize)
    let free =
      details?.volumeAvailableCapacity.map(Double.init) ?? Double(entry.f_bavail)
      * Double(entry.f_bsize)
    found.append(
      Volume(name: name, total: total, free: min(total, max(0, free)), id: id, remote: remote))
  }
  return found
}

// Preserve explicit choices, including custom images from name-based settings.
func assignIcons(_ volumes: [Volume], _ store: UserDefaults) {
  var used = Set<Int>()
  for d in volumes {
    if store.object(forKey: d.key) == nil {
      for (old, new) in [
        ("icon." + d.name, d.key), ("image.icon." + d.name, "image." + d.key),
        ("disk." + d.name, d.hidden),
      ] {
        if let v = store.object(forKey: old) { store.set(v, forKey: new) }
      }
    }
    if store.object(forKey: d.key) != nil { used.insert(store.integer(forKey: d.key)) }
  }
  var cursor = store.integer(forKey: "nextCharacter") % portraits.count
  for d in volumes where store.object(forKey: d.key) == nil {
    for _ in portraits.indices {
      if !used.contains(defaultIcon(cursor)) { break }
      cursor = (cursor + 1) % portraits.count
    }
    let index = defaultIcon(cursor)
    store.set(index, forKey: d.key)
    used.insert(index)
    cursor = (cursor + 1) % portraits.count
    store.set(cursor, forKey: "nextCharacter")
  }
}
