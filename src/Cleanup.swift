import Foundation
import Security

struct Piece: Identifiable, Sendable {
  enum Match: Sendable { case app, exact, name, shared, service, helper }
  let section: String, url: URL, bytes: Int64, match: Match, stamp: String, partial: Bool
  var id: String { url.path }
  var automatic: Bool { match == .app || (match == .exact && !partial) }
  var warning: String? {
    if partial { return "Chưa đọc đủ dữ liệu" }
    switch match {
    case .name: return "Trùng tên · kiểm tra trước"
    case .shared: return "Có thể dùng chung"
    case .service: return "Dùng chung trên máy"
    case .helper: return "Tiện ích đi kèm"
    default: return nil
    }
  }
  static func identity(_ u: URL) -> String? {
    guard let a = try? fm.attributesOfItem(atPath: u.path),
      let disk = a[.systemNumber] as? NSNumber, let inode = a[.systemFileNumber] as? NSNumber
    else { return nil }
    return "\(disk):\(inode)"
  }
  let innerApp: URL?
  let resolvedPath: String
  var unchanged: Bool {
    guard url.resolvingSymlinksInPath().path == resolvedPath, Piece.identity(url) == stamp else { return false }
    if let innerApp {
      return CleanupScan.dedicatedParent(innerApp) == url && Piece.identity(innerApp) == innerStamp
    }
    return true
  }
  let innerStamp: String?
}

