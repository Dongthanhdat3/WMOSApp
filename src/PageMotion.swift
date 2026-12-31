import AppKit

// The second page is never an AppKit subview at the current page's origin.
// Its local frame starts exactly one viewport away, even before the first
// transaction is committed. Both pages inherit the same translation.
@MainActor final class AdjacentPage {
  let layer = CALayer()
  private(set) var ids = [String]()
  func detach() {
    layer.removeFromSuperlayer()
    layer.contents = nil
    layer.sublayers = nil
    iconLayers.removeAll(keepingCapacity: true)
    ids = []
  }
  func attach(to grid: Grid, ids: [String], originX: CGFloat, size: CGSize) {
    guard let track = grid.layer else { return }
    self.ids = ids
    layer.contentsScale = grid.window?.backingScaleFactor ?? track.contentsScale
    layer.frame = CGRect(origin: CGPoint(x: originX, y: 0), size: size)
    redraw(grid)
    track.masksToBounds = false
    track.addSublayer(layer)
  }
  private var iconLayers: [String: CALayer] = [:]
  func updateIcons(_ keys: Set<String>, grid: Grid) {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    defer { CATransaction.commit() }
    for key in keys {
      if let tile = iconLayers[key] {
        tile.contents = grid.lib.icons[key]?.cgImage(forProposedRect: nil, context: nil, hints: nil)
      }
    }
  }
  func redraw(_ grid: Grid) {
    guard !ids.isEmpty else { return }
    layer.isGeometryFlipped = false
    let scale = layer.contentsScale
    func addIcon(_ id: String, _ rect: CGRect, to parent: CALayer) {
      let tile = CALayer()
      tile.frame = rect
      let image = grid.lib.gridIcons.image(id, library: grid.lib)
      tile.contents = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
      tile.contentsGravity = .resizeAspect
      tile.minificationFilter = .trilinear
      iconLayers[id] = tile
      parent.addSublayer(tile)
    }
    for (index, id) in ids.enumerated() where !id.isEmpty {
      let r = grid.icon(index)
      if grid.board.selection.contains(id) || grid.board.focus == id {
        let selection = CALayer()
        selection.frame = grid.hit(index).insetBy(dx: -5, dy: -1)
        selection.cornerRadius = 13
        selection.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.2).cgColor
        selection.borderColor = NSColor.controlAccentColor.cgColor
        selection.borderWidth = 0.65
        layer.addSublayer(selection)
      }
      if let group = grid.lib.layout.groups[id] {
        let base = CALayer()
        base.frame = r.insetBy(dx: r.width * 0.105, dy: r.height * 0.105)
        base.backgroundColor = NSColor.white.withAlphaComponent(0.15).cgColor
        base.borderColor = NSColor.white.withAlphaComponent(0.23).cgColor
        base.borderWidth = 0.65
        base.cornerRadius = base.frame.width * 0.245
        layer.addSublayer(base)
        for (n, key) in group.prefix(9).enumerated() where !key.isEmpty {
          addIcon(key, grid.thumbnail(n, in: r), to: layer)
        }
      } else {
        addIcon(id, r, to: layer)
      }
      if !grid.lib.p.hideNames, let title = grid.titleStrip(id, at: index) {
        let label = CALayer()
        label.frame = title.frame
        label.contentsScale = scale
        label.contents = title.image
        layer.addSublayer(label)
      }
      if (grid.board.option || grid.board.editing) && Launcher.shared.removable(id) {
        let badge = CATextLayer()
        badge.frame = grid.cross(index)
        badge.contentsScale = scale
        badge.alignmentMode = .center
        badge.backgroundColor = NSColor(white: 0.9, alpha: 0.98).cgColor
        badge.cornerRadius = 8.5
        badge.string = NSAttributedString(
          string: "×",
          attributes: [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.darkGray])
        layer.addSublayer(badge)
      }
    }
  }
}

