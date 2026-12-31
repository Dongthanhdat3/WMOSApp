import AppKit
import Carbon
import ServiceManagement
import SwiftUI

@main @MainActor final class Launcher: NSObject, NSApplicationDelegate {
  static let shared = Launcher()
  static func main() {
    let app = NSApplication.shared
    if let id = Bundle.main.bundleIdentifier,
      let other = NSRunningApplication.runningApplications(withBundleIdentifier: id).first(where: {
        $0.processIdentifier != ProcessInfo.processInfo.processIdentifier
      })
    {
      DistributedNotificationCenter.default().post(name: .init("vn.wmos.toggle"), object: nil)
      other.activate(options: [])
      return
    }
    app.delegate = shared
    app.run()
  }
  let lib = Library.shared
  var panel: Panel!, board: Board!, status: NSStatusItem!, preferences: NSWindow?, cover: NSWindow?
  let shortcut = SessionKey(0x574d_4f53)
  var monitor: Any?, outside: Any?, gesture: Any?, tap: CFMachPort?,
    source: CFRunLoopSource?
  var closed = Date.distantPast, inside = false, recording = false, busy = false
  var span: CGFloat = 0, latched = false, lastPinch = Date.distantPast, lastScan = Date.distantPast
  let desktop = Desktop()
  weak var surface: NSView?
  private struct SurfaceKey: Equatable {
    let size: NSSize
    let prefs: Prefs
    let screen: NSScreen
    let reduced, contrast: Bool
  }
  weak var wallpaperLayer: CALayer?
  private var surfaceKey: SurfaceKey?
  var margin: NSPanel?
  var cornerSince: TimeInterval?
  var cornerTimer: Timer?
  var transitionID = 0, closing = false
  var dockActive = false
  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    LoginItem.shared.shouldTerminate()
  }
  func applicationDidFinishLaunching(_ notification: Notification) {
    NSApp.setActivationPolicy(.accessory)
    LoginItem.shared.refresh()
    DistributedNotificationCenter.default().addObserver(
      self, selector: #selector(reopen), name: .init("vn.wmos.toggle"), object: nil)
    let menu = NSMenu()
    let application = menu.sub("Sixtwo Launch")
    application.add("Cài đặt…") { self.settings() }.keyEquivalent = ","
    application.add("Thoát Sixtwo Launch") { NSApp.terminate(nil) }.keyEquivalent = "q"
    let edit = menu.sub("Sửa")
    for (title, sel, k) in [
      ("Hoàn tác", "undo:", "z"), ("Cắt", "cut:", "x"), ("Sao chép", "copy:", "c"),
      ("Dán", "paste:", "v"), ("Chọn tất cả", "selectAll:", "a"),
    ] { edit.addItem(withTitle: title, action: NSSelectorFromString(sel), keyEquivalent: k) }
    NSApp.mainMenu = menu
    panel = Panel(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: false)
    panel.backgroundColor = .clear
    panel.isOpaque = false
    panel.hidesOnDeactivate = false
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
    panel.isReleasedWhenClosed = false
    board = Board(frame: NSMakeRect(0, 0, 840, 628))
    status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    status.button?.target = self
    status.button?.action = #selector(statusClicked)
    status.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
    status.button?.toolTip = "Sixtwo Launch"
    lib.changed = { [weak self] in
      guard let self else { return }
      self.updateCornerTimer()
      self.board.refresh()
      if !self.panel.isVisible, let screen = self.display() { self.desktop.prepare(screen) }
    }
    if let screen = display() { desktop.prepare(screen) }
    sync()
    shortcut.onTrigger = { [weak self] in self?.toggle() }
    shortcut.start(.init(lib.p.code, lib.p.mods))
    monitor = NSEvent.addLocalMonitorForEvents(matching: [
      .keyDown, .flagsChanged, .gesture, .leftMouseDown, .rightMouseDown,
    ]) { [weak self] e in
      guard let self else { return e }
      if self.busy && e.window === self.panel
        && (e.type == .leftMouseDown || e.type == .rightMouseDown || e.type == .keyDown)
      {
        self.cover?.makeKeyAndOrderFront(nil)
        return nil
      }
      if e.type == .rightMouseDown { self.board.cancelHold() }
      if e.type == .gesture { self.track(e) }
      if e.type == .keyDown && self.recording && self.preferences?.isKeyWindow == true {
        return self.record(e)
      }
      if self.panel.isVisible && !self.busy && self.panel.isKeyWindow {
        if e.type == .keyDown && self.board.key(e) { return nil }
        if e.type == .flagsChanged {
          self.board.option = e.modifierFlags.contains(
            self.lib.p.uninstall == 1 ? .option : .command)
          self.board.grid.needsDisplay = true
        }
        if (e.type == .leftMouseDown || e.type == .rightMouseDown) && self.preferences != nil
          && e.window == self.preferences
        {
          self.dismiss()
        }
      }
      return e
    }
    outside = NSEvent.addGlobalMonitorForEvents(matching: [
      .leftMouseDown, .rightMouseDown, .otherMouseDown,
    ]) { [weak self] _ in
      if let self, self.panel.isVisible && !self.busy && NSApp.modalWindow == nil { self.dismiss() }
    }
    NotificationCenter.default.addObserver(self, selector: #selector(movedPanel), name: NSWindow.didMoveNotification, object: panel)
    permissions()
    updateCornerTimer()
    Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { _ in
      MainActor.assumeIsolated { if !Launcher.shared.panel.isVisible { Library.shared.scan() } }
    }
    NSWorkspace.shared.notificationCenter.addObserver(
      self, selector: #selector(didLaunch(_:)), name: NSWorkspace.didLaunchApplicationNotification,
      object: nil)
    NotificationCenter.default.addObserver(
      self, selector: #selector(screenChanged),
      name: NSApplication.didChangeScreenParametersNotification, object: nil)
    NSWorkspace.shared.notificationCenter.addObserver(
      self, selector: #selector(screenChanged),
      name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
    lib.scan()
    #if TEST
      testRun()
    #else
      let event = NSAppleEventManager.shared().currentAppleEvent
      if event?.paramDescriptor(forKeyword: AEKeyword(keyAELaunchedAsLogInItem)) == nil {
        show()
        DispatchQueue.main.async { self.offerAccess() }
      }
      Updater.shared.schedule()
    #endif
  }
  @objc func reopen() { show() }
  @objc private func movedPanel() {
    guard !lib.p.full, !busy, panel.isVisible, let screen = panel.screen else { return }
    UserDefaults.standard.set(NSStringFromPoint(panel.frame.origin), forKey: "floatingOrigin.\(screen.localizedName)")
  }
  @objc func screenChanged() { if panel.isVisible && !busy { show() } }
  @objc func didLaunch(_ n: Notification) {
    if let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
      let id = app.bundleIdentifier
    {
      lib.used(id)
    }
  }
  func applicationDidBecomeActive(_ notification: Notification) {
    if panel != nil { permissions() }
  }
  func applicationDidResignActive(_ notification: Notification) {
    if panel?.isVisible == true && !busy && NSApp.modalWindow == nil { dismiss() }
  }
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    if !busy { toggle() }
    return true
  }
  func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
    let m = NSMenu()
    var ids = lib.apps.keys.filter { !lib.layout.hidden.contains($0) }.sorted {
      lib.less($0, $1, lib.p.dockMenu == 1 ? 3 : 1)
    }
    if lib.p.dockMenu == 1 { ids = Array(ids.prefix(12)) }
    if lib.p.dockMenu != 2 {
      for id in ids {
        let item = m.add(lib.name(id)) { self.launch(id) }
        if let img = lib.icon(id).copy() as? NSImage {
          img.size = NSMakeSize(18, 18)
          item.image = img
        }
      }
      m.split()
    }
    m.add("Mở Sixtwo Launch") { self.show() }
    m.add("Cài đặt…") { self.settings() }
    return m
  }
  @objc func statusClicked() {
    if NSApp.currentEvent?.type == .rightMouseUp || NSEvent.modifierFlags.contains(.control) {
      if let button = status.button {
        board.mainMenu().popUp(
          positioning: nil, at: NSPoint(x: 0, y: button.bounds.height), in: button)
      }
    } else {
      toggle()
    }
  }
  func sync() {
    let p = lib.p
    status.isVisible = p.status != 4
    status.button?.image = statusImage(p.status)
    if p.dock != dockActive {
      dockActive = p.dock
      NSApp.setActivationPolicy(p.dock ? .regular : .accessory)
    }
    NSApp.applicationIconImage = appIcon
  }
  private(set) lazy var appIcon: NSImage = {
    if let url = Bundle.main.url(forResource: "Sixtwo Launch", withExtension: "icns"),
      let image = NSImage(contentsOf: url)
    {
      return image
    }
    return NSApp.applicationIconImage
  }()
  func display() -> NSScreen? {
    let screens = NSScreen.screens
    switch lib.p.screen {
    case 1: return screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? screens.first
    case 2: return NSScreen.main ?? screens.first
    case 3:
      return screens.max {
        ($0.visibleFrame.minY - $0.frame.minY) < ($1.visibleFrame.minY - $1.frame.minY)
      } ?? screens.first
    default: return screens.first
    }
  }
  func toggle() {
    guard !busy && NSApp.modalWindow == nil else { return }
    if closing {
      show()
    } else if panel.isVisible {
      dismiss()
    } else {
      show()
    }
  }
  func show() {
    guard let screen = display(), !busy else { return }
    if closing {
      cornerTransition(opening: true)
      panel.makeKeyAndOrderFront(nil)
      NSApp.activate(ignoringOtherApps: true)
      board.syncCaret()
      return
    }
    let appearing = !panel.isVisible
    let p = lib.p
    let full = p.full
    if !appearing && Date().timeIntervalSince(lastScan) > 8 {
      lastScan = Date()
      lib.scan()
    }
    if Date().timeIntervalSince(closed) > Double(times[p.reset]) { board.page = 0 }
    let area = screen.visibleFrame
    let size = NSMakeSize(min(844, area.width - 20), min(690, area.height - 20))
    var rect =
      full
      ? screen.frame
      : NSMakeRect(
        round(area.midX - size.width / 2), round(area.midY - size.height / 2), size.width,
        size.height)
    if !full, let pos = UserDefaults.standard.string(forKey: "floatingOrigin.\(screen.localizedName)") {
      let point = NSPointFromString(pos)
      rect.origin.x = max(area.minX, min(point.x, area.maxX - size.width))
      rect.origin.y = max(area.minY, min(point.y, area.maxY - size.height))
    }
    panel.isMovable = !full
    panel.level = full && p.hideDock ? .popUpMenu : .floating
    panel.hasShadow = !full
    transitionID += 1
    closing = false
    margin?.orderOut(nil)
    panel.alphaValue = appearing ? 0 : 1
    panel.setFrame(rect, display: false)
    let key = SurfaceKey(
      size: rect.size, prefs: p, screen: screen,
      reduced: NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency,
      contrast: NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast)
    if key != surfaceKey || surface == nil || board.window !== panel {
      surfaceKey = key
      let container = Backdrop(frame: NSRect(origin: .zero, size: rect.size))
      container.wantsLayer = true
      addBackground(to: container, on: screen)
      panel.appearance = NSAppearance(named: .darkAqua)
      board.removeFromSuperview()
      board.frame = container.bounds
      container.addSubview(board)
      surface = container
      panel.contentView = container
    } else if full && p.wallpaper, let wallpaperLayer {
      desktop.prepare(screen, in: wallpaperLayer)
    }
    board.begin()
    panel.animationBehavior = .none
    panel.isMovableByWindowBackground = !full
    // Commit the first grid frame before the zoom starts.
    if appearing { surface?.displayIfNeeded() }
    panel.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
    if full && p.hideDock { NSApp.presentationOptions = [.autoHideDock, .autoHideMenuBar] }
    panel.makeFirstResponder(board.field)
    board.syncCaret()
    if appearing { cornerTransition(opening: true) }
  }
  func dismiss() {
    guard panel.isVisible, !closing else { return }
    board.cancelHold()
    cornerTransition(opening: false)
  }
  func hide() {
    guard panel.isVisible else { return }
    board.cancelHold()
    board.motion.reset()
    board.clearFolderMotion()
    lib.stopWarming()
    board.editing = false
    board.grid.session?.end(cancel: true)
    if board.folder != nil || board.filtered { board.page = board.homePage }
    transitionID += 1
    closing = false
    margin?.orderOut(nil)
    panel.orderOut(nil)
    surface?.layer?.removeAnimation(forKey: "corner")
    panel.alphaValue = 1
    closed = Date()
    NSApp.presentationOptions = []
  }
  func launch(_ id: String) {
    guard let item = lib.apps[id] else { return }
    if NSRunningApplication.runningApplications(withBundleIdentifier: id).count > 0 { lib.used(id) }
    dismiss()
    NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: item.path), configuration: .init())
    { _, error in
      if let error {
        DispatchQueue.main.async {
          self.alert("Không mở được \(item.name)", error.localizedDescription)
          self.lib.scan()
        }
      }
    }
  }
  func settings() {
    dismiss()
    NSApp.activate(ignoringOtherApps: true)
    if preferences == nil {
      let w = NSWindow(
        contentRect: NSMakeRect(0, 0, 400, 630),
        styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
      w.isReleasedWhenClosed = false
      w.titleVisibility = .hidden
      w.titlebarAppearsTransparent = true
      w.title = "Cài đặt Sixtwo Launch"
      w.appearance = NSAppearance(named: .aqua)
      w.backgroundColor = .white
      w.isMovableByWindowBackground = true
      w.contentView = NSHostingView(
        rootView: Preferences(lib: lib).environment(\.locale, Locale(identifier: "vi"))
          .ignoresSafeArea())
      w.center()
      preferences = w
    }
    preferences?.makeKeyAndOrderFront(nil)
  }
  func alert(_ title: String, _ details: String = "") {
    let a = NSAlert()
    a.icon = appIcon
    a.messageText = title
    a.informativeText = details
    a.addButton(withTitle: "Đóng")
    a.runModal()
  }
  func confirm(_ title: String, _ details: String, _ button: String) -> Bool {
    let a = NSAlert()
    a.icon = appIcon
    a.messageText = title
    a.informativeText = details
    a.addButton(withTitle: button)
    a.addButton(withTitle: "Hủy")
    return a.runModal() == .alertFirstButtonReturn
  }
  func finder(_ path: String, info: Bool = false) {
    let safe = path.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(
      of: "\"", with: "\\\"")
    let line =
      info
      ? "open information window of f"
      : "select f\n delay 0.2\n tell application \"System Events\" to keystroke \"t\" using {control down, command down, shift down}"
    let script =
      "set f to POSIX file \"\(safe)\" as alias\ntell application \"Finder\"\nactivate\n\(line)\nend tell"
    dismiss()
    var err: NSDictionary?
    NSAppleScript(source: script)?.executeAndReturnError(&err)
    if err != nil {
      NSWorkspace.shared.selectFile(path, inFileViewerRootedAtPath: "")
      alert(
        info ? "Nhấn ⌘I trong Finder để xem thông tin." : "Kéo ứng dụng đã chọn từ Finder vào Dock."
      )
    }
  }
  func updateCornerTimer() {
    if lib.p.corner == 0 {
      cornerTimer?.invalidate()
      cornerTimer = nil
      inside = false
      cornerSince = nil
    } else if cornerTimer == nil {
      cornerTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 50, repeats: true) { _ in
        MainActor.assumeIsolated { Launcher.shared.corner() }
      }
    }
  }
  func corner() {
    guard lib.p.corner != 0 else {
      inside = false
      cornerSince = nil
      return
    }
    sampleCorner(NSEvent.mouseLocation, now: ProcessInfo.processInfo.systemUptime)
  }
  func sampleCorner(_ pt: NSPoint, now: TimeInterval) {
    let c = lib.p.corner
    guard c != 0, !busy, preferences?.isKeyWindow != true, NSApp.modalWindow == nil,
      NSEvent.pressedMouseButtons == 0
    else {
      cornerSince = nil
      return
    }
    let distance =
      NSScreen.screens.reduce(CGFloat.infinity) { nearest, s in
        let r = s.frame
        return min(nearest, max(
          abs(pt.x - (c % 2 == 1 ? r.minX : r.maxX)), abs(pt.y - (c <= 2 ? r.maxY : r.minY))))
      }
    if distance > 14 { inside = false }
    guard distance < 4, !inside else {
      cornerSince = nil
      return
    }
    guard let t = cornerSince else {
      cornerSince = now
      return
    }
    guard now - t >= 0.032 else { return }
    inside = true
    cornerSince = nil
    toggle()
  }
  var onRecord: (() -> Void)?
  func record(_ e: NSEvent) -> NSEvent? {
    let previous = lib.p
    let flags = e.modifierFlags
    var mods = 0
    var s = ""
    for (f, m, t) in [
      (NSEvent.ModifierFlags.control, controlKey, "⌃"), (.option, optionKey, "⌥"),
      (.shift, shiftKey, "⇧"), (.command, cmdKey, "⌘"),
    ] where flags.contains(f) {
      mods |= m
      s += t
    }
    if e.keyCode == 51 || e.keyCode == 117 {
      lib.p.code = -1
      lib.p.shortcut = ""
    } else if e.keyCode != 53 {
      guard mods != 0 || flags.contains(.function) else {
        NSSound.beep()
        return nil
      }
      let name = e.charactersIgnoringModifiers?.uppercased() ?? ""
      let key = name.unicodeScalars.first.map { Int($0.value) } ?? 0
      s +=
        e.keyCode == 49 ? "Dấu cách" : ((0xf704...0xf717).contains(key) ? "F\(key-0xf703)" : name)
      lib.p.mods = mods
      lib.p.code = Int(e.keyCode)
      lib.p.shortcut = s
    }
    recording = false
    onRecord?()
    if e.keyCode != 53 && !shortcut.change(to: .init(lib.p.code, lib.p.mods)) {
      lib.p = previous
      alert("Phím tắt đang được sử dụng.", "Sixtwo Launch giữ phím tắt trước đó. Hãy chọn tổ hợp khác.")
    }
    return nil
  }
  func offerAccess() {
    let key = "accessSetup.v1"
    guard !UserDefaults.standard.bool(forKey: key) else { return }
    UserDefaults.standard.set(true, forKey: key)
    let alert = NSAlert()
    alert.messageText = "Thiết lập Sixtwo Launch"
    alert.informativeText = "Finder giúp chuyển ứng dụng vào Thùng rác. Trợ năng hỗ trợ phím tắt và cử chỉ. Bạn có thể đổi quyền trong Cài đặt hệ thống của macOS."
    let finder = NSButton(checkboxWithTitle: "Cho Sixtwo Launch yêu cầu Finder hỗ trợ", target: nil, action: nil)
    let control = NSButton(checkboxWithTitle: "Trợ năng cho phím tắt và cử chỉ", target: nil, action: nil)
    finder.state = .on
    control.isEnabled = !AXIsProcessTrusted()
    control.state = control.isEnabled ? .on : .off
    let stack = NSStackView(views: control.isEnabled ? [finder, control] : [finder])
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.frame.size = NSSize(width: 320, height: 52)
    alert.accessoryView = stack
    alert.addButton(withTitle: "Tiếp tục")
    alert.addButton(withTitle: "Để sau")
    guard alert.runModal() == .alertFirstButtonReturn else { return }
    if finder.state == .on { requestFinderAccess(thenControl: control.state == .on) }
    else if control.state == .on { requestControl() }
  }
  func requestControl() {
    _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    permissions()
  }
  func requestFinderAccess(thenControl: Bool = false) {
    Task {
      let result = await Task.detached {
        let finder = NSAppleEventDescriptor(bundleIdentifier: "com.apple.finder")
        return AEDeterminePermissionToAutomateTarget(finder.aeDesc, typeWildCard, typeWildCard, true)
      }.value
      if result != noErr { alert("Finder chưa được cấp quyền", "Sixtwo Launch vẫn có thể gỡ ứng dụng mà tài khoản của bạn được phép di chuyển.") }
      if thenControl { requestControl() }
    }
  }
  func permissions() {
    if let tap {
      CGEvent.tapEnable(tap: tap, enable: false)
      CFMachPortInvalidate(tap)
      self.tap = nil
      source = nil
    }
    if let gesture {
      NSEvent.removeMonitor(gesture)
      self.gesture = nil
    }
    guard AXIsProcessTrusted() else { return }
    if lib.p.f4 {
      let mask: CGEventMask =
        (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue)
      if let t = CGEvent.tapCreate(
        tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
        eventsOfInterest: mask,
        callback: { _, type, event, _ in
          if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            DispatchQueue.main.async { Launcher.shared.permissions() }
          } else if event.getIntegerValueField(.keyboardEventKeycode) == 118 {
            if type == .keyDown && event.getIntegerValueField(.keyboardEventAutorepeat) == 0 {
              DispatchQueue.main.async { Launcher.shared.toggle() }
            }
            return nil
          }
          return Unmanaged.passUnretained(event)
        }, userInfo: nil)
      {
        tap = t
        source = CFMachPortCreateRunLoopSource(nil, t, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: t, enable: true)
      }
    }
    if lib.p.pinch != 0 {
      gesture = NSEvent.addGlobalMonitorForEvents(matching: .gesture) { [weak self] e in
        self?.track(e)
      }
    }
  }
  func track(_ e: NSEvent) {
    guard lib.p.pinch != 0 else { return }
    let touches = e.allTouches().filter { $0.phase != .ended && $0.phase != .cancelled }
    let n = CGFloat(touches.count)
    guard lib.p.pinch == 1 ? n == 3 : (lib.p.pinch == 2 ? n == 4 || n == 5 : n == 5) else {
      span = 0
      if n < 2 { latched = false }
      return
    }
    let x = touches.reduce(0.0) { $0 + $1.normalizedPosition.x } / n
    let y = touches.reduce(0.0) { $0 + $1.normalizedPosition.y } / n
    let radius =
      touches.reduce(0.0) { $0 + hypot($1.normalizedPosition.x - x, $1.normalizedPosition.y - y) }
      / n
    if span == 0 { span = radius }
    if !latched && Date().timeIntervalSince(lastPinch) > 0.55
      && (radius < span * 0.68 || (panel.isVisible && radius > span * 1.42))
    {
      toggle()
      latched = true
      lastPinch = Date()
    }
  }
}

final class Backdrop: NSView {
  override func hitTest(_ point: NSPoint) -> NSView? {
    if let content = subviews.last, !content.frame.contains(convert(point, from: superview)) {
      return self
    }
    return super.hitTest(point)
  }
  override func mouseDown(with event: NSEvent) {
    Launcher.shared.board.marginDown(event)
  }
  override func mouseDragged(with event: NSEvent) { Launcher.shared.board.marginDrag(event) }
  override func mouseUp(with event: NSEvent) { Launcher.shared.board.marginUp(event) }
  override func menu(for event: NSEvent) -> NSMenu? { Launcher.shared.board.mainMenu() }
}
