import AppKit
import CoreServices

func appSources(_ extra: [String]) -> [String] {
  ["/System/Applications", "/Applications", NSHomeDirectory() + "/Applications"] + extra
}

// Events can arrive before Finder has finished copying Contents/Resources.
@MainActor final class AppWatch {
  private var watching: [String] = []
  private var stream: FSEventStreamRef?
  private var directoryEvents = [DispatchSourceFileSystemObject]()

  // A direct notification also covers a newly created source while FSEvents
  // is still enrolling it, and file systems that coalesce nested changes.
  private func observeDirectories(_ paths: [String]) {
    directoryEvents.forEach { $0.cancel() }
    directoryEvents = paths.prefix(24).compactMap { path in
      let fd = open(path, O_EVTONLY | O_CLOEXEC)
      guard fd >= 0 else { return nil }
      let source = DispatchSource.makeFileSystemObjectSource(
        fileDescriptor: fd, eventMask: [.write, .delete, .rename, .revoke], queue: .main)
      source.setEventHandler { [weak self] in self?.change() }
      source.setCancelHandler { close(fd) }
      source.resume()
      return source
    }
  }
  private var pending: Task<Void, Never>?
  private var settled: Task<Void, Never>?

  func follow(_ paths: [String]) {
    guard paths != watching || stream == nil else { return }
    if let old = stream {
      FSEventStreamStop(old)
      FSEventStreamInvalidate(old)
      FSEventStreamRelease(old)
      stream = nil
    }
    watching = paths
    observeDirectories(paths)
    let flags =
      kFSEventStreamCreateFlagNoDefer | kFSEventStreamCreateFlagWatchRoot
      | kFSEventStreamCreateFlagFileEvents
    guard
      let s = FSEventStreamCreate(
        nil,
        { _, _, count, raw, flags, _ in
          let paths = raw.assumingMemoryBound(to: UnsafePointer<CChar>.self)
          for i in 0..<count {
            let path = String(cString: paths[i]).lowercased()
            // Ignore unrelated downloads and routine writes to bundled files.
            if flags[i]
              & UInt32(kFSEventStreamEventFlagMustScanSubDirs | kFSEventStreamEventFlagRootChanged)
              != 0
              || path.hasSuffix(".app") || path.hasSuffix(".icns") || path.hasSuffix("/info.plist")
              || path.hasSuffix("/assets.car") || path.hasSuffix("/contents/resources")
              || (flags[i] & UInt32(kFSEventStreamEventFlagItemIsDir) != 0
                && !path.contains(".app/"))
            {
              DispatchQueue.main.async { Library.shared.watch.change() }
              break
            }
          }
        }, nil, paths as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
        0.12, FSEventStreamCreateFlags(flags))
    else { return }
    FSEventStreamSetDispatchQueue(s, DispatchQueue(label: "vn.wmos.install-events", qos: .utility))
    guard FSEventStreamStart(s) else {
      FSEventStreamInvalidate(s)
      FSEventStreamRelease(s)
      return
    }
    stream = s
  }

  func change() {
    if pending == nil {
      pending = Task {
        try? await Task.sleep(for: .milliseconds(180))
        pending = nil
        Library.shared.scan()
      }
    }
    settled?.cancel()
    settled = Task {
      do { try await Task.sleep(for: .seconds(1.2)) } catch { return }
      Library.shared.scan()
    }
  }
}

// Replacing a bundle can preserve its identifier, path, version and modification date.
struct IconSource: Equatable {
  let url: URL
  let inode: UInt64, size: Int64, seconds: Int, nanos: Int
  init?(_ app: URL, _ info: [String: Any]) {
    guard !app.path.hasPrefix("/System/"),
      let file = info["CFBundleIconFile"] as? String, !file.isEmpty,
      !file.contains("/"), file != ".", file != ".."
    else { return nil }
    let root = app.appendingPathComponent("Contents/Resources", isDirectory: true)
    // A catalog icon can supersede a legacy icns shipped for older macOS.
    if info["CFBundleIconName"] != nil,
      fm.fileExists(atPath: root.appendingPathComponent("Assets.car").path)
    {
      return nil
    }
    let candidate = root.appendingPathComponent(file)
    url = candidate.pathExtension.isEmpty ? candidate.appendingPathExtension("icns") : candidate
    var st = stat()
    guard lstat(url.path, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG,
      st.st_size > 0, st.st_size <= 32 * 1024 * 1024
    else { return nil }
    inode = st.st_ino
    size = st.st_size
    seconds = st.st_ctimespec.tv_sec
    nanos = st.st_ctimespec.tv_nsec
  }
  func image() -> NSImage? {
    guard let data = try? Data(contentsOf: url), let image = NSImage(data: data), image.isValid
    else { return nil }
    return image
  }
}
