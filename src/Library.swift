import AppKit
import SQLite3
import SwiftUI

struct Prefs: Codable, Equatable {
  var full = false, scroll = false, hideNames = false, hideDock = false, glass = true,
    wallpaper = true, blur = true
  var cols = 7, rows = 5, sort = 0, reverse = false, showHidden = false, closeEmpty = true,
    screen = 0, reset = 5
  var status = 0, dock = false, dockMenu = 0, icon = 0, multi = 0, uninstall = 1, corner = 0
  var f4 = false, pinch = 0, code = -1, mods = 0, shortcut = "", roots = [String]()
  var transparency: Double?
  var clarity: Double { min(1, max(0, (transparency ?? 65) / 100)) }
  var capacity: Int { cols * rows }
}
struct Layout: Codable, Equatable {
  var order = [String](), groups = [String: [String]](), names = [String: String](),
    hidden = Set<String>()
  var all: [String] { order.flatMap { groups[$0] ?? [$0] }.filter { !$0.isEmpty } }
  mutating func clean() {
    for (key, value) in groups where value.isEmpty {
      groups[key] = nil
      names[key] = nil
      order.removeAll { $0 == key }
    }
    while order.last == "" { order.removeLast() }
  }
  mutating func remove(_ ids: Set<String>) {
    order.removeAll { ids.contains($0) }
    for k in groups.keys { groups[k]?.removeAll { ids.contains($0) } }
  }
  mutating func combine(_ ids: [String], title: String, at: Int? = nil) {
    guard !ids.isEmpty else { return }
    let kids = ids.flatMap { groups[$0] ?? [$0] }
    remove(Set(ids))
    for k in ids where groups[k] != nil {
      groups[k] = nil
      names[k] = nil
    }
    let key = "folder:" + UUID().uuidString
    names[key] = title
    groups[key] = kids
    order.insert(key, at: min(at ?? order.count, order.count))
    clean()
  }
  func valid() -> Bool {
    let keys = Set(groups.keys)
    return order.count <= 30000 && keys.isSubset(of: order)
      && keys.allSatisfy { $0.hasPrefix("folder:") }
      && groups.values.allSatisfy {
        !$0.isEmpty && $0.allSatisfy { !$0.hasPrefix("folder:") && !$0.isEmpty }
      } && Set(order.filter { !$0.isEmpty }).count == order.filter { !$0.isEmpty }.count
      && all.count == Set(all).count
  }
}
struct Backup: Codable {
  var version = 1
  var layout: Layout, columns: Int, rows: Int
}
struct Item: Equatable {
  let id: String, path: String, name: String, file: String, category: String, added: Date,
    used: Date
  var iconSource: IconSource? = nil
  var system: Bool { path.hasPrefix("/System/") || path == "/Applications/Safari.app" }
  var apple: Bool { id.hasPrefix("com.apple.") }
}
extension String {
  var folded: String {
    folding(
      options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive],
      locale: Locale(identifier: "vi_VN")
    ).lowercased().replacingOccurrences(of: "đ", with: "d")
  }
}
let sortTitles = [
  "Tùy chỉnh", "Tên", "Ngày thêm", "Lần mở gần nhất", "Tần suất sử dụng", "Loại ứng dụng",
]
let times = [0, 5, 15, 30, 60, 300, Int.max]
let fm = FileManager.default
func appInfo(_ target: URL) -> [String: Any]? {
  for path in ["Contents/Info.plist", "WrappedBundle/Info.plist", "Info.plist"] {
    if let d = NSDictionary(contentsOf: target.appendingPathComponent(path)) as? [String: Any] {
      return d
    }
  }
  return nil
}
func discover(_ roots: [String]) -> [String: Item] {
  var items = [String: Item]()
  let keys: Set<URLResourceKey> = [
    .isDirectoryKey, .addedToDirectoryDateKey, .creationDateKey, .contentAccessDateKey,
    .isAliasFileKey, .isSymbolicLinkKey,
  ]
  for root in appSources(roots) {
    let base = URL(fileURLWithPath: root)
    guard
      let e = fm.enumerator(
        at: base, includingPropertiesForKeys: Array(keys),
        options: [.skipsHiddenFiles, .skipsPackageDescendants])
    else { continue }
    for case let url as URL in e {
      guard e.level < 7 else {
        e.skipDescendants()
        continue
      }
      guard url.pathExtension.lowercased() == "app", let rv = try? url.resourceValues(forKeys: keys)
      else { continue }
      e.skipDescendants()
      let target =
        rv.isAliasFile == true
        ? (try? URL(resolvingAliasFileAt: url, options: [.withoutUI, .withoutMounting])) ?? url
        : url
      guard let info = appInfo(target), let id = info["CFBundleIdentifier"] as? String, !id.isEmpty,
        id != Bundle.main.bundleIdentifier,
        items[id] == nil || (id == "vn.cp.clipboard" && url.path == "/Applications/Sixtwo Stash.app")
          || (id == "vn.wmos.launcher" && url.path == "/Applications/Sixtwo Launch.app"),
        info["LSBackgroundOnly"] as? Bool != true
      else { continue }
      let file = url.deletingPathExtension().lastPathComponent
      let display = fm.displayName(atPath: url.path)
      let name = display.hasSuffix(".app") ? String(display.dropLast(4)) : display
      let md = MDItemCreateWithURL(nil, url as CFURL)
      let used =
        md.flatMap { MDItemCopyAttribute($0, kMDItemLastUsedDate) as? Date } ?? .distantPast
      items[id] = Item(
        id: id, path: url.path, name: name, file: file,
        category: info["LSApplicationCategoryType"] as? String ?? "",
        added: rv.addedToDirectoryDate ?? rv.creationDate ?? .distantPast, used: used,
        iconSource: IconSource(target, info))
    }
  }
  return items
}
@MainActor final class Library: ObservableObject {
  static let shared = Library()
  #if TEST
    let defaults = UserDefaults(suiteName: "vn.wmos.fixture")!
  #else
    let defaults = UserDefaults.standard
  #endif
  @Published var p = Prefs() {
    didSet {
      defaults.set(try? JSONEncoder().encode(p), forKey: "prefs")
      var previous = oldValue
      previous.transparency = p.transparency
      if oldValue.sort != p.sort { warmSearch() }
      if previous != p { changed?() }
    }
  }
  @Published var layout = Layout() {
    didSet {
      if oldValue.names != layout.names { warmSearch() }
      defaults.set(try? JSONEncoder().encode(layout), forKey: "layout")
      changed?()
    }
  }
  @Published var apps = [String: Item]() { didSet { warmSearch() } }
  private struct SearchRow { let id, name, text: String }
  private var searchRows: [SearchRow]?
  private var searchSort = -1
  private var searchBuild: Task<Void, Never>?
  // Prepare folded search terms away from AppKit. A slow older scan must never
  // replace the index for a newer install, rename or change in sort order.
  private func warmSearch() {
    searchRows = nil
    searchBuild?.cancel()
    let snapshot = apps
    let names = layout.names
    let sort = max(1, p.sort)
    let usage = counts
    let dates = dates
    searchBuild = Task { [weak self] in
      guard !Task.isCancelled else { return }
      let rows = await Task.detached(priority: .utility) {
        let sorted = snapshot.values.sorted { a, b in
          switch sort {
          case 2: if a.added != b.added { return a.added > b.added }
          case 3:
            let x = max(dates[a.id] ?? 0, a.used.timeIntervalSince1970)
            let y = max(dates[b.id] ?? 0, b.used.timeIntervalSince1970)
            if x != y { return x > y }
          case 4:
            if usage[a.id, default: 0] != usage[b.id, default: 0] {
              return usage[a.id, default: 0] > usage[b.id, default: 0]
            }
          case 5: if a.category != b.category { return a.category < b.category }
          default: break
          }
          return (names[a.id] ?? a.name).localizedStandardCompare(names[b.id] ?? b.name)
            == .orderedAscending
        }
        return sorted.map { app in
          let title = names[app.id] ?? app.name
          return SearchRow(
            id: app.id, name: title.folded,
            text: (title + " " + app.file + " " + app.name).folded)
        }
      }.value
      guard !Task.isCancelled, let self else { return }
      self.searchRows = rows
      self.searchSort = sort
    }
  }
  private func matches(_ query: String) -> [String] {
    let sort = max(1, p.sort)
    if searchRows == nil || sort != searchSort {
      searchSort = sort
      searchRows = apps.keys.sorted { less($0, $1, sort) }.compactMap { id in
        guard let app = apps[id] else { return nil }
        let title = name(id)
        return SearchRow(
          id: id, name: title.folded,
          text: (title + " " + app.file + " " + app.name).folded)
      }
    }
    let words = query.split(separator: " ").map(String.init)
    let hidden = layout.hidden
    let showHidden = p.showHidden
    var first = [String]()
    var rest = [String]()
    for row in searchRows ?? []
    where (showHidden || !hidden.contains(row.id)) && words.allSatisfy({ ($0.count <= 2 ? row.name : row.text).contains($0) }) {
      if row.name.hasPrefix(query) { first.append(row.id) } else { rest.append(row.id) }
    }
    return first + rest
  }
  var counts = [String: Int](), dates = [String: Double](), icons = [String: NSImage]()
  var history = [(Layout, Int, Bool)](), changed: (() -> Void)?, scanning = false
  var log = [String]()
  init() {
    if let d = defaults.data(forKey: "prefs"),
      let v = try? JSONDecoder().decode(Prefs.self, from: d)
    {
      p = v
    }
    if let d = defaults.data(forKey: "layout"),
      let v = try? JSONDecoder().decode(Layout.self, from: d), v.valid()
    {
      layout = v
    }
    if !defaults.bool(forKey: "desktop11") {
      p.wallpaper = true
      defaults.set(try? JSONEncoder().encode(p), forKey: "prefs")
      defaults.set(true, forKey: "desktop11")
    }
    counts = defaults.dictionary(forKey: "counts") as? [String: Int] ?? [:]
    dates = defaults.dictionary(forKey: "dates") as? [String: Double] ?? [:]
  }
  func note(_ message: String) {
    log.append("\(Date().formatted())  \(message)")
    if log.count > 400 { log.removeFirst() }
  }
  func used(_ id: String) {
    guard apps[id] != nil else { return }

    dates[id] = Date().timeIntervalSince1970
    counts[id, default: 0] += 1
    if p.sort == 3 || p.sort == 4 { warmSearch() }
    defaults.set(counts, forKey: "counts")
    defaults.set(dates, forKey: "dates")
  }
  let watch = AppWatch()
  private var rescan = false
  func scan() {
    watch.follow(appSources(p.roots))
    guard !scanning else {
      rescan = true
      return
    }
    rescan = false
    scanning = true
    let sources = p.roots
    Task {
      let found = await Task.detached(priority: .userInitiated) { discover(sources) }.value
      scanning = false
      if sources != p.roots {
        scan()
        return
      }
      if found == apps && !apps.isEmpty {
        if rescan { scan() }
        return
      }
      // Don't reset a live gesture when an installation finishes.
      if Launcher.shared.board?.interactionActive == true {
        Task {
          while Launcher.shared.board?.interactionActive == true {
            try? await Task.sleep(for: .milliseconds(150))
          }
          self.scan()
        }
        return
      }
      icons = icons.filter { id, _ in
        guard let current = found[id], let old = apps[id], current.path == old.path else {
          return false
        }
        return current.system || (current.iconSource != nil && old.iconSource == current.iconSource)
      }
      iconOrder.removeAll { icons[$0] == nil }
      apps = found
      if layout.order.isEmpty && !found.isEmpty {
        layout = initial()
      } else {
        reconcile(layout, save: false)
      }
      if rescan { scan() }
      note("Đã tìm thấy \(apps.count) ứng dụng.")
    }
  }
  func reconcile(_ value: Layout, save: Bool = true) {
    var v = value
    let known = Set(v.all)
    v.order += apps.keys.filter { !known.contains($0) }.sorted { less($0, $1, 1) }
    if save { commit(v) } else { layout = v }
  }
  func initial() -> Layout {
    var v = Layout()
    var left = Set(apps.keys)
    func take(_ files: [String], _ title: String? = nil) {
      var list = [String]()
      for f in files {
        if let id = left.first(where: { apps[$0]?.file == f }) {
          list.append(id)
          left.remove(id)
        }
      }
      if let title { v.combine(list, title: title) } else { v.order += list }
    }
    take([
      "Photos", "App Store", "Maps", "FindMy", "System Settings", "Notes", "Passwords",
      "Calculator", "iPhone Mirroring", "Photo Booth",
    ])
    take(
      [
        "Screenshot", "Digital Color Meter", "Directory Utility", "Activity Monitor",
        "System Information", "Terminal", "Audio MIDI Setup", "Script Editor", "AirPort Utility",
      ]
        + left.filter { apps[$0]?.path.contains("/Utilities/") == true }.compactMap {
          apps[$0]?.file
        }.sorted(), "Tiện ích")
    take(
      [
        "Mission Control", "Stocks", "VoiceMemos", "Stickies", "Tips", "Shortcuts", "Podcasts",
        "QuickTime Player", "LaunchOS", "Swift Quit", "The Unarchiver",
      ]
        + left.filter { apps[$0]?.system == true && apps[$0]?.file != "Safari" }.compactMap {
          apps[$0]?.file
        }.sorted(), "Khác")
    take(["AVGAntivirus", "com.avg.av.uninstaller", "LuLu", "KnockKnock", "wBlock"], "Bảo mật")
    take(["OpenKey"], "Bộ gõ")
    take(["Brave Browser", "Google Chrome", "Safari", "Camoufox"], "Trình duyệt")
    take(["ChatGPT", "Claude"])
    take(["Zalo"])
    take(
      [
        "OneDrive", "Microsoft Word", "Microsoft Excel", "Microsoft OneNote",
        "Microsoft PowerPoint", "Microsoft Teams", "Microsoft Outlook", "Microsoft Defender Shim",
      ]
        + left.filter { apps[$0]?.path.contains("/IBM/") == true }.compactMap { apps[$0]?.file }
        .sorted(), "Văn phòng")
    take(["Blender", "Runner", "mimi", "Pesty"])
    v.order += left.sorted { less($0, $1, 1) }
    return v
  }
  let gridIcons = GridIcons()
  private var iconOrder = [String]()
  func stopWarming() { gridIcons.stop() }
  func storeIcon(_ image: NSImage, for id: String, keeping: Set<String> = []) {
    if icons.count >= 384 {
      let victims = iconOrder.lazy.filter { !keeping.contains($0) }.prefix(48)
      for key in Array(victims) { icons[key] = nil }
      iconOrder.removeAll { icons[$0] == nil }
    }
    if icons[id] == nil { iconOrder.append(id) }
    icons[id] = image
  }
  func icon(_ id: String) -> NSImage {
    if let image = icons[id] { return image }
    guard let a = apps[id], let bitmap = a.renderedIcon() else { return NSImage() }
    let image = NSImage(cgImage: bitmap, size: NSMakeSize(128, 128))
    storeIcon(image, for: id)
    return image
  }
  func name(_ id: String) -> String { layout.names[id] ?? apps[id]?.name ?? id }
  func less(_ a: String, _ b: String, _ sort: Int) -> Bool {
    let x = apps[a]
    let y = apps[b]
    switch sort {
    case 2:
      let l = x?.added ?? .distantPast
      let r = y?.added ?? .distantPast
      if l != r { return l > r }
    case 3:
      let l = max(dates[a] ?? 0, x?.used.timeIntervalSince1970 ?? 0)
      let r = max(dates[b] ?? 0, y?.used.timeIntervalSince1970 ?? 0)
      if l != r { return l > r }
    case 4:
      if counts[a, default: 0] != counts[b, default: 0] {
        return counts[a, default: 0] > counts[b, default: 0]
      }
    case 5: if x?.category != y?.category { return (x?.category ?? "") < (y?.category ?? "") }
    default: break
    }
    return name(a).localizedStandardCompare(name(b)) == .orderedAscending
  }
  func children(_ id: String) -> [String] {
    (layout.groups[id] ?? []).filter { apps[$0] != nil && !layout.hidden.contains($0) }
  }
  func list(_ query: String = "", _ folder: String? = nil) -> [String] {
    var ids: [String]
    let q = query.folded.trimmingCharacters(in: .whitespaces)
    if !q.isEmpty {
      return matches(q)
    }
    if let folder {
      ids = children(folder)
    } else {
      ids = layout.order.filter { id in
        if id.isEmpty { return p.sort == 0 }
        return (apps[id] != nil && !layout.hidden.contains(id)) || !children(id).isEmpty
      }
    }
    if p.sort > 0 { ids.sort { p.reverse ? less($1, $0, p.sort) : less($0, $1, p.sort) } }
    while ids.last == "" { ids.removeLast() }
    return ids
  }
  func commit(_ value: Layout) {
    var v = value
    v.clean()
    guard v.valid() else {
      note("Bố cục không hợp lệ.")
      NSSound.beep()
      return
    }
    if layout != v {
      history.append((layout, p.sort, p.scroll))
      if history.count > 30 { history.removeFirst() }
      layout = v
    }
  }
  func undo() {
    if let (v, sort, scroll) = history.popLast() {
      var updated = p
      updated.sort = sort
      updated.scroll = scroll
      p = updated
      layout = v
    }
  }
  func ungroup(_ id: String) {
    var v = layout
    guard let i = v.order.firstIndex(of: id), let kids = v.groups.removeValue(forKey: id) else {
      return
    }
    v.order.replaceSubrange(i...i, with: kids)
    v.names[id] = nil
    commit(v)
  }
  func move(
    _ ids: [String], into target: String? = nil, before: String? = nil, position: Int? = nil
  ) {
    guard !ids.isEmpty, !ids.contains(target ?? ""), !ids.contains(before ?? "") else { return }
    var v = layout
    v.remove(Set(ids))
    if let target {
      guard !ids.contains(where: { v.groups[$0] != nil }) else { return }
      if var group = v.groups[target] {
        let i = group.firstIndex(of: before ?? "") ?? group.count
        group.insert(contentsOf: ids, at: i)
        v.groups[target] = group
      } else if let i = v.order.firstIndex(of: target) {
        v.combine([target] + ids, title: "Chưa đặt tên", at: i)
      } else {
        return
      }
    } else if let position {
      let i = min(29000, max(0, position))
      while v.order.count < i { v.order.append("") }
      if i < v.order.count && v.order[i] == "" { v.order.remove(at: i) }
      v.order.insert(contentsOf: ids, at: i)
    } else {
      let i = before.flatMap { v.order.firstIndex(of: $0) } ?? v.order.count
      v.order.insert(contentsOf: ids, at: i)
    }
    commit(v)
  }
  func reorder(
    sort: Int, reverse: Bool, folders: Int, apple: Int, within: Bool, across: Bool, pages: Set<Int>
  ) {
    var v = layout
    let all = v.order
    let size = p.capacity
    func order(_ arr: [String]) -> [String] {
      let clean = arr.filter { !$0.isEmpty }
      return clean.sorted { a, b in
        let f = v.groups[a] != nil
        let g = v.groups[b] != nil
        if f != g && folders != 0 { return folders == 1 ? f : g }
        let l = apps[a]?.apple == true
        let r = apps[b]?.apple == true
        if l != r && apple != 0 { return apple == 1 ? l : r }
        if sort == 0 { return false }
        return reverse ? less(b, a, sort) : less(a, b, sort)
      }
    }
    let indices = all.indices.filter { pages.isEmpty || pages.contains($0 / size) }
    if within {
      for i in indices { if let kids = v.groups[all[i]] { v.groups[all[i]] = order(kids) } }
    }
    func fill(_ idx: [Int]) {
      let result = order(idx.map { all[$0] })
      for (n, i) in idx.enumerated() { v.order[i] = n < result.count ? result[n] : "" }
    }
    if across {
      fill(indices)
    } else {
      for idx in Dictionary(grouping: indices, by: { $0 / size }).values { fill(idx) }
    }
    p.sort = 0
    commit(v)
  }
  func restoreLegacy(_ url: URL) -> Bool {
    var db: OpaquePointer?
    var stmt: OpaquePointer?
    defer {
      sqlite3_finalize(stmt)
      sqlite3_close(db)
    }
    guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK,
      sqlite3_prepare_v2(
        db,
        "SELECT i.rowid,i.parent_id,a.bundleid,g.title FROM items i LEFT JOIN apps a ON a.item_id=i.rowid LEFT JOIN groups g ON g.item_id=i.rowid WHERE i.type IN (2,3,4) ORDER BY i.ordering",
        -1, &stmt, nil) == SQLITE_OK
    else { return false }
    var nodes = [(Int, Int, String, String)]()
    while sqlite3_step(stmt) == SQLITE_ROW, nodes.count < 30000 {
      nodes.append(
        (
          Int(sqlite3_column_int64(stmt, 0)), Int(sqlite3_column_int64(stmt, 1)),
          sqlite3_column_text(stmt, 2).map { String(cString: $0) } ?? "",
          sqlite3_column_text(stmt, 3).map { String(cString: $0) } ?? ""
        ))
    }
    var v = Layout()
    var seen = Set<String>()
    let tree = Dictionary(grouping: nodes, by: { $0.1 })
    let keys = Set(nodes.map { $0.0 })
    func visit(_ n: (Int, Int, String, String), _ level: Int) {
      guard level < 8 else { return }
      if apps[n.2] != nil, seen.insert(n.2).inserted { v.order.append(n.2) }
      let start = v.order.count
      for k in tree[n.0] ?? [] { visit(k, level + 1) }
      if !n.3.isEmpty && v.order.count > start {
        v.combine(Array(v.order.dropFirst(start)), title: n.3)
      }
    }
    for n in nodes where !keys.contains(n.1) { visit(n, 0) }
    guard !seen.isEmpty else { return false }
    p.sort = 0
    reconcile(v)
    return true
  }
}
