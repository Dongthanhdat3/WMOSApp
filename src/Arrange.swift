import AppKit

// All positions are in the visible order. A blank cell is explicit so a short
// source page cannot accidentally pull items back from a later page.
struct Placement {
  let base: [String], ids: [String], size: Int
  let sparse: Bool
  func removingSelection() -> [String] {
    let moving = Set(ids)
    if !sparse { return base.filter { !moving.contains($0) } }
    var out = base
    let positions = base.indices.filter { moving.contains(base[$0]) }
    for i in positions.reversed() {
      let end = min(((i / size) + 1) * size, out.count)
      var n = i
      while n + 1 < end && !out[n + 1].isEmpty {
        out[n] = out[n + 1]
        n += 1
      }
      out[n] = ""
    }
    return out
  }
  func arranged(at destination: Int) -> [String] {
    var out = removingSelection()
    if !sparse {
      out.insert(contentsOf: ids, at: min(out.count, max(0, destination)))
      return out
    }
    let index = min(29000, max(0, destination))
    if out.count <= index {
      out.append(contentsOf: repeatElement("", count: index + 1 - out.count))
    }
    for (offset, id) in ids.enumerated() {
      let j = index + offset
      if j == out.count {
        out.append(id)
        continue
      }
      if let hole = out[j...].firstIndex(of: "") { out.remove(at: hole) }
      out.insert(id, at: j)
    }
    while out.last == "" { out.removeLast() }
    return out
  }
}

extension Library {
  func manualBase() -> Layout {
    var v = layout
    let top = list()
    let shown = Set(top)
    v.order = top + layout.order.filter { !$0.isEmpty && !shown.contains($0) }
    if p.sort != 0 {
      for (key, children) in layout.groups {
        let sorted = list("", key)
        let known = Set(sorted)
        v.groups[key] = sorted + children.filter { !known.contains($0) }
      }
    }
    return v
  }
  func place(
    _ order: [String], folder: String? = nil, merge: String? = nil, ids: [String] = [],
    usePages: Bool = false
  ) {
    var v = manualBase()
    func reservePageBreaks() {
      guard !p.scroll else { return }
      let empty = v.groups.compactMap { $0.value.isEmpty ? $0.key : nil }
      if !empty.isEmpty {
        v.order = Placement(base: v.order, ids: empty, size: p.capacity, sparse: true)
          .removingSelection()
      }
    }
    if let merge {
      guard !ids.contains(merge), ids.allSatisfy({ apps[$0] != nil }) else { return }
      // Do not pull the first app on the next page into this page.
      v.order = Placement(base: v.order, ids: ids, size: p.capacity, sparse: !p.scroll)
        .removingSelection()
      let moving = Set(ids)
      for key in v.groups.keys { v.groups[key]?.removeAll { moving.contains($0) } }
      reservePageBreaks()
      if v.groups[merge] != nil {
        v.groups[merge]?.append(contentsOf: ids)
      } else if let n = v.order.firstIndex(of: merge) {
        v.combine([merge] + ids, title: "Chưa đặt tên", at: n)
      } else {
        return
      }
    } else if let folder {
      let shown = Set(order)
      v.groups[folder] = order + (v.groups[folder] ?? []).filter { !shown.contains($0) }
    } else {
      let shown = Set(order)
      for k in v.groups.keys { v.groups[k]?.removeAll { shown.contains($0) } }
      v.order = order + v.order.filter { !$0.isEmpty && !shown.contains($0) }
      reservePageBreaks()
    }
    v.clean()
    guard v.valid(), Set(v.all) == Set(layout.all) else {
      NSSound.beep()
      return
    }
    let previous = p
    if v != layout || p.sort != 0 || (usePages && p.scroll) {
      history.append((layout, p.sort, p.scroll))
      if history.count > 30 { history.removeFirst() }
      if previous.sort != 0 || (usePages && p.scroll) {
        var custom = previous
        custom.sort = 0
        if usePages { custom.scroll = false }
        p = custom
      }
      layout = v
    }
  }
}

// Keep the label stationary while the folder surface responds to the drag.
final class DragGlyph: Flipped {
  weak var tile: MovingTile?
  var preview = false
  var excluding: String?
  override func draw(_ dirtyRect: NSRect) {
    guard let tile, let grid = tile.grid else { return }
    grid.glyph(tile.id, bounds, preview: preview, excluding: excluding)
  }
}