struct PageDrag {
  var distance: CGFloat = 0
  var speed: CGFloat = 0
  var timestamp: TimeInterval = 0
  var horizontal: Bool?
  var dx: CGFloat = 0, dy: CGFloat = 0
  mutating func add(_ delta: CGFloat, at now: TimeInterval, width: CGFloat) {
    let dt = now - timestamp
    let rate = delta / CGFloat(max(1.0 / 120, dt))
    if dt <= 0 || dt > 0.09 { speed = 0 } else { speed = speed * 0.55 + rate * 0.45 }
    distance = min(width, max(-width, distance + delta))
    timestamp = now
  }
  func offset(width: CGFloat, edge: Bool) -> CGFloat {
    if !edge { return distance }
    return distance * 0.32 / (1 + abs(distance) / max(1, width * 0.23))
  }
  func commit(width: CGFloat, at now: TimeInterval) -> Bool {
    let velocity = now - timestamp < 0.095 ? speed : 0
    let direction: CGFloat = distance < 0 ? -1 : 1
    return abs(distance) > 9
      && abs(distance) + min(0.35 * width, velocity * direction * 0.155) > width * 0.23
  }
}

@MainActor final class PageMotion {
  let neighbor = AdjacentPage()
  var drag = PageDrag()
  private var index: Int?
  private var pending: Int?
  private var stamp = 0
  var engaged: Bool { board != nil }
  private var settling = false
  private var finishing = false
  private var timer: Timer?
  private weak var board: Board?
  private var offset: CGFloat = 0
  private let slideKey = "pageDisplacement"
  func reset() {
    stamp &+= 1
    timer?.invalidate()
    timer = nil
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    if !finishing, let layer = board?.grid.layer {
      layer.removeAnimation(forKey: slideKey)
      layer.transform = CATransform3DIdentity
    }
    if !finishing { neighbor.detach() }
    CATransaction.commit()
    board = nil
    index = nil
    pending = nil
    drag = PageDrag()
    offset = 0
    settling = false
  }
  func finishForClick() {
    guard let board else { return }
    let destination = pending
    // Keep the final surfaces pinned until AppKit has produced replacement
    // pixels. Dropping the animations first exposes the previous page.
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    finishing = true
    reset()
    if let destination { board.turn(destination, animate: false, settledSwipe: true) }
    finishing = false
    board.grid.layer?.transform = CATransform3DIdentity
    board.grid.layer?.removeAnimation(forKey: slideKey)
    neighbor.detach()
    CATransaction.commit()
  }
  func finishForDrop() {
    if !settling { end(at: ProcessInfo.processInfo.systemUptime) }
    finishForClick()
  }

  func advance(_ b: Board, to page: Int) {
    guard !engaged, abs(page - b.page) == 1, page >= 0, page < b.pages else { return }
    let now = ProcessInfo.processInfo.systemUptime
    move(b, x: page > b.page ? -1 : 1, y: 0, time: now, restart: true, held: true)
    end(at: now, force: true)
  }

