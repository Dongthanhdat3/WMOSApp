import AppKit

struct LauncherMetrics {
  let search: NSRect, body: NSRect
  init(_ size: NSSize, full: Bool) {
    let w = size.width
    let h = size.height
    let height = min(90, max(54, floor(h * 0.14)))
    let width = min(520, w - 28)
    let top: CGFloat = full ? max(32, round(h * 0.046)) : 0
    search = NSMakeRect(round((w - width) / 2), top, width, height)
    let y = search.maxY + 11
    body = NSMakeRect(0, y, w, max(1, h - y))
  }
}

@MainActor final class LauncherGlass: NSView {
  override func hitTest(_ point: NSPoint) -> NSView? { nil }
  init(_ frame: NSRect, radius: CGFloat, search: Bool, settings: Prefs) {
    super.init(frame: frame)
    wantsLayer = true
    appearance = NSAppearance(named: .darkAqua)
    layer?.cornerRadius = radius
    layer?.cornerCurve = .continuous
    layer?.masksToBounds = true
    let workspace = NSWorkspace.shared
    let clear = settings.glass && !workspace.accessibilityDisplayShouldReduceTransparency
    let level = clear ? settings.clarity : 0
    if level > 0 {
      let glass = NSGlassEffectView(frame: bounds)
      glass.style = .clear
      glass.cornerRadius = radius
      glass.contentView = NSView(frame: bounds)
      addSubview(glass)
    }
    let veil = NSView(frame: bounds)
    veil.wantsLayer = true
    let wash = CAGradientLayer()
    wash.frame = bounds
    wash.startPoint = CGPoint(x: 0.5, y: 1)
    wash.endPoint = CGPoint(x: 0.5, y: 0)
    let stops = search ? [0.075, 0.22, 0.49] : [0.61, 0.69, 0.80]
    let light = pow(level, 0.66) * (workspace.accessibilityDisplayShouldIncreaseContrast ? 0.50 : 1)
    wash.colors = stops.map {
      NSColor(white: search ? 0.025 : 0.065, alpha: 1 - light * $0).cgColor
    }
    veil.layer?.addSublayer(wash)
    addSubview(veil)
    layer?.borderWidth = workspace.accessibilityDisplayShouldIncreaseContrast ? 1 : 0.6
    layer?.borderColor = NSColor.white.withAlphaComponent(level > 0 ? 0.24 : 0.16).cgColor
  }
  required init?(coder: NSCoder) { fatalError() }
}

enum AppGroup: Int, CaseIterable {
  case work, tools, play, social, create, read, other
  var name: String {
    [
      "Hiệu suất & Tài chính", "Tiện ích", "Giải trí", "Xã hội", "Sáng tạo", "Thông tin & Đọc",
      "Khác",
    ][rawValue]
  }
  static func group(_ app: Item) -> Self {
    let cat = app.category.lowercased().components(separatedBy: ".").last ?? ""
    let id = app.id.lowercased()
    if cat.hasSuffix("games") { return .play }
    switch cat {
    case "business", "finance", "productivity": return .work
    case "utilities", "developer-tools", "navigation", "weather": return .tools
    case "entertainment", "sports", "music": return .play
    case "social-networking", "social-media": return .social
    case "graphics-design", "photography", "video", "design": return .create
    case "news", "education", "reference", "books", "magazines-newspapers": return .read
    default:
      switch id {
      case "com.apple.safari", "com.google.chrome", "com.brave.browser", "org.mozilla.firefox",
        "com.apple.preview", "com.apple.ibooks", "com.apple.dictionary":
        return .read
      case "com.apple.iphoto", "com.apple.photos", "org.blenderfoundation.blender",
        "com.apple.freeform":
        return .create
      case "com.apple.facetime", "com.apple.mobilephone", "com.apple.ichat", "com.apple.messages",
        "com.vng.zalo":
        return .social
      case "com.apple.music", "com.apple.tv", "com.apple.chess", "com.spotify.client": return .play
      case "com.apple.mail", "com.apple.ical", "com.apple.notes", "com.openai.chat",
        "com.anthropic.claudefordesktop", "com.microsoft.word", "com.microsoft.excel",
        "com.microsoft.powerpoint":
        return .work
      case "com.apple.systempreferences", "com.apple.terminal", "com.apple.calculator",
        "com.apple.findmy", "com.apple.maps", "com.apple.passwords", "vn.cp.clipboard":
        return .tools
      default: return .other
      }
    }
  }
}