final class MovingTile: Flipped {
  let artwork = DragGlyph()
  private(set) var armed = false
  func prepare() {
    guard let grid else { return }
    artwork.tile = self
    artwork.frame = NSMakeRect((bounds.width-grid.side)/2, 4, grid.side, grid.side)
    artwork.wantsLayer = true
    addSubview(artwork)
  }
  func highlight(_ flag: Bool, motion: Bool) {
    guard armed != flag, let layer = artwork.layer, let grid else { return }
    armed = flag
    let preview = flag && grid.lib.layout.groups[id] == nil
    if preview != artwork.preview {
      artwork.preview = preview
      artwork.needsDisplay = true
      if motion {
        let fade = CATransition()
        fade.type = .fade
        fade.duration = 0.12
        layer.add(fade, forKey: "preview")
      }
    }
    scaleArtwork(flag ? 1.10 : 1, motion: motion)
  }
  func scaleArtwork(_ scale: CGFloat, motion: Bool) {
    guard let layer = artwork.layer else { return }
    // AppKit owns the layer anchor. Animate the compensating translation
    // and scale as one matrix so every intermediate frame stays concentric.
    let current = layer.presentation()?.transform ?? layer.transform
    let target = zoom(layer, scale: scale)
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    layer.transform = target
    layer.removeAnimation(forKey: "lift")
    if motion {
      let spring = CASpringAnimation(keyPath: "transform")
      spring.mass = 1
      spring.stiffness = 650
      spring.damping = 43
      spring.fromValue = NSValue(caTransform3D: current)
      spring.toValue = NSValue(caTransform3D: target)
      spring.duration = min(0.30, spring.settlingDuration)
      layer.add(spring, forKey: "lift")
    }
    CATransaction.commit()
  }
  func glide(to rect: NSRect, animated: Bool) {
    guard frame != rect else { return }
    guard animated, let layer else { frame = rect; return }
    let old = layer.presentation()?.position ?? layer.position
    let rowChange = abs(frame.minY - rect.minY) > 4
    frame = rect
    let move = CABasicAnimation(keyPath: "position")
    move.fromValue = old
    move.toValue = layer.position
    move.duration = rowChange ? 0.235 : 0.19
    move.timingFunction = CAMediaTimingFunction(controlPoints: 0.20, 0.76, 0.25, 1)
    layer.add(move, forKey: "move")
  }
  weak var grid: Grid?
  var id = "", lead = false, count = 1
  override func hitTest(_ point: NSPoint) -> NSView? { nil }
  override func draw(_ dirtyRect: NSRect) {
    guard let grid else { return }
    let r = NSMakeRect((bounds.width - grid.side) / 2, 4, grid.side, grid.side)
    if !lead && !grid.lib.p.hideNames {
      grid.label(
        grid.lib.name(id), NSMakeRect(5, r.maxY + 3, bounds.width - 10, 19), 13,
        grid.lib.p.full ? .white : .labelColor)
    }
    if lead && count > 1 {
      let badge = NSMakeRect(r.maxX - 20, 0, 24, 22)
      grid.rounded(badge, 11, .systemBlue)
      grid.label("\(count)", badge.offsetBy(dx: 0, dy: 2), 12, .white)
    }
  }
}