  func move(
    _ b: Board, x: CGFloat, y: CGFloat, time: TimeInterval, restart: Bool, held: Bool = false
  ) {
    let width = max(1, b.scroller.bounds.width)
    if x == 0 && y == 0 { return }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    defer { CATransaction.commit() }
    if board !== b || restart || settling {
      var previous =
        board === b ? CGFloat(b.grid.layer?.presentation()?.transform.m41 ?? offset) : 0
      if settling, let pending, abs(previous) > width * 0.5 {
        previous += pending > b.page ? width : -width
        finishForClick()
      } else {
        reset()
      }
      board = b
      b.grid.session?.beginPaging()
      drag.distance = previous
      drag.timestamp = time - 1.0 / 60
      b.grid.layer?.removeAnimation(forKey: "slide")
    }
    if drag.horizontal == nil {
      drag.dx += x
      drag.dy += y
      guard held || abs(drag.distance) > 0 || max(abs(drag.dx), abs(drag.dy)) >= 2 else { return }
      drag.horizontal = abs(drag.dx) >= abs(drag.dy)
      drag.add(drag.horizontal == true ? drag.dx : drag.dy, at: time, width: width)
    } else {
      drag.add(drag.horizontal == true ? x : y, at: time, width: width)
    }
    let target = b.page + (drag.distance < 0 ? 1 : -1)
    let valid = target >= 0 && target < b.pages
    if index != target {
      index = target
      neighbor.detach()
      if valid {
        let ids =
          b.grid.session?.preview(on: target)
          ?? Array(b.list.dropFirst(target * b.capacity).prefix(b.capacity))
        neighbor.attach(
          to: b.grid, ids: ids, originX: target > b.page ? width : -width,
          size: b.scroller.contentView.bounds.size)
      }
    }
    offset = drag.offset(width: width, edge: !valid)
    b.grid.layer?.transform = CATransform3DMakeTranslation(offset, 0, 0)
    guard !held else { return }
    let deadline = Date(timeIntervalSinceNow: 0.18)
    if let timer {
      timer.fireDate = deadline
    } else {
      let fallback = Timer(fire: deadline, interval: 0, repeats: false) { [weak self] _ in
        MainActor.assumeIsolated { self?.end(at: ProcessInfo.processInfo.systemUptime) }
      }
      timer = fallback
      RunLoop.main.add(fallback, forMode: .common)
    }
  }
  func end(at time: TimeInterval, cancel: Bool = false, force: Bool = false) {
    guard let b = board, !settling else { return }
    timer?.invalidate()
    timer = nil
    guard let index else {
      reset()
      return
    }
    let width = max(1, b.scroller.bounds.width)
    let delta: CGFloat = index > b.page ? -width : width
    let commit =
      !cancel && index >= 0 && index < b.pages && (force || drag.commit(width: width, at: time))
    pending = commit ? index : nil
    let end: CGFloat = commit ? delta : 0
    let distance = end - offset
    guard abs(distance) > 0.5, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
      finishForClick()
      return
    }
    settling = true
    let token = stamp
    let speed = time - drag.timestamp < 0.095 ? drag.speed : 0
    // Cubic Hermite with the measured release velocity and a stationary
    // endpoint. The monotonic slope bound prevents overshoot on short flicks.
    let duration = min(0.355, max(0.13, 0.105 + 0.26 * sqrt(Double(abs(distance) / width))))
    let slope = min(2.85, max(0, Double(speed / distance) * duration))
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    // A retained animation doesn't need to be removed to signal completion.
    DispatchQueue.main.asyncAfter(deadline: .now() + duration + 0.016) { [weak self] in
      guard let self, self.stamp == token else { return }
      self.finishForClick()
    }
    if let layer = b.grid.layer {
      let move = CABasicAnimation(keyPath: "transform.translation.x")
      // AppKit can coalesce the last few finger samples before release.
      // Start from the last displayed position when one is available.
      let live = layer.presentation()?.transform.m41 ?? offset
      move.fromValue = abs(live - offset) < width * 0.13 ? live : offset
      move.toValue = end
      move.duration = duration
      move.fillMode = .both
      move.isRemovedOnCompletion = false
      move.timingFunction = CAMediaTimingFunction(
        controlPoints: 1.0 / 3, Float(slope / 3), 2.0 / 3, 1)
      layer.transform = CATransform3DMakeTranslation(end, 0, 0)
      layer.add(move, forKey: slideKey)
    }
    CATransaction.commit()
  }
}

