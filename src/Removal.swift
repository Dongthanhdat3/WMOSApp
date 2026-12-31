import SwiftUI

extension Launcher {
  func removable(_ id: String) -> Bool {
    guard let a = lib.apps[id] else { return false }
    let path = URL(fileURLWithPath: a.path).resolvingSymlinksInPath().path
    return !a.system && !path.hasPrefix("/System/") && !path.hasPrefix("/Library/Apple/")
      && path != Bundle.main.bundlePath
  }
  func remove(_ id: String) {
    guard let item = lib.apps[id], removable(id), !busy else { return }
    busy = true
    syncMargin()
    let w = NSWindow(
      contentRect: NSMakeRect(0, 0, 600, 566), styleMask: [.titled, .fullSizeContentView],
      backing: .buffered, defer: false)
    w.isReleasedWhenClosed = false
    w.titlebarAppearsTransparent = true
    w.titleVisibility = .hidden
    w.backgroundColor = .white
    w.appearance = NSAppearance(named: .aqua)
    w.contentView = NSHostingView(
      rootView: Removal(item: item).environment(\.locale, Locale(identifier: "vi"))
        .ignoresSafeArea())
    w.center()
    w.level = .modalPanel
    panel.level = .floating
    cover = w
    panel.addChildWindow(w, ordered: .above)
    w.makeKeyAndOrderFront(nil)
  }
  func finishRemoval() {
    if let cover {
      panel.removeChildWindow(cover)
      cover.orderOut(nil)
      self.cover = nil
    }
    busy = false
    board.option = false
    board.editing = false
    board.refresh()
    panel.level = lib.p.full && lib.p.hideDock ? .popUpMenu : .floating
    panel.makeKeyAndOrderFront(nil)
    panel.makeFirstResponder(board.field)
  }
}
struct Removal: View {
  let item: Item
  let host = Launcher.shared
  @LocalState var pieces = [Piece]()
  @LocalState var selected = Set<String>()
  @LocalState var folded = Set<String>()
  @LocalState var scanning = true
  @LocalState var blocked = Set<String>()
  @LocalState var working = false
  @LocalState var scanID = 0
  var checked: [Piece] { pieces.filter { selected.contains($0.id) } }
  var defaults: Set<String> { Set(pieces.filter { $0.automatic }.map(\.id)) }
  var sections: [String] {
    pieces.reduce(into: [String]()) { if !$0.contains($1.section) { $0.append($1.section) } }
  }
  func bytes(_ list: [Piece]) -> String {
    ByteCountFormatter.string(fromByteCount: list.reduce(0) { $0 + $1.bytes }, countStyle: .file)
      .replacingOccurrences(of: "Zero KB", with: "0 KB")
  }
  func mark(_ ids: Set<String>) -> Binding<Bool> {
    Binding(
      get: { ids.isSubset(of: selected) },
      set: { if $0 { selected.formUnion(ids) } else { selected.subtract(ids) } })
  }
  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 8) {
        Image(nsImage: host.lib.icon(item.id)).resizable().frame(
          width: 48, height: 48)
        VStack(alignment: .leading, spacing: 5) {
          Text(item.name).font(.system(size: 15, weight: .bold))
          Text(
            scanning
              ? "Đang tính dung lượng…"
              : "\(bytes(pieces.filter{selected.contains($0.id)})) / \(bytes(pieces))"
          ).font(.system(size: 11.5)).foregroundStyle(.secondary)
        }
        Spacer()
        if scanning || working {
          ProgressView().controlSize(.small)
          Text(working ? "Đang chuyển…" : "Đang quét…").foregroundStyle(.secondary)
        } else {
          Menu {
            Button("Chọn mục khớp chính xác") { selected = defaults }
            Button("Chỉ chọn tệp ứng dụng") { selected = Set(pieces.filter { $0.match == .app }.map(\.id)) }
            Button("Chỉ chọn bộ nhớ đệm") {
              selected = Set(pieces.filter { $0.section == "Bộ nhớ đệm" && $0.automatic }.map(\.id))
            }
            Divider()
            Button("Quét lại") { scanID += 1 }
          } label: {
            HStack(spacing: 5) {
              Text("Đã chọn \(selected.count)/\(pieces.count) mục")
              Image(systemName: "chevron.down").font(.caption)
            }
          }.fixedSize()
        }
      }.padding(20)
      Divider()
      ScrollView {
        VStack(spacing: 0) {
          if !blocked.isEmpty {
            HStack(alignment: .top) {
              Image(systemName: "lock.fill").foregroundStyle(.secondary)
              Text(
                "Không đọc được một số mục trong " + blocked.sorted().joined(separator: ", ")
                  + ". Dung lượng có thể chưa đầy đủ."
              ).font(.system(size: 11.5)).fixedSize(horizontal: false, vertical: true)
              Spacer()
              Button("Quét lại") { scanID += 1 }.foregroundStyle(.blue)
            }.padding(.vertical, 8)
          }
          if !scanning && pieces.isEmpty { Text("Không tìm thấy tệp ứng dụng.").padding(20) }
          ForEach(sections, id: \.self) { section in
            let items = pieces.filter { $0.section == section }
            HStack {
              Toggle(section, isOn: mark(Set(items.map(\.id)))).foregroundStyle(.secondary)
              if items.count > 1 {
                Text("· " + bytes(items)).font(.system(size: 11.5)).foregroundStyle(.secondary)
              }
              Spacer()
              Button {
                if folded.contains(section) {
                  folded.remove(section)
                } else {
                  folded.insert(section)
                }
              } label: {
                Image(systemName: folded.contains(section) ? "chevron.right" : "chevron.down")
                  .foregroundStyle(.secondary).frame(width: 20)
              }
            }.frame(height: 30)
            if !folded.contains(section) { ForEach(items) { piece in entry(piece) } }
            Divider().padding(.leading, 26)
          }
        }.padding(.horizontal, 20).padding(.vertical, 10)
      }.disabled(working)
      Divider()
      HStack {
        Toggle("Tất cả", isOn: mark(Set(pieces.map(\.id)))).disabled(
          scanning || pieces.isEmpty || working)
        Spacer()
        Button {
          host.finishRemoval()
        } label: {
          Text("Hủy").frame(width: 74)
        }.buttonStyle(GreyButton()).keyboardShortcut(.cancelAction).disabled(working)
        Button {
          trash()
        } label: {
          Text("Chuyển vào Thùng rác")
        }.buttonStyle(GreyButton(blue: true)).disabled(selected.isEmpty || scanning || working)
          .opacity(
            selected.isEmpty ? 0.5 : 1)
      }.frame(height: 64).padding(.horizontal, 20)
    }.frame(width: 600, height: 566).background(Color.white).buttonStyle(.plain).toggleStyle(
      .checkbox
    ).tint(.blue)
      .task(id: scanID) {
        scanning = true
        let task = Task.detached(priority: .userInitiated) {
          #if TEST
            if item.id == "vn.wmos.sampletest" {
              return CleanupScan.run(
                item, fixture: URL(fileURLWithPath: fm.currentDirectoryPath + "/MockHome"))
            }
          #endif
          return CleanupScan.run(item)
        }
        let result = await withTaskCancellationHandler(
          operation: { await task.value }, onCancel: { task.cancel() })
        guard !Task.isCancelled else { return }
        pieces = result.items
        selected = Set(result.items.filter { $0.automatic }.map(\.id))
        blocked = result.blocked
        scanning = false
      }
  }
  func entry(_ piece: Piece) -> some View {
    HStack(spacing: 7) {
      Toggle("", isOn: mark([piece.id])).labelsHidden()
      Image(
        nsImage: piece.match == .app
          ? host.lib.icon(item.id) : NSWorkspace.shared.icon(forFile: piece.id)
      ).resizable().frame(
        width: 25, height: 25)
      VStack(alignment: .leading, spacing: 2) {
        HStack(spacing: 5) {
          Text(piece.innerApp == nil ? fm.displayName(atPath: piece.id) : "Thư mục · " + piece.url.lastPathComponent).lineLimit(1).truncationMode(.middle)
          if let warning = piece.warning {
            Text(warning).font(.system(size: 10.5, weight: .medium)).foregroundStyle(
              Color(nsColor: .systemOrange)
            ).fixedSize()
          }
        }
        Text((piece.id as NSString).abbreviatingWithTildeInPath).font(.system(size: 11))
          .foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle).help(piece.id)
      }
      Spacer(minLength: 4)
      Text((piece.partial ? "≥ " : "") + bytes([piece])).font(.system(size: 11.5)).foregroundStyle(
        .secondary)
      Button {
        NSWorkspace.shared.activateFileViewerSelecting([piece.url])
      } label: {
        Image(systemName: "magnifyingglass").font(.system(size: 9)).frame(width: 18, height: 18)
          .background(.black.opacity(0.08), in: Circle())
      }.help("Hiển thị trong Finder")
    }.padding(.leading, 18).frame(height: 44)
  }
  func trash() {
    let items = checked
    guard !working, !items.isEmpty, host.removable(item.id),
      host.lib.apps[item.id]?.path == item.path
    else { return }
    if !NSRunningApplication.runningApplications(withBundleIdentifier: item.id).isEmpty {
      host.alert("\(item.name) đang chạy", "Hãy lưu tài liệu và thoát ứng dụng trước khi gỡ.")
      return
    }
    let risky = items.filter { !$0.automatic }
    var notice =
      "Bạn đã chọn \(bytes(items)). Dữ liệu đã lưu và cài đặt trong những mục này cũng sẽ được chuyển vào Thùng rác."
    if let main = items.first(where: { $0.innerApp != nil }) {
      notice += "\n\nBao gồm thư mục cài đặt " + main.id + "."
    }
    notice += "\n\nNếu cần quyền, Finder có thể yêu cầu xác thực. Dung lượng chỉ được giải phóng sau khi dọn Thùng rác."
    if !risky.isEmpty {
      notice +=
        "\n\nCó \(risky.count) mục cần kiểm tra, có thể ảnh hưởng đến ứng dụng khác.\n"
        + risky.prefix(5).map { $0.id }.joined(separator: "\n")
    }
    if !host.confirm("Chuyển \(items.count) mục vào Thùng rác?", notice, "Chuyển vào Thùng rác") {
      return
    }
    guard pieces.first(where: { $0.match == .app })?.unchanged == true,
      items.allSatisfy({ $0.unchanged })
    else {
      host.alert("Danh sách tệp đã thay đổi", "Sixtwo Launch sẽ quét lại trước khi bạn tiếp tục.")
      scanID += 1
      return
    }
    working = true
    Task {
      var errors = [String]()
      var moved = Set<String>()
      var failed: URL?
      for part in items.sorted(by: { $0.match == .app && $1.match != .app }) {
        do {
          try await Trash.move(part)
          moved.insert(part.id)
        } catch {
          failed = failed ?? part.url
          errors.append(part.id + "\n" + (error is CancellationError ? "Đã hủy." : error.localizedDescription))
          if part.match == .app || error is CancellationError { break }
        }
      }
      working = false
      host.lib.note("Đã chuyển \(moved.count)/\(items.count) mục vào Thùng rác.")
      if let failed {
        let alert = NSAlert()
        alert.messageText = "Đã chuyển \(moved.count)/\(items.count) mục"
        alert.informativeText = errors.prefix(3).joined(separator: "\n\n")
        alert.addButton(withTitle: "Đóng")
        alert.addButton(withTitle: "Hiện trong Finder")
        if alert.runModal() == .alertSecondButtonReturn {
          NSWorkspace.shared.activateFileViewerSelecting([failed])
        }
        if moved.isEmpty { return }
      }
      host.finishRemoval()
      host.lib.scan()
    }
  }
}