@MainActor final class Reflow {
  unowned let grid: Grid
  private(set) var plan: Placement
  private var startPage: Int
  private var originFolder: String?
  private var extractedFrom: String?
  let floater = MovingTile()
  var tiles = [String: MovingTile]()
  var destination: Int
  private var pendingInsertion: Int?
  var proposed: [String]
  var edge = 0, edgeTicket = 0
  private(set) var merge: String?
  private var gapWork: DispatchWorkItem?
  private var beforeGap: [String]?
  private var gapPoint: NSPoint?
  var board: Board { grid.board }
  var motion: Bool { !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
  var pageCount: Int { max(1, (plan.base.count + plan.size - 1) / plan.size) }
  var canExtend: Bool { board.paged && originFolder == nil && plan.base.count > plan.ids.count }
  init(_ grid: Grid, lead: String) {
    self.grid = grid
    let b = grid.board!
    startPage = b.page
    originFolder = b.folder
    let ids = b.selected
    plan = Placement(base: b.list, ids: ids, size: b.capacity, sparse: b.folder == nil && b.paged)
    destination = b.list.firstIndex(of: lead) ?? 0
    proposed = b.list
    floater.grid = grid
    floater.id = lead
    floater.lead = true
    floater.count = ids.count
    floater.wantsLayer = true
    floater.layer?.shadowOpacity = 0.22
    floater.layer?.shadowOffset = CGSize(width: 0, height: -3)
    floater.layer?.shadowRadius = 6
    floater.alphaValue = 0.91
    b.addSubview(floater)
    layout(animated: false)
    follow()
    floater.prepare()
  }
  func follow() {
    let pt = board.convert(grid.point, from: grid)
    floater.frame = NSMakeRect(
      pt.x + grid.dragOffset.x - grid.cw / 2, pt.y + grid.dragOffset.y - grid.side / 2 - 4, grid.cw,
      grid.side + 26)
  }
  func frame(_ index: Int) -> NSRect {
    let icon = grid.icon(index)
    return NSMakeRect(icon.midX - grid.cw / 2, icon.minY - 4, grid.cw, grid.side + 26)
  }
  func layout(animated: Bool = true) {
    let first = board.paged ? board.page * plan.size : 0
    let visible = proposed.dropFirst(first).prefix(board.paged ? plan.size : proposed.count)
    let moving = Set(plan.ids)
    var active = Set<String>()
    for (i, id) in visible.enumerated() where !id.isEmpty && !moving.contains(id) {
      let rect = frame(i)
      if !board.paged && !rect.intersects(grid.visibleRect.insetBy(dx: 0, dy: -grid.ch)) {
        continue
      }
      active.insert(id)
      let tile = tiles[id] ?? MovingTile()
      if tile.superview == nil {
        tile.grid = grid
        tile.id = id
        tile.wantsLayer = true
        tile.frame = rect
        tile.prepare()
        if id == extractedFrom { tile.artwork.excluding = floater.id }
        grid.addSubview(tile)
        tiles[id] = tile
      } else {
        tile.glide(to: rect, animated: animated && motion)
      }
      tile.highlight(merge == id, motion: motion)
    }
    for key in Array(tiles.keys) where !active.contains(key) {
      tiles.removeValue(forKey: key)?.removeFromSuperview()
    }
  }
  func watchEdge(_ direction: Int) {
    if direction == edge { return }
    edge = direction
    edgeTicket += 1
    guard edge != 0 else { return }
    let ticket = edgeTicket
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.62) { [weak self] in
      guard let self, self.edgeTicket == ticket, self.grid.dragging, self.grid.session === self,
        !self.board.motion.engaged
      else { return }
      let to = self.board.page + direction
      guard to >= 0, to < self.pageCount + (self.canExtend ? 1 : 0) else { return }
      self.board.motion.advance(self.board, to: to)
    }
  }
  // Preserve the dragged tile in board coordinates. A passing page must
  // never arm a merge or insert into a moving target.
  func beginPaging() {
    watchEdge(0)
    clearGap()
    arm(nil)
  }

  private func placement(on page: Int) -> (index: Int, order: [String]) {
    let first = page * plan.size
    let chunk = plan.base.dropFirst(first).prefix(plan.size)
    let index = first + (chunk.firstIndex(of: "").map { $0 - first } ?? min(chunk.count, plan.size - 1))
    return (index, page == startPage ? plan.base : plan.arranged(at: index))
  }

  func preview(on page: Int) -> [String] {
    let moving = Set(plan.ids)
    let order = placement(on: page).order
    let cells = order.dropFirst(page * plan.size).prefix(plan.size)
    return cells.map { moving.contains($0) ? "" : $0 }
  }