extension Board {
  func wheel(_ event: NSEvent) -> Bool {
    cancelHold()
    guard paged else { return false }
    guard event.momentumPhase.isEmpty else { return true }
    let x = event.scrollingDeltaX
    let y = event.scrollingDeltaY
    if event.hasPreciseScrollingDeltas {
      if !event.phase.contains(.cancelled), x != 0 || y != 0 {
        motion.move(self, x: x, y: y, time: event.timestamp, restart: event.phase.contains(.began))
      }
      if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
        motion.end(at: event.timestamp, cancel: event.phase.contains(.cancelled))
      }
    } else {
      let d = abs(x) > abs(y) ? x : y
      if d != 0 && event.timestamp - lastWheel > 0.19 {
        let next = page + (d < 0 ? 1 : -1)
        if grid.session != nil { motion.advance(self, to: next) } else { turn(next) }
        lastWheel = event.timestamp
      }
    }
    return true
  }

  func clearFolderMotion() {
    folderMotionID &+= 1
    exitingFolder = nil
    for chip in chips { chip.layer?.removeAnimation(forKey: "folderReveal") }
    reserveScroller.isHidden = true
    sheet.isHidden = folder == nil
    for view in [sheet, scroller, reserveScroller] {
      view.layer?.removeAnimation(forKey: "folderZoom")
      view.layer?.removeAnimation(forKey: "appear")
    }
  }

  // Keep the departing sheet and scroll surface alive while the destination owns input.
  // Extraction during a drag keeps the original mouse-tracking view instead.
  func switchFolderPlane(opening: Bool) -> Bool {
    guard window?.isVisible == true, !grid.dragging,
      !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    else {
      clearFolderMotion()
      return false
    }
    motion.reset()
    folderMotionID &+= 1
    grid.finishLanding()
    grid.layer?.removeAnimation(forKey: "slide")
    let offset = scroller.contentView.bounds.origin
    reserveScroller.documentView = nil
    reserveGrid.retainedItems = visible
    reserveGrid.frame = grid.frame
    reserveGrid.cw = grid.cw
    reserveGrid.ch = grid.ch
    reserveGrid.side = grid.side
    scroller.documentView = reserveGrid
    scroller.contentView.scroll(to: offset)
    reserveGrid.needsDisplay = true
    swap(&scroller, &reserveScroller)
    scroller.documentView = grid
    reserveScroller.receivesInput = false
    reserveScroller.setAccessibilityHidden(true)
    scroller.setAccessibilityHidden(false)
    scroller.receivesInput = true
    scroller.isHidden = false
    let home = opening ? reserveScroller : scroller
    let group = opening ? scroller : reserveScroller
    addSubview(home, positioned: .below, relativeTo: sheet)
    addSubview(group, positioned: .above, relativeTo: sheet)
    return true
  }

  func folderMotion(opening: Bool, reversing: Bool) {
    let group = opening ? scroller : reserveScroller
    let home = opening ? reserveScroller : scroller
    sheet.isHidden = false
    let token = folderMotionID
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    // Both planes use one clock, including when the gesture reverses.
    let duration: CFTimeInterval = 0.40
    let curve = CAMediaTimingFunction(name: .easeInEaseOut)
    CATransaction.setCompletionBlock { [weak self] in
      Task { @MainActor in
        guard let self, self.folderMotionID == token else { return }
        self.clearFolderMotion()
      }
    }
    for chip in chips { chip.layer?.removeAnimation(forKey: "folderReveal") }
    for view in [sheet, group, home] {
      guard let layer = view.layer else { continue }
      let isHome = view === home
      let entering = isHome ? !opening : opening
      let anchor = view.convert(folderOrigin, from: self)
      // Pin the *centre* of the shrunken sheet to the preview, even at the
      // edges. Scaling about the pointer leaves the final image off-centre.
      let scale = 0.79 * grid.side / max(1, sheet.bounds.width)
      // AppKit commonly places the layer anchor at (0, 0), not (0.5, 0.5).
      let centerOffset = CGPoint(
        x: layer.bounds.width * (0.5 - layer.anchorPoint.x),
        y: layer.bounds.height * (0.5 - layer.anchorPoint.y))
      let small = isHome
        ? zoom(layer, scale: 1.025, toward: anchor)
        : CATransform3DScale(CATransform3DMakeTranslation(
            folderOrigin.x - layer.position.x - scale * centerOffset.x,
            folderOrigin.y - layer.position.y - scale * centerOffset.y, 0), scale, scale, 1)
      let priorMove = layer.animation(forKey: "folderZoom") as? CABasicAnimation
      let priorFade = layer.animation(forKey: "appear") as? CABasicAnimation
      let usePrior = reversing || isHome
      let current = layer.presentation()
      let move = CABasicAnimation(keyPath: "transform")
      move.fromValue =
        usePrior && priorMove != nil
        ? current.map { NSValue(caTransform3D: $0.transform) } ?? priorMove?.fromValue
        : NSValue(caTransform3D: entering ? small : CATransform3DIdentity)
      move.toValue = NSValue(caTransform3D: entering ? CATransform3DIdentity : small)
      move.duration = duration
      move.timingFunction = curve
      move.fillMode = .forwards
      move.isRemovedOnCompletion = false
      layer.add(move, forKey: "folderZoom")
      let fade = CABasicAnimation(keyPath: "opacity")
      fade.fromValue =
        usePrior && priorFade != nil
        ? current.map { NSNumber(value: $0.opacity) } ?? priorFade?.fromValue
        : NSNumber(value: entering ? 0 : 1)
      fade.toValue = entering ? 1 : 0
      fade.duration = duration
      fade.timingFunction = curve
      if isHome && entering {
        for chip in chips where !chip.isHidden {
          guard let reveal = fade.copy() as? CABasicAnimation else { continue }
          reveal.fromValue = 0
          chip.layer?.add(reveal, forKey: "folderReveal")
        }
      }
      fade.fillMode = .both
      fade.isRemovedOnCompletion = false
      layer.add(fade, forKey: "appear")
    }
    CATransaction.commit()
  }
}
