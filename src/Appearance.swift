import AppKit

@MainActor func statusImage(_ index: Int) -> NSImage? {
  if index == 4 { return nil }
  let alternatives = [
    1: "square.grid.3x3.fill", 2: "square.grid.2x2", 3: "w.circle.fill", 5: "command",
  ]
  if let symbol = alternatives[index] {
    return NSImage(systemSymbolName: symbol, accessibilityDescription: "WMOS")
  }
  // The lifted tile of mark A, optically aligned at menu bar size.
  let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
    NSColor.black.setFill()
    for (x, y) in [(1, 1), (1, 10), (10, 1)] {
      NSBezierPath(
        roundedRect: NSMakeRect(CGFloat(x), CGFloat(y), 7, 7),
        xRadius: 1.8, yRadius: 1.8
      ).fill()
    }
    let diamond = NSBezierPath(roundedRect: NSMakeRect(-3, -3, 6, 6), xRadius: 1.35, yRadius: 1.35)
    var transform = AffineTransform()
    transform.translate(x: 14, y: 14)
    transform.rotate(byDegrees: 45)
    diamond.transform(using: transform)
    diamond.fill()
    return true
  }
  image.isTemplate = true
  image.accessibilityDescription = "WMOS"
  return image
}

extension Prefs {
  // Leave contrast for the labels at maximum transparency.
  func tintOpacity(fullscreen: Bool, reduced: Bool) -> Double {
    if fullscreen && wallpaper {
      return glass && !reduced ? 0.86 - 0.44 * clarity : 0.47
    }
    guard glass && !reduced else { return 1 }
    return 1 - pow(clarity, 0.74) * (fullscreen ? 0.79 : 0.85)
  }
}

extension Launcher {
  func addBackground(to container: NSView, on screen: NSScreen) {
    let p = lib.p
    let bounds = container.bounds
    let metrics = LauncherMetrics(bounds.size, full: p.full)
    func frame(_ r: NSRect) -> NSRect {
      NSMakeRect(r.minX, bounds.height - r.maxY, r.width, r.height)
    }
    if p.full && p.wallpaper {
      let photo = NSView(frame: bounds)
      photo.wantsLayer = true
      photo.layer?.backgroundColor = NSColor(white: 0.11, alpha: 1).cgColor
      let wallpaperLayer = CALayer()
      wallpaperLayer.frame = photo.bounds
      wallpaperLayer.contentsGravity = .resizeAspectFill
      photo.layer?.addSublayer(wallpaperLayer)
      let shade = CALayer()
      shade.frame = bounds
      shade.backgroundColor =
        NSColor.black.withAlphaComponent(
          p.tintOpacity(
            fullscreen: true,
            reduced: NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency)
        ).cgColor
      photo.layer?.addSublayer(shade)
      container.addSubview(photo)
      desktop.prepare(screen, in: wallpaperLayer)
    } else {
      container.addSubview(
        LauncherGlass(
          p.full ? bounds : frame(metrics.body), radius: p.full ? 0 : 38, search: false, settings: p
        ))
    }
    container.addSubview(
      LauncherGlass(
        frame(metrics.search), radius: metrics.search.height / 2, search: true, settings: p))
  }
}
