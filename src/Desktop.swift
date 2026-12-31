import AppKit
import CoreImage
import ImageIO

// Decode at the display resolution (or less for blur) and crop before blurring.
private struct DesktopKey: Equatable, Sendable {
  let url: URL
  let modified: Date?
  let width: Int, height: Int
  let blur: Bool
  init?(_ screen: NSScreen, blur: Bool) {
    guard let file = NSWorkspace.shared.desktopImageURL(for: screen) else { return nil }
    url = file
    modified =
      (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
    let factor = blur ? min(1, 960 / screen.frame.width) : screen.backingScaleFactor
    width = max(1, Int((screen.frame.width * factor).rounded()))
    height = max(1, Int((screen.frame.height * factor).rounded()))
    self.blur = blur
  }
  func render() -> CGImage? {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
    let options =
      [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceThumbnailMaxPixelSize: max(width, height) * 5 / 4,
        kCGImageSourceShouldCacheImmediately: true,
      ] as CFDictionary
    guard let original = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { return nil }
    let scale = max(
      CGFloat(width) / CGFloat(original.width), CGFloat(height) / CGFloat(original.height))
    let box = CGRect(x: 0, y: 0, width: width, height: height)
    var image = CIImage(cgImage: original).transformed(
      by: CGAffineTransform(scaleX: scale, y: scale))
    image = image.transformed(
      by: CGAffineTransform(
        translationX: box.midX - image.extent.midX, y: box.midY - image.extent.midY)
    ).cropped(to: box)
    if blur {
      image = image.clampedToExtent().applyingGaussianBlur(sigma: CGFloat(height) * 0.042).cropped(
        to: box)
    }
    return CIContext(options: [.cacheIntermediates: false]).createCGImage(image, from: box)
  }
}

@MainActor final class Desktop {
  private var key: DesktopKey?
  private var result: CGImage?
  private var preview: CGImage?
  private var pending: Task<CGImage?, Never>?
  func prepare(_ screen: NSScreen, in view: CALayer? = nil) {
    let p = Library.shared.p
    guard p.full, p.wallpaper, let current = DesktopKey(screen, blur: p.blur) else { return }
    if current != key || (pending == nil && result == nil) {
      if key?.url == current.url && key?.modified == current.modified {
        if let result { preview = result }
      } else {
        preview = nil
      }
      pending?.cancel()
      result = nil
      key = current
      pending = Task.detached(priority: .userInitiated) { current.render() }
    }
    if let result {
      view?.contents = result
      return
    }
    if let preview { view?.contents = preview }
    guard let pending else { return }
    Task { [weak view] in
      let rendered = await pending.value
      guard key == current else { return }
      result = rendered
      preview = nil
      self.pending = nil
      guard let view, let rendered else { return }
      if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
        let fade = CATransition()
        fade.type = .fade
        fade.duration = 0.14
        view.add(fade, forKey: "wallpaper")
      }
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      view.contents = rendered
      CATransaction.commit()
    }
  }
}

@MainActor func zoom(_ layer: CALayer, scale: CGFloat, toward point: CGPoint? = nil)
  -> CATransform3D
{
  let destination = point ?? CGPoint(x: layer.bounds.midX, y: layer.bounds.midY)
  let anchor = CGPoint(
    x: layer.bounds.width * layer.anchorPoint.x, y: layer.bounds.height * layer.anchorPoint.y)
  let x = (destination.x - anchor.x) * (1 - scale)
  let y = (destination.y - anchor.y) * (1 - scale)
  return CATransform3DScale(CATransform3DMakeTranslation(x, y, 0), scale, scale, 1)
}

final class FolderMargin: NSView {
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override func mouseDown(with event: NSEvent) { Launcher.shared.board.goBack() }
}
extension Launcher {
  func syncMargin() {
    guard board.folder != nil, panel.isVisible, !lib.p.full, !busy, let screen = panel.screen else {
      if margin?.isVisible == true { margin?.orderOut(nil) }
      return
    }
    if margin == nil {
      let m = NSPanel(
        contentRect: screen.visibleFrame, styleMask: [.borderless, .nonactivatingPanel],
        backing: .buffered, defer: false)
      m.backgroundColor = NSColor.black.withAlphaComponent(0.003)
      m.isOpaque = false
      m.hasShadow = false
      m.hidesOnDeactivate = true
      m.isReleasedWhenClosed = false
      m.contentView = FolderMargin(frame: NSRect(origin: .zero, size: screen.visibleFrame.size))
      m.collectionBehavior = [.transient, .fullScreenAuxiliary, .ignoresCycle, .moveToActiveSpace]
      margin = m
    }
    if margin?.isVisible == true, margin?.frame == screen.visibleFrame, margin?.level == panel.level
    {
      return
    }
    margin?.setFrame(screen.visibleFrame, display: false)
    margin?.level = panel.level
    margin?.order(.below, relativeTo: panel.windowNumber)
  }
  func cornerTransition(opening: Bool) {
    guard let view = surface, let layer = view.layer else { return }
    transitionID += 1
    let token = transitionID
    let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    let duration: Double = reduced ? 0.10 : (opening ? 0.225 : 0.210)
    let ease = opening || reduced
      ? CAMediaTimingFunction(controlPoints: 0.18, 0.54, 0.4, 1)
      : CAMediaTimingFunction(controlPoints: 0.24, 0.40, 0.44, 1)
    let from = layer.presentation()?.transform
    let resting = zoom(layer, scale: reduced ? 1 : 0.965)
    let transform = CABasicAnimation(keyPath: "transform")
    transform.fromValue = NSValue(
      caTransform3D: layer.animation(forKey: "corner") != nil
        ? (from ?? CATransform3DIdentity) : (opening ? resting : CATransform3DIdentity))
    transform.toValue = NSValue(caTransform3D: opening ? CATransform3DIdentity : resting)
    transform.duration = duration
    transform.timingFunction = ease
    transform.fillMode = .forwards
    transform.isRemovedOnCompletion = false
    layer.add(transform, forKey: "corner")
    closing = !opening
    NSAnimationContext.runAnimationGroup { context in
      context.duration = duration
      context.timingFunction = ease
      panel.animator().alphaValue = opening ? 1 : 0
    } completionHandler: { [weak self] in
      Task { @MainActor in
        guard let self, self.transitionID == token else { return }
        if !opening {
          self.hide()
        } else if Date().timeIntervalSince(self.lastScan) > 8 {
          self.lastScan = Date()
          self.lib.scan()
        }
        self.surface?.layer?.removeAnimation(forKey: "corner")
      }
    }
  }
}
