import AppKit
import SwiftUI

@MainActor final class Action: NSMenuItem {
  let block: () -> Void
  init(_ title: String, _ symbol: String?, _ block: @escaping () -> Void) {
    self.block = block
    super.init(title: title, action: #selector(fire), keyEquivalent: "")
    target = self
    if let symbol { image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
  }
  required init(coder: NSCoder) { fatalError() }
  @objc func fire() { block() }
}
@MainActor extension NSMenu {
  @discardableResult func add(
    _ title: String, _ symbol: String? = nil, _ action: @escaping () -> Void
  ) -> NSMenuItem {
    let item = Action(title, symbol, action)
    addItem(item)
    return item
  }
  func sub(_ title: String, _ symbol: String? = nil) -> NSMenu {
    let menu = NSMenu()
    let item = add(title, symbol) {}
    item.submenu = menu
    return menu
  }
  func split() { addItem(.separator()) }
}
final class Panel: NSPanel {
  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { true }
}
final class Pages: NSScrollView {
  var wheel: ((NSEvent) -> Bool)?
  var receivesInput = true
  override func hitTest(_ point: NSPoint) -> NSView? {
    receivesInput ? super.hitTest(point) : nil
  }
  override func scrollWheel(with e: NSEvent) { if wheel?(e) != true { super.scrollWheel(with: e) } }
}
class Flipped: NSView { override var isFlipped: Bool { true } }
final class Header: Flipped {
  override var mouseDownCanMoveWindow: Bool { false }
  override func hitTest(_ point: NSPoint) -> NSView? {
    let hit = super.hitTest(point)
    if let board = superview as? Board, board.folder != nil, hit != nil, hit !== board.back {
      return self
    }
    return hit
  }
  override func mouseDown(with e: NSEvent) {
    if let board = superview as? Board, board.folder != nil {
      board.goBack()
    } else if !Library.shared.p.full {
      window?.performDrag(with: e)
    }
  }
}
final class SheetSurface: Flipped {
  override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
final class Board: Flipped, NSTextFieldDelegate {
  let lib = Library.shared
  let sheet = SheetSurface(), heading = NSTextField(labelWithString: "")
  var homeOffset = NSPoint.zero
  var folderOrigin = NSPoint.zero
  override var mouseDownCanMoveWindow: Bool { false }
  var marginOrigin: NSPoint?
  var hold: Timer?, finger: NSPoint?, consumed = false, marginStart = NSPoint.zero
  override func mouseDown(with event: NSEvent) { marginDown(event) }
  override func mouseDragged(with event: NSEvent) { marginDrag(event) }
  override func mouseUp(with event: NSEvent) { marginUp(event) }
  override func menu(for event: NSEvent) -> NSMenu? { mainMenu() }
  func blank() {
    if editing {
      esc()
      return
    }
    if folder != nil {
      goBack()
    } else if !selection.isEmpty || editing {
      esc()
    } else if lib.p.closeEmpty {
      Launcher.shared.dismiss()
    }
  }
  let motion = PageMotion()
  var interactionActive: Bool {
    grid.session != nil || motion.engaged || scroller.layer?.animation(forKey: "folderZoom") != nil
      || Launcher.shared.surface?.layer?.animation(forKey: "corner") != nil
  }
  private var dotButtons = [NSButton]()
  var folderMotionID = 0
  var exitingFolder: String?
  var reserveScroller = Pages()
  let reserveGrid = Grid()
  var lastChrome: ChromeState?
  var chips = [NSButton]()
  var category: AppGroup?
  let glow = CaretLight()
  var filtered: Bool { category != nil || !query.isEmpty }
  var scroller = Pages()
  let grid = Grid()
  let field = NSTextField(), header = Header(),
    dots = Flipped(), back = NSButton(), more = NSButton()
  var page = 0, pages = 1, homePage = 0, folder: String?, lastWheel = 0.0
  var query: String { field.stringValue }
  var paged: Bool { !lib.p.scroll && query.isEmpty }
  var capacity: Int { lib.p.capacity }
  var list = [String]()
  var selection = Set<String>(), focus: String?, option = false
  var editing = false {
    didSet {
      guard editing != oldValue else { return }
      cancelHold()
      more.image =
        editing ? symbol("checkmark.circle.fill", "Xong") : symbol("ellipsis", "Tùy chọn")
      grid.syncTiles()
      grid.updateAccessibility()
    }
  }
  private(set) var visible = [String]()
  var selected: [String] { list.filter { selection.contains($0) } }
  override init(frame: NSRect) {
    super.init(frame: frame)
    wantsLayer = true
    sheet.wantsLayer = true
    sheet.layer?.cornerRadius = 29
    sheet.layer?.cornerCurve = .continuous
    sheet.layer?.borderWidth = 0.5
    addSubview(sheet)
    header.wantsLayer = true
    addSubview(header)
    heading.alignment = .center
    heading.font = .systemFont(ofSize: 16, weight: .medium)
    heading.lineBreakMode = .byTruncatingTail
    header.addSubview(heading)
    addSubview(scroller)
    addSubview(dots)
    for (scroll, pageGrid) in [(scroller, grid), (reserveScroller, reserveGrid)] {
      pageGrid.board = self
      pageGrid.allowedTouchTypes = [.indirect]
      pageGrid.wantsRestingTouches = true
      pageGrid.wantsLayer = true
      pageGrid.clipsToBounds = false  // The clip view clips both pages as one strip.
      scroll.wantsLayer = true
      scroll.contentView.wantsLayer = true
      scroll.contentView.layer?.masksToBounds = true
      scroll.drawsBackground = false
      scroll.documentView = pageGrid
      scroll.verticalScrollElasticity = .automatic
      scroll.wheel = { [weak self] e in self?.wheel(e) ?? true }
    }
    reserveScroller.isHidden = true
    addSubview(reserveScroller, positioned: .below, relativeTo: sheet)
    field.isBordered = false
    field.drawsBackground = false
    field.focusRingType = .none
    field.font = .systemFont(ofSize: 22, weight: .medium)
    field.textColor = .labelColor
    field.delegate = self
    field.usesSingleLineMode = true
    field.cell?.isScrollable = true
    field.setAccessibilityLabel("Tìm ứng dụng")
    for b in [back, more] {
      b.isBordered = false
      b.imagePosition = .imageOnly
      b.contentTintColor = .secondaryLabelColor
      b.target = self
      header.addSubview(b)
    }
    header.addSubview(field)
    more.action = #selector(pop)
    back.action = #selector(goBack)
    more.image = symbol("ellipsis", "Tùy chọn")
    installGroups()
    refresh()
  }
  required init?(coder: NSCoder) { fatalError() }
  func symbol(_ name: String, _ label: String) -> NSImage? {
    NSImage(systemSymbolName: name, accessibilityDescription: label)?.withSymbolConfiguration(
      .init(pointSize: 20, weight: .medium))
  }
  override func scrollWheel(with event: NSEvent) {
    if !wheel(event) { scroller.scrollWheel(with: event) }
  }
  func begin() {
    grid.session?.end(cancel: true)
    motion.reset()
    category = nil
    clearFolderMotion()
    field.stringValue = ""
    folder = nil
    selection = []
    editing = false
    option = false
    focus = nil
    grid.searching = false
    scroller.contentView.scroll(to: .zero)
    refresh()
    window?.makeFirstResponder(field)
    syncCaret()
  }
  func refresh() {
    motion.reset()
    grid.finishLanding()
    if let folder, lib.children(folder).isEmpty {
      self.folder = nil
      page = homePage
    }
    let w = bounds.width
    let h = bounds.height
    let full = lib.p.full
    let opened = folder != nil
    let metrics = LauncherMetrics(bounds.size, full: full)
    setUpChrome(metrics)
    if let category, !opened {
      let matches =
        query.isEmpty
        ? lib.list().flatMap { lib.layout.groups[$0] == nil ? [$0] : lib.children($0) }
        : lib.list(query)
      list = matches.filter { id in lib.apps[id].map(AppGroup.group) == category }
    } else {
      list = lib.list(query, folder)
    }
    pages = paged ? max(1, (list.count + capacity - 1) / capacity) : 1
    if grid.session?.canExtend == true { pages += 1 }
    page = min(max(0, page), pages - 1)
    visible = paged ? Array(list.dropFirst(page * capacity).prefix(capacity)) : list
    if !selection.isEmpty { selection.formIntersection(list) }
    if let focus, !list.contains(focus) { self.focus = nil }
    let y =
      (opened || !query.isEmpty)
      ? metrics.body.minY + 10 : (chips.last?.frame.maxY ?? metrics.body.minY) + 9
    let foot: CGFloat = full ? max(38, round(h * 0.06)) : 30
    let height = max(44, h - y - foot)
    let width = full ? min(w, w * CGFloat(lib.p.cols) / CGFloat(lib.p.cols + 1) + 42) : w
    scroller.frame = NSMakeRect((w - width) / 2, y, width, height)
    if scroller.hasVerticalScroller == paged { scroller.hasVerticalScroller = !paged }
    scroller.scrollerStyle = .overlay
    scroller.autohidesScrollers = true
    grid.cw = (width - 42) / CGFloat(lib.p.cols)
    grid.ch = paged ? height / CGFloat(lib.p.rows) : max(86, min(122, grid.cw * 0.95))
    grid.side = min(
      lib.p.full ? 90 : 76, grid.cw * 0.83,
      lib.p.hideNames ? grid.ch * 0.91 : max(12, min(grid.ch - 28, grid.ch * 0.74)))
    grid.frame = NSMakeRect(
      0, 0, width, max(height, ceil(CGFloat(visible.count) / CGFloat(lib.p.cols)) * grid.ch))
    grid.needsDisplay = true
    grid.syncTiles()
    // A newly opened folder can land under a stationary pointer.
    // Only ask AppKit for hover labels in icon-only mode.
    let tooltipBounds = lib.p.hideNames ? grid.bounds : .zero
    if tooltipBounds != grid.tooltipBounds {
      grid.removeAllToolTips()
      if !tooltipBounds.isEmpty {
        grid.addToolTip(tooltipBounds, owner: grid, userData: nil)
      }
      grid.tooltipBounds = tooltipBounds
    }
    grid.updateAccessibility()
    syncPageControls()
  }
  private func syncPageControls() {
    let w = bounds.width, h = bounds.height
    let n = pages > 1 ? max(0, min(pages, Int(w / 18) - 2)) : 0
    let start = min(max(0, page - n / 2), pages - n)
    while dotButtons.count < n {
      let b = NSButton(
        image: NSImage(systemSymbolName: "circle.fill", accessibilityDescription: nil)!,
        target: self, action: #selector(dot(_:)))
      b.isBordered = false
      b.symbolConfiguration = .init(pointSize: 7, weight: .regular)
      b.frame = NSMakeRect(CGFloat(dotButtons.count) * 16, 0, 16, 23)
      dots.addSubview(b)
      dotButtons.append(b)
    }
    for (j, b) in dotButtons.enumerated() {
      b.isHidden = j >= n
      if j >= n { continue }
      b.tag = start + j
      b.setAccessibilityLabel("Trang \(b.tag+1)")
      b.contentTintColor = b.tag == page ? .white : .white.withAlphaComponent(0.38)
    }
    dots.frame = NSMakeRect(w / 2 - CGFloat(n) * 8, h - 30, CGFloat(n) * 16, 23)
    dots.isHidden = n == 0
    if window != nil { Launcher.shared.syncMargin() }
    if !grid.dragging {
      let leading =
        paged ? 0 : max(0, Int(scroller.contentView.bounds.minY / max(grid.ch, 1)) * lib.p.cols)
      let primary = Array(visible.dropFirst(leading).prefix(capacity))
      let next = paged ? (page + 1) * capacity : leading + capacity
      let prior = paged ? max(0, page - 1) * capacity : max(0, leading - capacity)
      let ahead =
        Array(list.dropFirst(next).prefix(capacity)) + Array(list.dropFirst(prior).prefix(capacity))
      lib.gridIcons.prepare(primary, ahead: ahead, library: lib)
    }
  }
  @objc func dot(_ b: NSButton) { turn(b.tag) }
  func turn(_ n: Int, animate: Bool = true, settledSwipe: Bool = false) {
    guard n >= 0, n < pages, n != page else { return }
    let delta = n - page
    if animate && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
      grid.wantsLayer = true
      grid.displayIfNeeded()
      let slide = CATransition()
      slide.type = .push
      slide.subtype = delta > 0 ? .fromRight : .fromLeft
      slide.duration = 0.29
      slide.timingFunction = CAMediaTimingFunction(controlPoints: 0.25, 0.78, 0.27, 1)
      grid.layer?.add(slide, forKey: "slide")
    }
    page = n
    focus = nil
    if settledSwipe && paged && !motion.engaged && grid.session == nil {
      // A settled swipe changes the slice, not the library, search or layout.
      visible = Array(list.dropFirst(page * capacity).prefix(capacity))
      grid.syncTiles()
      grid.updateAccessibility()
      syncPageControls()
    } else {
      refresh()
    }
    grid.session?.enteredPage()
    grid.displayIfNeeded()
  }
  func controlTextDidChange(_ obj: Notification) {
    if !query.isEmpty && category != nil {
      category = nil
      page = homePage
    }
    if !query.isEmpty && folder != nil {
      folder = nil
      page = homePage
    }
    selection = []
    focus = nil
    scroller.contentView.scroll(to: .zero)
    if !query.isEmpty && paged == false && !grid.searching { homePage = page }
    grid.searching = !query.isEmpty
    if query.isEmpty { page = homePage }
    refresh()
    if !query.isEmpty {
      focus = list.first
      grid.needsDisplay = true
    }
  }
  @objc func pop() {
    if editing {
      esc()
      return
    }
    mainMenu().popUp(positioning: nil, at: NSPoint(x: -155, y: more.bounds.height), in: more)
  }
  @objc func goBack() {
    if let oldFolder = folder {
      let animated = switchFolderPlane(opening: false)
      exitingFolder = animated ? oldFolder : nil
      folder = nil
      page = homePage
      selection = []
      focus = nil
      editing = false
      refresh()
      scroller.contentView.scroll(to: homeOffset)
      scroller.reflectScrolledClipView(scroller.contentView)
      if animated {
        // Layout or scroll position can change while a folder is open.
        if let index = visible.firstIndex(of: oldFolder) {
          let icon = grid.icon(index)
          let center = convert(NSPoint(x: icon.midX, y: icon.midY), from: grid)
          if scroller.frame.contains(center) { folderOrigin = center }
        }
        folderMotion(opening: false, reversing: true)
      }
    }
    window?.makeFirstResponder(field)
    syncCaret()
  }
  func esc() {
    if !selection.isEmpty || editing {
      selection = []
      editing = false
      grid.needsDisplay = true
    } else if !query.isEmpty {
      field.stringValue = ""
      controlTextDidChange(Notification(name: NSText.didChangeNotification))
    } else if category != nil {
      filterGroup(chips[category!.rawValue])
    } else if folder != nil {
      goBack()
    } else {
      Launcher.shared.dismiss()
    }
  }
  func key(_ e: NSEvent) -> Bool {
    cancelHold()
    if let drag = grid.session {
      switch e.keyCode {
      case 53:
        drag.end(cancel: true)
        grid.cancelled = true
      case 123, 116: turn(page - 1, animate: false)
      case 124, 121: turn(page + 1, animate: false)
      default: break
      }
      return true
    }
    let cmd = e.modifierFlags.contains(.command)
    if cmd {
      switch e.charactersIgnoringModifiers {
      case ",":
        Launcher.shared.settings()
        return true
      case "q":
        NSApp.terminate(nil)
        return true
      case "w":
        Launcher.shared.dismiss()
        return true
      case "a" where query.isEmpty:
        selection = Set(visible.filter { !$0.isEmpty })
        grid.needsDisplay = true
        return true
      case "z" where query.isEmpty:
        lib.undo()
        return true
      case "r":
        lib.scan()
        return true
      default: return false
      }
    }
    if (field.currentEditor() as? NSTextView)?.hasMarkedText() == true { return false }
    switch e.keyCode {
    case 53: esc()
    case 36, 76:
      if let id = focus ?? selected.first ?? visible.first(where: { !$0.isEmpty }) { activate(id) }
    case 116, 121: turn(page + (e.keyCode == 116 ? -1 : 1), animate: false)
    case 123...126:
      let jump = [-1, 1, lib.p.cols, -lib.p.cols][Int(e.keyCode) - 123]
      if focus == nil && abs(jump) == 1 && pages > 1 {
        turn(page + jump, animate: false)
        return true
      }
      let f = focus.flatMap { list.firstIndex(of: $0) }
      var i = f.map { $0 + jump } ?? page * capacity
      while list.indices.contains(i) && list[i].isEmpty { i += jump > 0 ? 1 : -1 }
      if list.indices.contains(i) {
        if paged { turn(i / capacity, animate: false) }
        focus = list[i]
        grid.scrollToVisible(grid.cell(paged ? i % capacity : i))
        grid.needsDisplay = true
      }
    default: return false
    }
    return true
  }
  func activate(_ id: String) {
    if lib.layout.groups[id] != nil {
      let reversing = exitingFolder == id
      grid.down = nil
      grid.needsDisplay = true
      homeOffset = scroller.contentView.bounds.origin
      if let index = visible.firstIndex(of: id) {
        let r = grid.icon(index)
        folderOrigin = convert(NSPoint(x: r.midX, y: r.midY), from: grid)
      } else {
        folderOrigin = NSPoint(x: bounds.midX, y: bounds.midY)
      }
      let animated = switchFolderPlane(opening: true)
      exitingFolder = nil
      homePage = page
      page = 0
      folder = id
      selection = []
      focus = nil
      scroller.contentView.scroll(to: .zero)
      refresh()
      if animated { folderMotion(opening: true, reversing: reversing) }
    } else {
      Launcher.shared.launch(id)
    }
  }
  func rename(_ id: String) {
    let a = NSAlert()
    a.messageText = "Đổi tên"
    a.addButton(withTitle: "Lưu")
    a.addButton(withTitle: "Hủy")
    let input = NSTextField(string: lib.name(id))
    input.frame = NSMakeRect(0, 0, 260, 25)
    a.accessoryView = input
    a.window.initialFirstResponder = input
    if a.runModal() == .alertFirstButtonReturn {
      let text = input.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
      var v = lib.layout
      if !text.isEmpty { v.names[id] = text } else if lib.apps[id] != nil { v.names[id] = nil }
      lib.commit(v)
    }
  }
  func group(_ ids: [String]) {
    var v = lib.layout
    v.combine(ids, title: "Chưa đặt tên")
    lib.commit(v)
    selection = []
    if let id = v.order.last { rename(id) }
  }
  func actions(_ id: String) -> NSMenu {
    let m = NSMenu()
    let ids = selection.contains(id) ? selected : [id]
    let flat = ids.flatMap { lib.layout.groups[$0] ?? [$0] }
    m.add("Mở", "arrow.up.forward.app") { self.activate(id) }
    m.add("Đổi tên…", "pencil") { self.rename(id) }
    if let a = lib.apps[id] {
      m.add("Hiển thị trong Finder", "folder") {
        NSWorkspace.shared.selectFile(a.path, inFileViewerRootedAtPath: "")
      }
      m.add("Lấy thông tin", "info.circle") { Launcher.shared.finder(a.path, info: true) }
      m.add("Thêm vào Dock", "dock.rectangle") { Launcher.shared.finder(a.path) }
    } else {
      m.add("Tách thư mục", "square.grid.2x2") {
        self.lib.ungroup(id)
        self.selection = []
      }
    }
    m.split()
    if ids.count > 1 {
      m.add("Tạo thư mục từ \(ids.count) mục", "folder.badge.plus") { self.group(ids) }
    }
    let move = m.sub("Di chuyển đến", "arrow.right.square")
    if folder != nil || !query.isEmpty {
      move.add("Lưới chính") {
        self.lib.move(ids)
        self.selection = []
      }
    }
    if !filtered {
      let main = lib.list()
      let count = max(1, (main.count + capacity - 1) / capacity)
      for i in 0...count {
        move.add(i == count ? "Trang mới" : "Trang \(i+1)") {
          let plan = Placement(base: main, ids: ids, size: self.capacity, sparse: true)
          self.lib.place(plan.arranged(at: i * self.capacity), usePages: true)
          if self.folder != nil { self.goBack() }
          self.selection = []
          self.turn(i)
        }
      }
    }
    if ids.allSatisfy({ lib.apps[$0] != nil }) {
      move.split()
      for k in lib.layout.order where lib.layout.groups[k] != nil && folder != k {
        move.add(lib.name(k), "folder") {
          self.lib.move(ids, into: k)
          self.selection = []
        }
      }
      move.add("Thư mục mới…", "folder.badge.plus") { self.group(ids) }
    }
    let hidden = lib.layout.hidden.contains(id)
    m.add(
      hidden ? "Hiện lại" : "Ẩn \(ids.count>1 ? "\(ids.count) mục":"")",
      hidden ? "eye" : "eye.slash"
    ) {
      var v = self.lib.layout
      if hidden { v.hidden.subtract(flat) } else { v.hidden.formUnion(flat) }
      self.lib.commit(v)
      self.selection = []
    }
    if Launcher.shared.removable(id) {
      m.split()
      m.add("Gỡ cài đặt", "trash") { Launcher.shared.remove(id) }
    }
    return m
  }
  func mainMenu() -> NSMenu {
    let m = NSMenu()
    m.add("Cài đặt…", "gearshape") { Launcher.shared.settings() }.keyEquivalent = ","
    m.add(lib.p.full ? "Cửa sổ" : "Toàn màn hình", "arrow.up.left.and.arrow.down.right") {
      self.lib.p.full.toggle()
      Launcher.shared.show()
    }
    let sort = m.sub("Sắp xếp theo", "arrow.up.arrow.down")
    for i in sortTitles.indices {
      sort.add(sortTitles[i]) { self.lib.p.sort = i }.state = lib.p.sort == i ? .on : .off
    }
    if !selection.isEmpty || !lib.history.isEmpty || editing { m.split() }
    if !selection.isEmpty {
      m.add("Tạo thư mục từ \(selection.count) mục…", "folder.badge.plus") {
        self.group(self.selected)
      }
    }
    if !lib.history.isEmpty {
      m.add("Hoàn tác bố cục", "arrow.uturn.backward") { self.lib.undo() }.keyEquivalent = "z"
    }
    if editing {
      m.add("Xong", "checkmark") {
        self.editing = false
        self.grid.needsDisplay = true
      }
    }
    m.split()
    m.add("Đóng", "xmark") { Launcher.shared.dismiss() }
    m.add("Thoát Sixtwo Launch", "power") { NSApp.terminate(nil) }.keyEquivalent = "q"
    return m
  }
}
extension NSBox { func taggedFrame(width: CGFloat) { frame = NSMakeRect(0, 53, width, 5) } }

final class Grid: Flipped, NSViewToolTipOwner {
  unowned var board: Board!
  var tiles = [EditingTile]()
  var tooltipBounds = NSRect.zero
  var retainedItems: [String]?
  var badgeDown: String?
  override func touchesBegan(with event: NSEvent) {
    guard NSEvent.pressedMouseButtons == 0 else { return }
    let touches = event.touches(matching: .touching, in: self)
    guard touches.count == 1, let t = touches.first,
      index(convert(event.locationInWindow, from: nil)) != nil
    else {
      board.cancelHold()
      return
    }
    board.armHold(event, touch: t)
  }
  override func touchesMoved(with event: NSEvent) {
    guard let origin = board.finger else { return }
    let touches = event.touches(matching: .touching, in: self)
    guard touches.count == 1, let t = touches.first,
      hypot(
        (t.normalizedPosition.x - origin.x) * t.deviceSize.width,
        (t.normalizedPosition.y - origin.y) * t.deviceSize.height) < 6
    else {
      board.cancelHold()
      return
    }
  }
  override func touchesEnded(with event: NSEvent) { if board.finger != nil { board.cancelHold() } }
  override func touchesCancelled(with event: NSEvent) {
    if board.finger != nil { board.cancelHold() }
  }
  var landing = [String: MovingTile]()
  var arriving: MovingTile?
  func finishLanding() {
    guard let arriving else { return }
    arriving.removeFromSuperview()
    self.arriving = nil
    landing.values.forEach { $0.removeFromSuperview() }
    landing.removeAll()
    for tile in tiles where tile.isHidden { tile.isHidden = false }
    needsDisplay = true
  }
  var session: Reflow?
  var cancelled = false, swiped = false
  private var swipePoint = NSPoint.zero
  override var mouseDownCanMoveWindow: Bool { false }
  var cw: CGFloat = 0, ch: CGFloat = 0, side: CGFloat = 0, searching = false
  var dragOffset = NSPoint.zero, start = NSPoint.zero, point = NSPoint.zero, down: String?,
    dragging = false, box = false, initial = Set<String>()
  var lib: Library { board.lib }
  func view(
    _ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint,
    userData: UnsafeMutableRawPointer?
  ) -> String { index(point).map { lib.name(board.visible[$0]) } ?? "" }
  func cell(_ i: Int) -> NSRect {
    NSMakeRect(21 + CGFloat(i % lib.p.cols) * cw, CGFloat(i / lib.p.cols) * ch, cw, ch)
  }
  func icon(_ i: Int) -> NSRect {
    let c = cell(i)
    return NSMakeRect(
      round(c.midX - side / 2), round(c.midY - side / 2 - (lib.p.hideNames ? 0 : 9)), side, side)
  }
  func hit(_ i: Int) -> NSRect {
    let r = icon(i)
    return NSMakeRect(r.minX, r.minY, r.width, r.height + (lib.p.hideNames ? 0 : 18))
  }
  func index(_ p: NSPoint, whole: Bool = false) -> Int? {
    guard cw > 0, ch > 0, p.x >= 21, p.x < bounds.width - 21, p.y >= 0 else { return nil }
    let i = Int(p.y / ch) * lib.p.cols + Int((p.x - 21) / cw)
    guard board.visible.indices.contains(i), !board.visible[i].isEmpty, whole || hit(i).contains(p)
    else { return nil }
    return i
  }
  func rounded(_ r: NSRect, _ radius: CGFloat, _ color: NSColor, _ stroke: NSColor? = nil) {
    let path = NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius)
    color.setFill()
    path.fill()
    if let stroke {
      stroke.setStroke()
      path.lineWidth = 0.65
      path.stroke()
    }
  }
  func thumbnail(_ i: Int, in icon: NSRect) -> NSRect {
    let base = icon.insetBy(dx: icon.width * 0.105, dy: icon.height * 0.105)
    let a = base.width * 0.26
    return NSMakeRect(
      base.minX + base.width * 0.11 + CGFloat(i % 3) * a,
      base.minY + base.height * 0.11 + CGFloat(i / 3) * a, a, a)
  }
  func glyph(_ id: String, _ r: NSRect, preview: Bool = false, excluding: String? = nil) {
    if preview || lib.layout.groups[id] != nil {
      let base = r.insetBy(dx: r.width * 0.105, dy: r.height * 0.105)
      rounded(
        base, base.width * 0.245, NSColor.white.withAlphaComponent(0.15),
        NSColor.white.withAlphaComponent(0.23))
      let children = preview ? [id] : lib.children(id)
      for (i, k) in children.prefix(9).enumerated() where k != excluding {
        let q = thumbnail(i, in: r)
        lib.gridIcons.image(k, library: lib).draw(
          in: q, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
      }
    } else {
      lib.gridIcons.image(id, library: lib).draw(
        in: r, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }
  }
  func label(_ text: String, _ rect: NSRect, _ size: CGFloat, _ color: NSColor) {
    let style = NSMutableParagraphStyle()
    style.alignment = .center
    style.lineBreakMode = .byTruncatingTail
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    // Draw type at the final backing resolution, with no glow on the glyphs.
    let aligned = backingAlignedRect(
      rect,
      options: [.alignMinXNearest, .alignMinYNearest, .alignWidthNearest, .alignHeightNearest])
    let ink: NSColor = color == .labelColor ? .white : color
    (text as NSString).draw(
      in: aligned,
      withAttributes: [
        .font: NSFont.systemFont(ofSize: size, weight: .medium), .foregroundColor: ink,
        .paragraphStyle: style,
      ])
  }
  // The sliding page and stationary grid share the exact same pixels,
  // including the truncation boundary and baseline at the current scale.
  private static let titles: NSCache<NSString, CGImage> = {
    let cache = NSCache<NSString, CGImage>()
    cache.totalCostLimit = 8 * 1024 * 1024
    cache.countLimit = 256
    return cache
  }()
  func titleStrip(_ id: String, at index: Int) -> (frame: CGRect, image: CGImage)? {
    let rect = backingAlignedRect(
      CGRect(x: cell(index).minX + 5, y: icon(index).maxY + 3, width: cw - 10, height: 19),
      options: [.alignMinXNearest, .alignMinYNearest, .alignWidthNearest, .alignHeightNearest])
    let scale = window?.backingScaleFactor ?? layer?.contentsScale ?? 1
    let width = Int((rect.width * scale).rounded()), height = Int((rect.height * scale).rounded())
    let text = lib.name(id)
    let key = "\(scale):\(width):\(height):\(text)" as NSString
    if let hit = Self.titles.object(forKey: key) { return (rect, hit) }
    guard width > 0, height > 0, let ctx = CGContext(
      data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }
    ctx.translateBy(x: 0, y: CGFloat(height))
    ctx.scaleBy(x: scale, y: -scale)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
    label(text, CGRect(origin: .zero, size: rect.size), 13, .white)
    NSGraphicsContext.restoreGraphicsState()
    guard let image = ctx.makeImage() else { return nil }
    Self.titles.setObject(image, forKey: key, cost: image.bytesPerRow * height)
    return (rect, image)
  }
  override func viewDidChangeBackingProperties() {
    super.viewDidChangeBackingProperties()
    needsDisplay = true
  }
  func cross(_ i: Int) -> NSRect {
    let r = icon(i)
    return NSMakeRect(r.minX + 1, r.minY + 2, 17, 17)
  }
  override func draw(_ dirtyRect: NSRect) {
    if dragging { return }
    drawItems(retainedItems ?? board.visible, in: dirtyRect, preview: retainedItems != nil)
  }
  func drawItems(_ ids: [String], in dirtyRect: NSRect, preview: Bool) {
    if ids.isEmpty {
      label(
        lib.scanning
          ? "Đang tải…" : (board.query.isEmpty ? "Không có ứng dụng" : "Không có kết quả"),
        NSMakeRect(0, bounds.midY - 14, bounds.width, 30), 17, .secondaryLabelColor)
    }
    for i in rows(in: dirtyRect, count: ids.count)
    where !ids[i].isEmpty && cell(i).intersects(dirtyRect) {
      let id = ids[i]
      let r = icon(i)
      if landing[id] != nil { continue }
      let sel = board.selection.contains(id) || board.focus == id
      if sel || (!preview && dragging && index(point) == i) {
        rounded(
          hit(i).insetBy(dx: -5, dy: -1), 13, NSColor.controlAccentColor.withAlphaComponent(0.2),
          .controlAccentColor)
      }
      if preview || tiles.isEmpty { glyph(id, r) }
      if !lib.p.hideNames, let title = titleStrip(id, at: i) {
        NSImage(cgImage: title.image, size: title.frame.size).draw(
          in: title.frame, from: .zero, operation: .sourceOver, fraction: 1,
          respectFlipped: true, hints: nil)
      }
      if board.option && !board.editing && Launcher.shared.removable(id) {
        drawBadge(cross(i))
      }
      if down == id && !dragging {
        rounded(
          r.insetBy(dx: side * 0.1, dy: side * 0.1), side * 0.19, .black.withAlphaComponent(0.18))
      }
    }
    if !preview && box {
      rounded(rect, 3, NSColor.controlAccentColor.withAlphaComponent(0.13), .controlAccentColor)
    }
  }
  var rect: NSRect {
    NSMakeRect(
      min(start.x, point.x), min(start.y, point.y), abs(start.x - point.x), abs(start.y - point.y))
  }
  func updateAccessibility() {
    accessibleItems = nil
    if NSWorkspace.shared.isVoiceOverEnabled {
      NSAccessibility.post(element: self, notification: .layoutChanged)
    }
  }
  private var accessibleItems: [NSAccessibilityElement]?
  override func accessibilityChildren() -> [Any]? {
    if let accessibleItems { return accessibleItems }
    guard board != nil else { return super.accessibilityChildren() }
    let items = board.visible.enumerated().compactMap { (i, id) -> NSAccessibilityElement? in
      guard !id.isEmpty else { return nil }
      let element = GridItemElement()
      element.setAccessibilityRole(.button)
      element.setAccessibilityLabel(lib.name(id))
      element.setAccessibilityParent(self)
      element.setAccessibilityFrameInParentSpace(
        NSMakeRect(hit(i).minX, bounds.height - hit(i).maxY, hit(i).width, hit(i).height))
      element.press = { [weak self] in self?.board.activate(id) }
      return element
    }
    accessibleItems = items
    return items
  }
  var multi: Bool { NSEvent.modifierFlags.contains(lib.p.multi == 0 ? .command : .option) }
  override func menu(for event: NSEvent) -> NSMenu? {
    if let i = index(convert(event.locationInWindow, from: nil)) {
      return board.actions(board.visible[i])
    }
    return board.mainMenu()
  }
  override func mouseDown(with e: NSEvent) {
    board.motion.finishForClick()
    finishLanding()
    session?.end(cancel: true)
    swiped = false
    swipePoint = e.locationInWindow
    cancelled = false
    start = convert(e.locationInWindow, from: nil)
    point = start
    down = index(start).map { board.visible[$0] }
    initial = board.selection
    let hadFocus = board.focus != nil
    board.focus = nil
    if let i = index(start) {
      let r = icon(i)
      dragOffset = NSPoint(x: r.midX - start.x, y: r.midY - start.y)
    }
    board.consumed = false
    board.cancelHold()
    badgeDown = badgeTarget(start)
    if badgeDown != nil {
      down = nil
      return
    }
    board.armHold(e)
    if let i = index(start), initial.isEmpty, !hadFocus {
      setNeedsDisplay(cell(i))
    } else {
      needsDisplay = true
    }
  }
  override func mouseDragged(with e: NSEvent) {
    guard !cancelled else { return }
    if swiped {
      let delta = e.locationInWindow.x - swipePoint.x
      swipePoint = e.locationInWindow
      board.motion.move(board, x: delta, y: 0, time: e.timestamp, restart: false, held: true)
      return
    }
    if badgeDown != nil { return }
    if !board.paged { autoscroll(with: e) }
    point = convert(e.locationInWindow, from: nil)
    guard hypot(point.x - start.x, point.y - start.y) > 5 || dragging || box else { return }
    board.cancelHold()
    if let down {
      guard !board.filtered else {
        cancelled = true
        self.down = nil
        needsDisplay = true
        return
      }
      if session == nil {
        guard board.list.contains(down) else { return }
        dragging = true
        if !board.selection.contains(down) {
          board.selection = multi ? initial.union([down]) : [down]
        }
        session = Reflow(self, lead: down)
        board.refresh()
        needsDisplay = true
      }
      session?.update()
      return
    } else {
      if !multi && board.paged && board.pages > 1
        && abs(point.x - start.x) > abs(point.y - start.y) * 1.6
      {
        swiped = true
        box = false
        board.selection = initial
        let delta = e.locationInWindow.x - swipePoint.x
        swipePoint = e.locationInWindow
        board.motion.move(board, x: delta, y: 0, time: e.timestamp, restart: true, held: true)
        return
      }
      box = true
      board.selection = multi ? initial : []
      for (i, id) in board.visible.enumerated() where !id.isEmpty && rect.intersects(icon(i)) {
        board.selection.insert(id)
      }
    }
    needsDisplay = true
  }
  override func mouseUp(with e: NSEvent) {
    board.cancelHold()
    defer {
      badgeDown = nil
      board.consumed = false
      down = nil
      dragging = false
      box = false
      needsDisplay = true
      window?.makeFirstResponder(board.field)
    }
    if swiped {
      board.motion.end(at: e.timestamp, cancel: cancelled)
      return
    }
    if box || cancelled { return }
    if let badgeDown {
      if badgeTarget(convert(e.locationInWindow, from: nil)) == badgeDown {
        Launcher.shared.remove(badgeDown)
      }
      return
    }
    if board.consumed && session == nil { return }
    if down == nil
      && hypot(
        e.locationInWindow.x - convert(start, to: nil).x,
        e.locationInWindow.y - convert(start, to: nil).y) > 5
    {
      return
    }
    let pt = convert(e.locationInWindow, from: nil)
    if let session {
      if hypot(point.x - pt.x, point.y - pt.y) > 1 {
        point = pt
        session.update()
      }
      session.end()
      return
    }
    if let id = down {
      guard let i = index(pt), board.visible[i] == id else { return }
      if multi {
        if board.selection.contains(id) {
          board.selection.remove(id)
        } else {
          board.selection.insert(id)
        }
      } else if !board.editing || lib.layout.groups[id] != nil {
        board.activate(id)
      }
    } else {
      board.blank()
    }
  }
}

final class GridItemElement: NSAccessibilityElement {
  var press: (() -> Void)?
  override func accessibilityPerformPress() -> Bool {
    press?()
    return true
  }
}