// NSTextView owns the caret, selection, composition and blink cycle. Only the
// empty-field glow is decorative. It never receives mouse events.
final class CaretLight: NSView {
  override func hitTest(_ point: NSPoint) -> NSView? { nil }
  override func draw(_ dirtyRect: NSRect) {
    for (y, c) in [(0.7, NSColor.systemCyan), (0.32, NSColor.systemOrange)] {
      let center = CGPoint(x: bounds.midX, y: bounds.height * y)
      guard let cg = NSGraphicsContext.current?.cgContext,
        let gradient = CGGradient(
          colorsSpace: CGColorSpaceCreateDeviceRGB(),
          colors: [c.withAlphaComponent(0.48).cgColor, c.withAlphaComponent(0).cgColor] as CFArray,
          locations: nil)
      else { continue }
      cg.drawRadialGradient(
        gradient, startCenter: center, startRadius: 0, endCenter: center, endRadius: 12, options: []
      )
    }
  }
}

struct ChromeState: Equatable {
  let size: NSSize
  let full, empty, editing: Bool
  let heading: String?
  let category: AppGroup?
}

extension Board {
  static let applicationsMark: NSImage = {
    let image = NSImage(size: NSSize(width: 27, height: 26), flipped: true) { _ in
      NSColor.black.setStroke()
      let pen = NSBezierPath()
      pen.lineCapStyle = .round
      pen.lineWidth = 3.4
      for (x1, y1, x2, y2) in [
        (11.0, 3.5, 22.5, 23.0), (15.8, 3.5, 8.8, 15.4), (6.3, 19.8, 4.5, 23.0),
        (2.0, 17.8, 14.9, 17.8), (20.0, 17.8, 25.0, 17.8),
      ] {
        pen.move(to: NSPoint(x: x1, y: y1))
        pen.line(to: NSPoint(x: x2, y: y2))
      }
      pen.stroke()
      return true
    }
    image.isTemplate = true
    image.accessibilityDescription = "Tìm ứng dụng"
    return image
  }()
  func installGroups() {
    for group in AppGroup.allCases {
      let b = NSButton(title: group.name, target: self, action: #selector(filterGroup(_:)))
      b.tag = group.rawValue
      b.isBordered = false
      b.wantsLayer = true
      b.layer?.cornerCurve = .continuous
      b.layer?.cornerRadius = 11
      b.focusRingType = .default
      b.setAccessibilityLabel(group.name)
      b.toolTip = group.name
      addSubview(b)
      chips.append(b)
    }
    glow.setAccessibilityElement(false)
    header.addSubview(glow, positioned: .below, relativeTo: field)
  }
  @objc func filterGroup(_ sender: NSButton) {
    guard grid.session == nil, folder == nil, query.isEmpty else { return }
    if category == nil {
      homePage = page
      homeOffset = scroller.contentView.bounds.origin
    }
    category = category == AppGroup(rawValue: sender.tag) ? nil : AppGroup(rawValue: sender.tag)
    selection = []
    focus = nil
    editing = false
    page = category == nil ? homePage : 0
    refresh()
    scroller.contentView.scroll(to: category == nil ? homeOffset : .zero)
    window?.makeFirstResponder(field)
  }
  func setUpChrome(_ metrics: LauncherMetrics) {
    let state = ChromeState(
      size: bounds.size, full: lib.p.full, empty: query.isEmpty, editing: editing,
      heading: folder.map { lib.name($0) }, category: category)
    guard state != lastChrome else {
      syncCaret()
      return
    }
    let relayout =
      lastChrome?.size != state.size || lastChrome?.full != state.full
      || lastChrome?.category != state.category
    lastChrome = state
    let opened = folder != nil
    let w = bounds.width
    header.frame = metrics.search
    let width = header.bounds.width
    let h = header.bounds.height
    let inset = round(min(26, h * 0.26))
    let center = round(h / 2)
    heading.isHidden = !opened
    heading.frame = NSMakeRect(inset + 48, center - 14, width - 2 * inset - 96, 28)
    heading.textColor = .white
    heading.font = .systemFont(ofSize: 20, weight: .semibold)
    heading.stringValue = folder.map { lib.name($0) } ?? ""
    back.frame = NSMakeRect(inset, center - 20, 42, 40)
    more.frame = NSMakeRect(width - inset - 42, center - 20, 42, 40)
    more.isHidden = opened
    more.image = symbol(editing ? "checkmark.circle.fill" : "ellipsis", "Tùy chọn")
    back.image = opened ? symbol("chevron.left", "Quay lại") : Self.applicationsMark
    back.symbolConfiguration = opened ? .init(pointSize: 17, weight: .medium) : nil
    more.symbolConfiguration = .init(pointSize: 19, weight: .semibold)
    for b in [back, more] { b.contentTintColor = NSColor.white.withAlphaComponent(0.69) }
    let left = back.frame.maxX + 7
    field.frame =
      opened ? NSMakeRect(0, 0, 1, 1) : NSMakeRect(left, center - 15, width - 2 * left, 32)
    field.alphaValue = opened ? 0 : 1
    field.font = .systemFont(ofSize: 22, weight: .regular)
    field.textColor = .white
    field.placeholderAttributedString = NSAttributedString(
      string: "Tìm ứng dụng",
      attributes: [
        .foregroundColor: NSColor.white.withAlphaComponent(0.65), .font: field.font!,
      ])
    glow.frame = NSMakeRect(left - 11, center - 23, 26, 46)
    syncCaret()
    sheet.isHidden = !opened
    sheet.frame = metrics.body
    sheet.layer?.cornerRadius = lib.p.full ? 0 : 38
    sheet.layer?.backgroundColor = NSColor(white: 0.09, alpha: 0.29).cgColor
    sheet.layer?.borderColor = NSColor.white.withAlphaComponent(0.10).cgColor
    if !relayout {
      for button in chips { button.isHidden = opened || !query.isEmpty }
      return
    }
    let available = min(w - 40, 1050)
    let gap: CGFloat = available < 690 ? 4 : 8
    let font = NSFont.systemFont(ofSize: available < 710 ? 12 : 15, weight: .medium)
    let natural = chips.map {
      ceil(($0.title as NSString).size(withAttributes: [.font: font]).width) + 18
    }
    let free = available - gap * CGFloat(chips.count - 1) - natural.reduce(0, +)
    let twoRows = free < 0
    let rows = twoRows ? [0..<4, 4..<7] : [0..<7]
    for (row, indices) in rows.enumerated() {
      let target = available - gap * CGFloat(indices.count - 1)
      var widths = indices.map { natural[$0] }
      let remaining = target - widths.reduce(0, +)
      if remaining >= 0 {
        var budget = target
        for (k, i) in widths.indices.sorted(by: { widths[$0] > widths[$1] }).enumerated() {
          widths[i] = max(widths[i], floor(budget / CGFloat(widths.count - k)))
          budget -= widths[i]
        }
      } else {
        widths = widths.map { floor($0 * target / (target - remaining)) }
      }
      var x = round((w - available) / 2)
      for i in indices {
        let button = chips[i]
        let selected = category?.rawValue == i
        button.isHidden = opened || !query.isEmpty
        button.frame = NSMakeRect(
          x, metrics.body.minY + 18 + CGFloat(row) * 30, widths[i - indices.lowerBound], 26)
        button.attributedTitle = NSAttributedString(
          string: button.title,
          attributes: [
            .font: font,
            .foregroundColor: NSColor.white.withAlphaComponent(selected ? 1 : 0.93),
          ])
        button.layer?.backgroundColor =
          NSColor.white.withAlphaComponent(selected ? 0.28 : 0.095).cgColor
        button.setAccessibilityValue(selected ? "Đã chọn" : "")
        x = button.frame.maxX + gap
      }
    }
  }
  func syncCaret() {
    let editor = field.currentEditor() as? NSTextView
    editor?.insertionPointColor = .white
    glow.isHidden =
      folder != nil || !query.isEmpty || editor == nil || !lib.p.glass
      || NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
  }
  func controlTextDidBeginEditing(_ obj: Notification) { syncCaret() }
  func controlTextDidEndEditing(_ obj: Notification) { glow.isHidden = true }
}