  func enteredPage() {
    clearGap()
    arm(nil)
    (destination, proposed) = placement(on: board.page)
    // Prime the next page even if the user is still holding the app.
    let neighbors = [board.page - 1, board.page + 1].filter { $0 >= 0 && $0 < board.pages }
    let ahead = neighbors.flatMap { Array(plan.base.dropFirst($0 * plan.size).prefix(plan.size)) }
    grid.lib.gridIcons.prepare(board.visible, ahead: ahead, library: grid.lib)
    layout(animated: false)
    follow()
  }
  private func arm(_ id: String?) {
    guard merge != id else { return }
    if let merge { tiles[merge]?.highlight(false, motion: motion) }
    merge = id
    if let id { tiles[id]?.highlight(true, motion: motion) }
    floater.scaleArtwork(id == nil ? 1 : 0.74, motion: motion)
  }
  private func clearGap() {
    gapWork?.cancel()
    gapWork = nil
    beforeGap = nil
    gapPoint = nil
    pendingInsertion = nil
  }
  // Keep occupied targets still while crossing their padding. A quick
  // release in the gap inserts immediately, lingering previews the shift.
  private func gap(_ slot: Int) {
    if pendingInsertion == slot, let gapPoint,
       hypot(gapPoint.x - grid.point.x, gapPoint.y - grid.point.y) < 5 { return }
    clearGap()
    pendingInsertion = slot
    gapPoint = grid.point
    let work = DispatchWorkItem { [weak self] in
      guard let self, self.grid.session === self, self.pendingInsertion == slot else { return }
      self.beforeGap = self.proposed
      self.destination = slot
      self.proposed = self.plan.arranged(at: slot)
      self.layout()
    }
    gapWork = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.21, execute: work)
  }
  // Rebase the same gesture in board coordinates. Keep the model untouched
  // until mouseUp so Escape and Undo never see a half-completed extraction.
  private func leaveFolder(at cursor: NSPoint) {
    let b = board
    clearGap()
    watchEdge(0)
    extractedFrom = originFolder
    originFolder = nil
    startPage = b.homePage
    for tile in tiles.values { tile.removeFromSuperview() }
    tiles.removeAll()
    b.goBack()
    grid.point = grid.convert(cursor, from: b)
    plan = Placement(base: b.list, ids: plan.ids, size: b.capacity, sparse: b.paged)
    let first = b.paged ? b.page * plan.size : 0
    let page = b.list.dropFirst(first).prefix(b.paged ? plan.size : b.list.count)
    destination = page.firstIndex(of: "") ?? (first + page.count)
    proposed = plan.arranged(at: destination)
    layout(animated: false)
    follow()
    if motion {
      let fade = CABasicAnimation(keyPath: "opacity")
      fade.fromValue = 0
      fade.toValue = 1
      fade.duration = 0.15
      fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
      b.scroller.layer?.add(fade, forKey: "returnToGrid")
    }
  }
  func update() {
    follow()
    if board.motion.engaged { return }
    let point = grid.point
    let cursor = board.convert(point, from: grid)
    if originFolder != nil {
      let sheet = board.sheet.frame
      let margin = max(6, board.scroller.frame.minX)
      if cursor.y < sheet.minY || cursor.y >= sheet.maxY - 6 ||
          cursor.x < margin || cursor.x >= board.bounds.maxX - margin {
        leaveFolder(at: cursor)
        return
      }
    }
    let direction = cursor.x < 35 ? -1 : (cursor.x > board.bounds.maxX - 35 ? 1 : 0)
    watchEdge(board.paged ? direction : 0)
    guard (direction == 0 || !board.paged), point.y >= 0, point.y < grid.bounds.height,
      point.x >= 0, point.x < grid.bounds.width else {
      clearGap()
      arm(nil)
      return
    }
    let cols = grid.lib.p.cols
    let col = min(cols - 1, max(0, Int((point.x - 21) / grid.cw)))
    let cell = Int(point.y / grid.ch) * cols + col
    let slot = (board.paged ? board.page * plan.size : 0) + cell
    // A pause at the edge can make a space. Moving back to the core of
    // that same cell must still allow a merge with the original occupant.
    let prior = pendingInsertion == slot ? beforeGap : nil
    let shown = prior ?? proposed
    let target = shown.indices.contains(slot) ? shown[slot] : ""
    if originFolder == nil, !target.isEmpty, !plan.ids.contains(target),
       plan.ids.allSatisfy({ grid.lib.apps[$0] != nil }) {
      let folder = grid.lib.layout.groups[target] != nil
      let inset = grid.side * (merge == target ? 0.015 : (folder ? 0.045 : 0.115))
      let core = grid.icon(cell).insetBy(dx: inset, dy: inset)
      let center = NSPoint(x: point.x + grid.dragOffset.x, y: point.y + grid.dragOffset.y)
      if core.contains(point) || core.contains(center) {
        clearGap()
        if let prior {
          proposed = prior
          destination = -1
          layout()
        }
        arm(target)
      } else if prior == nil {
        arm(nil)
        gap(slot)
      }
      return
    }
    clearGap()
    arm(nil)
    if plan.ids.contains(target) {
      if !board.paged { layout() }
      return
    }
    if destination != slot || !board.paged || (proposed == plan.base && target.isEmpty) {
      destination = slot
      proposed = plan.arranged(at: slot)
      layout()
    }
  }
  // The model is committed immediately. Existing views cover just the cells
  // still settling, and a new press can interrupt the transition at any time.
  func land(in folder: String, replacing target: String, at index: Int) {
    let lead = floater.id
    for (i, id) in board.visible.enumerated() where !id.isEmpty {
      let old = id == folder ? target : id
      guard let tile = tiles.removeValue(forKey: old) else { continue }
      let rect = frame(i)
      if id != folder && tile.frame == rect && tile.layer?.animation(forKey: "move") == nil {
        tile.removeFromSuperview()
        continue
      }
      grid.landing[id] = tile
      if board.editing { grid.tiles.first(where: { $0.id == id })?.isHidden = true }
      if id == folder {
        tile.id = folder
        tile.artwork.excluding = lead
        tile.highlight(false, motion: true)
        tile.artwork.needsDisplay = true
        tile.needsDisplay = true
      }
      tile.glide(to: rect, animated: true)
    }
    grid.arriving = floater
    grid.needsDisplay = true
    let cell = grid.icon(index)
    let slot = grid.lib.children(folder).firstIndex(of: lead) ?? 9
    let thumbnail = grid.thumbnail(slot < 9 ? slot : 4, in: cell)
    let end = board.convert(thumbnail, from: grid)
    let v = floater
    var rect = v.frame
    rect.origin = NSPoint(x: end.midX - rect.width/2, y: end.midY - 4 - grid.side/2)
    v.glide(to: rect, animated: true)
    guard let artwork = v.artwork.layer else { grid.finishLanding(); return }
    let start = artwork.presentation()?.transform ?? artwork.transform
    artwork.removeAnimation(forKey: "lift")
    let shrink = CABasicAnimation(keyPath: "transform")
    shrink.fromValue = NSValue(caTransform3D: start)
    shrink.toValue = NSValue(caTransform3D: zoom(artwork, scale: end.width / grid.side))
    shrink.duration = 0.235
    shrink.timingFunction = CAMediaTimingFunction(controlPoints: 0.3, 0.05, 0.22, 1)
    shrink.fillMode = .forwards
    shrink.isRemovedOnCompletion = false
    v.artwork.layer?.add(shrink, forKey: "land")
    if slot >= 9 {
      let fade = CABasicAnimation(keyPath: "opacity")
      fade.fromValue = 1
      fade.toValue = 0
      fade.duration = 0.24
      fade.fillMode = .forwards
      fade.isRemovedOnCompletion = false
      v.layer?.add(fade, forKey: "absorb")
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.265) { [weak grid, weak v] in
      guard let grid, let v, grid.arriving === v else { return }
      grid.finishLanding()
    }
  }
  func end(cancel: Bool = false) {
    if cancel { board.motion.reset() } else { board.motion.finishForDrop() }
    edgeTicket += 1
    gapWork?.cancel()
    let b = board
    defer {
      for tile in tiles.values { tile.removeFromSuperview() }
      tiles.removeAll()
    }
    grid.session = nil
    grid.dragging = false
    grid.down = nil
    b.selection = []
    let source = extractedFrom.flatMap { grid.lib.layout.groups[$0] } ?? b.list
    if cancel || plan.base != b.list || originFolder != b.folder
      || !plan.ids.allSatisfy({ source.contains($0) })
    {
      b.page = startPage
      floater.removeFromSuperview()
      b.refresh()
      return
    }
    if let pendingInsertion, merge == nil {
      proposed = plan.arranged(at: pendingInsertion)
    }
    // Dropping back on the source keeps the original order.
    let returnedToSource = merge != nil && merge == extractedFrom
    if !returnedToSource && (proposed != plan.base || merge != nil) {
      grid.lib.place(proposed, folder: originFolder, merge: merge, ids: plan.ids)
    }
    b.refresh()
    if motion, let merge, let i = b.visible.firstIndex(where: {
      grid.lib.layout.groups[$0]?.contains(floater.id) == true
    }) {
      land(in: b.visible[i], replacing: merge, at: i)
      return
    }
    guard motion, let n = b.visible.firstIndex(of: merge ?? floater.id) else {
      floater.removeFromSuperview()
      return
    }
    let r = b.convert(frame(n), from: grid)
    let v = floater
    NSAnimationContext.runAnimationGroup { ctx in
      ctx.duration = 0.15
      ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.16, 0.78, 0.3, 1)
      v.animator().setFrameOrigin(r.origin)
      v.animator().alphaValue = 0
    } completionHandler: {
      Task { @MainActor in v.removeFromSuperview() }
    }
  }
}
