import AppKit

extension Board {
  func cancelHold() {
    hold?.invalidate()
    hold = nil
    finger = nil
  }
  func armHold(_ event: NSEvent, touch: NSTouch? = nil) {
    cancelHold()
    guard !editing, !Launcher.shared.busy, grid.session == nil,
      event.modifierFlags.intersection([.command, .option, .shift, .control]).isEmpty
    else { return }
    finger = touch?.normalizedPosition
    let page = page
    let folder = folder
    let items = visible
    let timer = Timer(timeInterval: touch == nil ? 0.5 : 0.64, repeats: false) {
      [weak self] timer in
      MainActor.assumeIsolated {
        guard let self, self.hold === timer else { return }
        self.cancelHold()
        guard self.window?.isKeyWindow == true, !Launcher.shared.busy, self.grid.session == nil,
          self.page == page, self.folder == folder, self.visible == items
        else { return }
        if touch == nil { self.consumed = true }
        self.focus = nil
        self.selection = []
        self.editing = true
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
      }
    }
    hold = timer
    RunLoop.main.add(timer, forMode: .common)
  }
  func marginDown(_ e: NSEvent) {
    consumed = false
    marginStart = e.locationInWindow
    marginOrigin = window?.frame.origin
    armHold(e)
  }
  func marginDrag(_ e: NSEvent) {
    let p = e.locationInWindow
    if !consumed && hypot(p.x - marginStart.x, p.y - marginStart.y) > 5 {
      cancelHold()
      consumed = true
    }
    if consumed, let window, let origin = marginOrigin, !lib.p.full, !editing, folder == nil {
      let cursor = window.convertPoint(toScreen: p)
      let area = NSScreen.screens.first { $0.frame.contains(cursor) }?.visibleFrame ?? window.screen?.visibleFrame
      if let area {
        let x = max(area.minX, min(cursor.x - marginStart.x, area.maxX - window.frame.width))
        let y = max(area.minY, min(cursor.y - marginStart.y, area.maxY - window.frame.height))
        if origin != NSPoint(x: x, y: y) || window.frame.origin != origin {
          window.setFrameOrigin(NSPoint(x: x, y: y))
        }
      }
    }
  }
  func marginUp(_ e: NSEvent) {
    marginDrag(e)
    marginOrigin = nil
    cancelHold()
    if !consumed { blank() }
    consumed = false
  }
}

final class EditingTile: Flipped {
  unowned let grid: Grid
  let id: String
  let badge: Bool
  init(_ grid: Grid, _ i: Int, _ id: String) {
    self.grid = grid
    self.id = id
    badge = Launcher.shared.removable(id)
    super.init(frame: grid.icon(i))
    wantsLayer = true
    setAccessibilityElement(false)
    if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
      let wobble = CABasicAnimation(keyPath: "transform.rotation.z")
      let sign: Double = i.isMultiple(of: 2) ? 1 : -1
      wobble.fromValue = -0.024 * sign
      wobble.toValue = 0.024 * sign
      wobble.duration = 0.132 + Double(i % 4) * 0.007
      wobble.autoreverses = true
      wobble.repeatCount = .infinity
      wobble.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
      layer?.add(wobble, forKey: "edit")
    }
  }
  required init?(coder: NSCoder) { fatalError() }
  override func hitTest(_ point: NSPoint) -> NSView? { nil }
  override func draw(_ dirtyRect: NSRect) {
    grid.glyph(id, bounds)
    if badge { grid.drawBadge(NSMakeRect(1, 2, 17, 17)) }
  }
}
extension Grid {
  func syncTiles() {
    tiles.forEach { $0.removeFromSuperview() }
    tiles.removeAll()
    if board.editing && !dragging {
      for (i, id) in board.visible.enumerated() where !id.isEmpty {
        let tile = EditingTile(self, i, id)
        addSubview(tile)
        tiles.append(tile)
      }
    }
    needsDisplay = true
  }
  func drawBadge(_ rect: NSRect) {
    rounded(rect, 8.5, NSColor(white: 0.90, alpha: 0.98), NSColor.white.withAlphaComponent(0.6))
    let x = NSBezierPath()
    for s: CGFloat in [-1, 1] {
      x.move(to: NSPoint(x: rect.midX - 2.6, y: rect.midY - s * 2.6))
      x.line(to: NSPoint(x: rect.midX + 2.6, y: rect.midY + s * 2.6))
    }
    x.lineCapStyle = .round
    x.lineWidth = 1.35
    NSColor(white: 0.17, alpha: 1).setStroke()
    x.stroke()
  }
  func badgeTarget(_ p: NSPoint) -> String? {
    guard board.editing || board.option, let i = index(p, whole: true),
      cross(i).insetBy(dx: -6, dy: -6).contains(p)
    else { return nil }
    let id = board.visible[i]
    return Launcher.shared.removable(id) ? id : nil
  }
}