struct CleanupScan: Sendable {
  var items = [Piece]()
  var blocked = Set<String>()
  var total: Int64 { items.reduce(0) { $0 + $1.bytes } }
  var seen = Set<String>()
  static func validID(_ id: String) -> Bool {
    !id.lowercased().hasPrefix("com.apple.") && id != "vn.wmos.launcher"
      && id.range(of: "^[A-Za-z0-9_-]+(\\.[A-Za-z0-9_-]+)+$", options: .regularExpression) != nil
  }
  static func groups(_ bundle: URL) -> Set<String> {
    var code: SecStaticCode?
    var information: CFDictionary?
    guard SecStaticCodeCreateWithPath(bundle as CFURL, [], &code) == errSecSuccess, let code,
      SecCodeCopySigningInformation(
        code, SecCSFlags(rawValue: kSecCSSigningInformation), &information) == errSecSuccess,
      let data = information as? [String: Any],
      let entitlements = data[kSecCodeInfoEntitlementsDict as String] as? [String: Any],
      let ids = entitlements["com.apple.security.application-groups"] as? [String]
    else { return [] }
    return Set(ids.filter(validID))
  }
  static func inspect(_ app: URL) -> (Set<String>, Set<String>) {
    var ids = Set<String>()
    var groups = Self.groups(app)
    let root = app.appendingPathComponent("Contents")
    let bases = [
      "PlugIns", "XPCServices", "Library/LoginItems", "Library/LaunchServices", "Frameworks",
      "Helpers",
    ]
    for sub in bases {
      let folder = root.appendingPathComponent(sub)
      guard
        folder.resolvingSymlinksInPath().path.hasPrefix(app.resolvingSymlinksInPath().path + "/"),
        let files = try? fm.contentsOfDirectory(
          at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
      else { continue }
      for url in files where ["app", "appex", "xpc"].contains(url.pathExtension) {
        guard (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink != true,
          let key = appInfo(url)?["CFBundleIdentifier"] as? String, validID(key)
        else { continue }
        ids.insert(key)
        groups.formUnion(Self.groups(url))
      }
    }
    return (ids, groups)
  }

  // A dedicated installer folder can be moved as one unit from /Applications.
  // Never include another app, a project, an uninstaller or an unknown hidden file.
  static func dedicatedParent(_ app: URL) -> URL? {
    let parent = app.deletingLastPathComponent()
    let root = parent.deletingLastPathComponent().standardizedFileURL.path
    var applicationRoots = ["/Applications", fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications").path]
    #if SCAN_FIXTURE
    applicationRoots.append(fm.currentDirectoryPath + "/review/Applications")
    #endif
    guard app.pathExtension.lowercased() == "app",
      parent.lastPathComponent == app.deletingPathExtension().lastPathComponent,
      parent.resolvingSymlinksInPath().path == parent.path,
      app.resolvingSymlinksInPath().path == app.path,
      applicationRoots.contains(root),
      let children = try? fm.contentsOfDirectory(atPath: parent.path),
      children.contains(app.lastPathComponent),
      Set(children).isSubset(of: [app.lastPathComponent, ".DS_Store", "Icon\r"])
    else { return nil }
    for name in children where name != app.lastPathComponent {
      guard let info = try? parent.appendingPathComponent(name).resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
        info.isRegularFile == true, info.isSymbolicLink != true else { return nil }
    }
    return parent
  }

  mutating func add(_ title: String, _ u: URL, _ match: Piece.Match, _ root: URL? = nil, inner: URL? = nil) {
    if Task.isCancelled || seen.contains(u.path) { return }
    let resolved = u.resolvingSymlinksInPath().path
    guard !items.contains(where: { resolved == $0.resolvedPath || resolved.hasPrefix($0.resolvedPath + "/") || $0.resolvedPath.hasPrefix(resolved + "/") }) else { return }
    if let root {
      // Never traverse redirected cache/support folders.
      guard u.deletingLastPathComponent().standardizedFileURL.path == u.deletingLastPathComponent().resolvingSymlinksInPath().path else { return }
      guard
        u.deletingLastPathComponent().resolvingSymlinksInPath().path.hasPrefix(
          root.resolvingSymlinksInPath().path + "/")
          || u.deletingLastPathComponent().resolvingSymlinksInPath().path
            == root.resolvingSymlinksInPath().path
      else { return }
    }
    let keys: Set<URLResourceKey> = [
      .isDirectoryKey, .isSymbolicLinkKey, .totalFileSizeKey, .fileSizeKey, .isAliasFileKey,
    ]
    let metadata: URLResourceValues
    do { metadata = try u.resourceValues(forKeys: keys) } catch {
      let e = error as NSError
      if e.code == NSFileReadNoPermissionError
        || (e.domain == NSPOSIXErrorDomain && (e.code == 1 || e.code == 13))
      {
        blocked.insert(title)
      }
      return
    }
    if match != .app && (metadata.isSymbolicLink == true || metadata.isAliasFile == true) { return }
    if match != .app && u.pathExtension.lowercased() == "app" { return }
    guard let key = Piece.identity(u), !items.contains(where: { $0.stamp == key }) else { return }
    var partial = false
    var size = Int64(metadata.totalFileSize ?? metadata.fileSize ?? 0)
    if metadata.isDirectory == true && metadata.isSymbolicLink != true {
      size = 0
      if let iter = fm.enumerator(
        at: u, includingPropertiesForKeys: Array(keys), options: [],
        errorHandler: { _, _ in
          partial = true
          return true
        })
      {
        for case let file as URL in iter {
          if Task.isCancelled { return }
          guard let info = try? file.resourceValues(forKeys: keys) else {
            partial = true
            continue
          }
          // DirectoryEnumerator already skips symlink targets. Calling skipDescendants
          // for a leaf can skip the next subtree, including large frameworks.
          if info.isDirectory != true || info.isSymbolicLink == true {
            if let bytes = info.totalFileSize ?? info.fileSize { size += Int64(bytes) }
            else { partial = true }
          }
        }
      } else {
        partial = true
      }
    }
    if partial { blocked.insert(title) }
    seen.insert(u.path)
    items.append(
      Piece(section: title, url: u, bytes: size, match: match, stamp: key, partial: partial,
            innerApp: inner, resolvedPath: resolved, innerStamp: inner.flatMap(Piece.identity)))
  }
  static func run(_ app: Item, fixture: URL? = nil) -> CleanupScan {
    let url = URL(fileURLWithPath: app.path)
    var scan = CleanupScan()
    if let parent = dedicatedParent(url), appInfo(url)?["CFBundleIdentifier"] as? String == app.id {
      scan.add("Tệp ứng dụng", parent, .app, inner: url)
    } else {
      scan.add("Tệp ứng dụng", url, .app)
    }
    guard !scan.items.isEmpty, validID(app.id),
      let props = try? url.resourceValues(forKeys: [.isSymbolicLinkKey, .isAliasFileKey]),
      props.isSymbolicLink != true, props.isAliasFile != true,
      let metadata = appInfo(url), metadata["CFBundleIdentifier"] as? String == app.id
    else { return scan }
    let home = fixture ?? fm.homeDirectoryForCurrentUser
    let library = home.appendingPathComponent("Library")
    let system =
      fixture?.appendingPathComponent("Shared/Library") ?? URL(fileURLWithPath: "/Library")
    let temp = fixture?.appendingPathComponent("T") ?? fm.temporaryDirectory
    let cache = temp.deletingLastPathComponent().appendingPathComponent("C")
    let embedded = inspect(url)
    let ids = [app.id] + embedded.0.filter { $0.hasPrefix(app.id + ".") }.sorted()
    let roots: [(String, String, String)] = [
      ("Bộ nhớ đệm", "Caches", ""), ("Vùng dữ liệu riêng", "Containers", ""),
      ("Bộ nhớ đệm", "Caches/com.apple.helpd/Generated", ""),
      ("Bộ nhớ đệm", "Caches/com.apple.nsurlsessiond/Downloads", ""),
      ("Thông báo", "Application Support/NotificationCenter", ""),
      ("Dữ liệu mạng", "HTTPStorages", ".binarycookies-shm"),
      ("Dữ liệu mạng", "HTTPStorages", ".binarycookies-wal"),
      ("Tập lệnh ứng dụng", "Application Scripts", ""),
      ("Hỗ trợ ứng dụng", "Application Support", ""),
      ("Tùy chọn", "Preferences", ".plist"),
      ("Trạng thái đã lưu", "Saved Application State", ".savedState"),
      ("Dữ liệu WebKit", "WebKit", ""), ("Dữ liệu HTTP", "HTTPStorages", ""),
      ("Cookie", "HTTPStorages", ".binarycookies"), ("Cookie", "Cookies", ".binarycookies"),
      ("Nhật ký", "Logs", ""), ("Dữ liệu Web", "WebKit/WebsiteDataStore", ""),
      ("Bộ nhớ đệm", "Caches/CloudKit", ""), ("Bộ nhớ đệm", "Caches/com.apple.nsurlsessiond", ""),
      ("Dữ liệu tạm", "Autosave Information", ".plist"),
      ("WebKit", "WebKit/LocalStorage", ".localstorage"),
      ("Cơ sở dữ liệu", "Application Support/CrashReporter", ".plist"),
      ("Thành phần khởi động", "LaunchAgents", ".plist"),
    ]
    for id in ids {
      if Task.isCancelled { return scan }
      let primary = id == app.id
      for (title, dir, suffix) in roots {
        let location = library.appendingPathComponent(dir).appendingPathComponent(id + suffix)
        scan.add(
          primary ? title : "Tiện ích và tiến trình phụ", location,
          dir == "LaunchAgents" ? .service : primary ? .exact : .helper, library)
      }
      scan.add("Bộ nhớ đệm", cache.appendingPathComponent(id), primary ? .exact : .helper, cache)
      scan.add("Tệp tạm", temp.appendingPathComponent(id), primary ? .exact : .helper, temp)
      for (dir, suffix) in [
        ("Application Support", ""), ("Preferences", ".plist"), ("Caches", ""), ("Logs", ""),
        ("LaunchAgents", ".plist"), ("LaunchDaemons", ".plist"), ("PrivilegedHelperTools", ""),
      ] {
        scan.add(
          "Thành phần dùng chung trên máy",
          system.appendingPathComponent(dir).appendingPathComponent(id + suffix), .service, system)
      }
    }
    // Enumerate only immediate siblings in known locations. A prefix must end
    // at a component boundary. Shared and versionless matches are opt-in.
    let product = app.id.split(separator: ".")
    let adobe = app.id.lowercased().hasPrefix("com.adobe.premierepro.") && product.count == 4
      && Int(product[3]) != nil
    let family = adobe ? product.dropLast().joined(separator: ".") : app.id
    for base in [library, system] {
      for folder in ["Application Support", "Caches", "Preferences", "Logs", "LaunchAgents", "LaunchDaemons", "PrivilegedHelperTools", "WebKit", "HTTPStorages"] {
        if Task.isCancelled { return scan }
        let dir = base.appendingPathComponent(folder)
        guard dir.resolvingSymlinksInPath().path == dir.path else { continue }
        if let entries = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil, options: .skipsHiddenFiles) {
          for child in entries {
            let name = child.lastPathComponent.lowercased()
            guard name.hasPrefix(app.id.lowercased() + ".") || name == family.lowercased()
              || name == family.lowercased() + ".plist" else { continue }
            scan.add("Thành phần liên quan · " + folder, child, base == system ? .service : .shared, base)
          }
        }
        if adobe && ["Application Support", "Caches", "Preferences", "Logs"].contains(folder) {
          for name in ["Premiere Pro", "Adobe Premiere Pro", app.file] where !name.contains("/") {
            let folderURL = dir.appendingPathComponent("Adobe").appendingPathComponent(name)
            guard folderURL.path == folderURL.resolvingSymlinksInPath().path,
              let children = try? fm.contentsOfDirectory(atPath: folderURL.path) else { continue }
            let versions = children.filter {
              $0.range(of: #"^[0-9]+(\.[0-9]+)*$"#, options: .regularExpression) != nil
            }
            if versions.isEmpty {
              scan.add("Adobe · Premiere Pro", folderURL, .shared, base)
            } else {
              for version in versions where version.split(separator: ".").first == product[3] {
                scan.add("Adobe · Premiere Pro", folderURL.appendingPathComponent(version), .shared, base)
              }
            }
          }
        }
      }
    }
    let hostPrefs = library.appendingPathComponent("Preferences/ByHost")
    if let files = try? fm.contentsOfDirectory(
      at: hostPrefs, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
    {
      for file in files where file.pathExtension == "plist" {
        let key = file.deletingPathExtension().lastPathComponent
        if key.hasPrefix(app.id + "."),
          UUID(uuidString: String(key.dropFirst(app.id.count + 1))) != nil
        {
          scan.add("Tùy chọn theo máy", file, .exact, library)
        }
      }
    }
    let names = Set(
      [
        app.file, app.name, metadata["CFBundleName"] as? String,
        metadata["CFBundleDisplayName"] as? String,
      ].compactMap { $0 }
    )
    .filter {
      $0.count >= 3 && !$0.contains("/") && !$0.hasPrefix(".") && !$0.contains("\0")
        && ![
          "apple", "microsoft", "google", "adobe", "shared", "common", "resources",
          "application support", "caches", "library", "logs", "preferences",
        ].contains($0.lowercased())
    }
    for name in names.sorted() {
      for folder in ["Application Support", "Caches", "Logs"] {
        scan.add(
          "Thư mục trùng tên", library.appendingPathComponent(folder).appendingPathComponent(name),
          .name, library)
      }
    }
    let logs = library.appendingPathComponent("Logs/DiagnosticReports")
    if let files = try? fm.contentsOfDirectory(
      at: logs, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
    {
      for file in files where ["ips", "crash", "hang", "diag", "spin"].contains(file.pathExtension)
      {
        if names.contains(where: {
          file.lastPathComponent.hasPrefix($0 + "-20")
            || file.lastPathComponent.hasPrefix($0 + "_20")
        }) {
          scan.add("Báo cáo sự cố", file, .name, library)
        }
      }
    }
    for group in embedded.1.sorted() {
      for folder in ["Group Containers", "Application Scripts"] {
        scan.add(
          "Nhóm dữ liệu dùng chung",
          library.appendingPathComponent(folder).appendingPathComponent(group), .shared, library)
      }
    }
    return scan
  }
}
