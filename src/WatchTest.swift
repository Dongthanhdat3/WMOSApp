#if TEST
  import AppKit
  extension Launcher {
    func watchTest() async throws {
      let original = lib.layout
      let root = URL(fileURLWithPath: fm.currentDirectoryPath).appendingPathComponent(
        "Watch-\(UUID().uuidString)")
      try fm.createDirectory(at: root, withIntermediateDirectories: true)
      defer { try? fm.removeItem(at: root) }
      let app = root.appendingPathComponent("Suite/Probe.app")
      let folder = app.appendingPathComponent("Contents/Resources")
      let icon = folder.appendingPathComponent("Probe.icns")
      let probe = "vn.wmos.watchtest"
      let cp = "vn.cp.clipboard"
      func waitFor(_ condition: () -> Bool) async throws {
        let now = Date()
        while !condition(), Date().timeIntervalSince(now) < 5 {
          try await Task.sleep(for: .milliseconds(35))
        }
        print("event", Int(Date().timeIntervalSince(now) * 1000), "ms", condition())
        if !condition() { print("watch diagnostics", lib.log.suffix(8), lib.apps[probe] as Any, board.list.contains(probe), panel.isVisible) }
        precondition(condition())
      }
      lib.p = Prefs()
      assert(lib.p.clarity == 0.65)
      lib.p.roots = [root.path]
      lib.scan()
      show()
      try await waitFor { !lib.scanning }
      guard let current = lib.apps[cp]?.iconSource else { fatalError("Missing Sixtwo Stash") }
      print("Stash icon", current.url.path)
      let green = try Data(contentsOf: current.url)
      let image = lib.icon(cp)
      try image.tiffRepresentation?.write(to: URL(fileURLWithPath: "renderedCP.tiff"))
      assert(status.button?.image?.isTemplate == true)
      try status.button?.image?.tiffRepresentation?.write(to: URL(fileURLWithPath: "markA.tiff"))
      if !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency {
        assert(panel.contentView!.subviews.compactMap { $0 as? LauncherGlass }.filter { $0.subviews.contains { $0 is NSGlassEffectView } }.count == 2)
      }
      try fm.createDirectory(at: folder, withIntermediateDirectories: true)
      let info = ["CFBundleIdentifier": probe, "CFBundleIconFile": "Probe", "CFBundleVersion": "1"]
      try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        .write(to: app.appendingPathComponent("Contents/Info.plist"))
      try Data(contentsOf: Bundle.main.url(forResource: "Sixtwo Launch", withExtension: "icns")!).write(
        to: icon)
      try await waitFor {
        self.board.list.contains(probe) && self.lib.apps[probe]?.iconSource != nil
      }
      let first = lib.icon(probe)
      let pos = lib.layout
      try await Task.sleep(for: .seconds(1.6))
      try green.write(to: icon, options: .atomic)
      try await waitFor { self.lib.icon(probe) !== first }
      assert(lib.layout == pos && lib.icon(probe).tiffRepresentation == image.tiffRepresentation)
      print("updated while visible",panel.isVisible)
      capture(panel.contentView!, "watchGrid")
      try fm.removeItem(at: app)
      try await waitFor { !self.board.list.contains(probe) }
      lib.p.transparency = 90
      let decoded = try JSONDecoder().decode(Prefs.self, from: lib.defaults.data(forKey: "prefs")!)
      assert(decoded.clarity == 0.9)
      assert(decoded.tintOpacity(fullscreen: false, reduced: true) == 1)
      assert(
        decoded.tintOpacity(fullscreen: false, reduced: false)
          < Prefs().tintOpacity(fullscreen: false, reduced: false))
      lib.p = Prefs()
      lib.layout = original
      lib.scan()
      try await waitFor { !lib.scanning }
      print("PASS auto install, icon-only swap, layout, removal, glass and menu")
      hide()
    }
  }
#endif
