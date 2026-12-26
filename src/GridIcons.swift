import AppKit

// Materialise image representations on a worker. A lazy NSImage can otherwise read
// an entire icon family on the first draw, even after the app list is warm.
extension Item {
  nonisolated func renderedIcon() -> CGImage? {
    autoreleasepool {
      let source = iconSource?.image() ?? NSWorkspace.shared.icon(forFile: path)
      let pixels = 192
      guard
        let bitmap = NSBitmapImageRep(
          bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
          bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
          colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
        let context = NSGraphicsContext(bitmapImageRep: bitmap)
      else { return nil }
      NSGraphicsContext.saveGraphicsState()
      defer { NSGraphicsContext.restoreGraphicsState() }
      NSGraphicsContext.current = context
      context.imageInterpolation = .high
      source.draw(
        in: NSRect(x: 0, y: 0, width: pixels, height: pixels), from: .zero, operation: .copy,
        fraction: 1)
      return bitmap.cgImage
    }
  }
}

@MainActor final class GridIcons {
  private var queue = [String]()
  private var queued = Set<String>()
  private var active = Set<String>()
  private var changed = Set<String>()
  private var delivery: Task<Void, Never>?
  private var protected = Set<String>()
  private let placeholder =
    NSImage(systemSymbolName: "app.dashed", accessibilityDescription: nil) ?? NSImage()

  func stop() {
    queue.removeAll()
    queued.removeAll()
    protected.removeAll()
  }
  // Replace speculative work on navigation, leaving any in-flight decodes intact.
  func prepare(_ primary: [String], ahead: [String], library: Library) {
    let groups = library.layout.groups
    func front(_ ids: [String]) -> [String] {
      ids.flatMap { id in groups[id].map { Array($0.prefix(9)) } ?? [id] }
    }
    let first = front(primary)
    protected = Set(first)
    let folders = primary.compactMap { groups[$0] }.flatMap {
      Array($0.dropFirst(9).prefix(library.p.capacity))
    }
    queue.removeAll(keepingCapacity: true)
    queued.removeAll(keepingCapacity: true)
    for id in first + front(ahead) + folders
    where !id.isEmpty && library.icons[id] == nil && !active.contains(id) && library.apps[id] != nil
      && queued.insert(id).inserted
    {
      queue.append(id)
    }
    pump(library)
  }
  func image(_ id: String, library: Library) -> NSImage {
    if let hit = library.icons[id] { return hit }
    if !active.contains(id), library.apps[id] != nil, queued.insert(id).inserted {
      queue.insert(id, at: 0)
      pump(library)
    }
    return placeholder
  }
  private func pump(_ library: Library) {
    while active.count < 2 && !queue.isEmpty {
      let key = queue.removeFirst()
      queued.remove(key)
      guard let app = library.apps[key], library.icons[key] == nil, active.insert(key).inserted
      else { continue }
      let priority: TaskPriority = protected.contains(key) ? .userInitiated : .utility
      Task {
        let rendered = await Task.detached(priority: priority) { app.renderedIcon() }.value
        active.remove(key)
        defer { pump(library) }
        guard let current = library.apps[key] else { return }
        guard current == app else {
          if queued.insert(key).inserted { queue.insert(key, at: 0) }
          return
        }
        guard library.icons[key] == nil else { return }
        library.storeIcon(
          rendered.map { NSImage(cgImage: $0, size: NSMakeSize(128, 128)) } ?? placeholder,
          for: key, keeping: protected)
        changed.insert(key)
        if delivery == nil {
          delivery = Task {
            try? await Task.sleep(for: .milliseconds(16))
            delivery = nil
            let ids = changed
            changed.removeAll(keepingCapacity: true)
            guard let board = Launcher.shared.board, board.window?.isVisible == true else { return }
            board.grid.didLoadIcons(ids)
          }
        }
      }
    }
  }
}

extension Grid {
  func didLoadIcons(_ keys: Set<String>) {
    func refresh(_ ids: [String], on view: NSView) {
      let area = view.visibleRect
      for i in rows(in: area, count: ids.count) {
        let id = ids[i]
        if keys.contains(id)
          || lib.layout.groups[id]?.prefix(9).contains(where: keys.contains) == true
        {
          view.setNeedsDisplay(cell(i))
          if let tile = tiles.first(where: { $0.id == id }) { tile.needsDisplay = true }
        }
      }
    }
    refresh(board.visible, on: self)
    if board.motion.engaged {
      let other = board.motion.neighbor
      if other.ids.contains(where: { keys.contains($0) ||
          lib.layout.groups[$0]?.prefix(9).contains(where: keys.contains) == true }) {
        other.updateIcons(keys,grid:self)
      }
    }
  }
  func rows(in area: NSRect, count: Int) -> Range<Int> {
    guard ch > 0, !area.isEmpty else { return 0..<0 }
    let cols = lib.p.cols
    let start = min(count, max(0, Int(floor(area.minY / ch)) * cols))
    let end = min(count, max(start, Int(ceil(area.maxY / ch)) * cols))
    return start..<end
  }
}
