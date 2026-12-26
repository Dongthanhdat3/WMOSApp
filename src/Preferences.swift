import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

let groupBG = Color(white: 0.969)
struct GreyButton: ButtonStyle {
  var blue = false
  func makeBody(configuration c: Configuration) -> some View {
    c.label.font(.system(size: 13, weight: blue ? .medium : .regular)).padding(.horizontal, 12)
      .frame(minHeight: 24)
      .background(
        blue ? Color.blue : Color.black.opacity(c.isPressed ? 0.14 : 0.075),
        in: RoundedRectangle(cornerRadius: 6)
      )
      .foregroundStyle(blue ? Color.white : Color.primary).opacity(c.isPressed ? 0.79 : 1)
  }
}
struct Card<Content: View>: View {
  @ViewBuilder var content: () -> Content
  var body: some View {
    VStack(spacing: 0) { content() }.padding(.horizontal, 10).frame(maxWidth: .infinity).background(
      groupBG, in: RoundedRectangle(cornerRadius: 12))
  }
}
struct Row<Control: View>: View {
  let name: String, info: String
  @ViewBuilder var control: () -> Control
  init(_ name: String, _ info: String = "", @ViewBuilder control: @escaping () -> Control) {
    self.name = name
    self.info = info
    self.control = control
  }
  var body: some View {
    HStack(alignment: info.isEmpty ? .center : .top, spacing: 8) {
      VStack(alignment: .leading, spacing: 3) {
        Text(name).fixedSize(horizontal: false, vertical: true)
        if !info.isEmpty {
          Text(info).font(.system(size: 11.5)).foregroundStyle(.secondary).lineSpacing(2).fixedSize(
            horizontal: false, vertical: true)
        }
      }.padding(.vertical, info.isEmpty ? 0 : 4)
      Spacer(minLength: 0)
      control().fixedSize()
    }.padding(.vertical, info.isEmpty ? 7 : 10).frame(minHeight: 38)
  }
}
struct Choice: View {
  let values: [String]
  @Binding var index: Int
  var symbols = false
  init(_ values: [String], _ index: Binding<Int>, symbols: Bool = false) {
    self.values = values
    _index = index
    self.symbols = symbols
  }
  @ViewBuilder func title(_ i: Int) -> some View {
    if symbols, let image = statusImage(i) {
      Image(nsImage: image).accessibilityLabel(values[i])
    } else {
      Text(values[i])
    }
  }
  var body: some View {
    Button {
      let menu = NSMenu()
      for i in values.indices {
        let m = menu.add(values[i]) { index = i }
        if symbols { m.image = statusImage(i) }
        m.state = i == index ? .on : .off
      }
      menu.popUp(positioning: menu.item(at: index), at: NSEvent.mouseLocation, in: nil)
    } label: {
      HStack(spacing: 12) {
        title(index)
        Image(systemName: "chevron.up.chevron.down").font(.system(size: 10, weight: .bold)).frame(
          width: 20, height: 20
        ).background(.black.opacity(0.075), in: Circle())
      }
    }.buttonStyle(.plain).fixedSize()
  }
}
struct Switch: View {
  @Binding var value: Bool
  init(_ value: Binding<Bool>) { _value = value }
  var body: some View {
    Toggle("", isOn: $value).labelsHidden().toggleStyle(.switch).controlSize(.mini).tint(.blue)
  }
}
struct PreviewMode: View {
  let full: Bool, selected: Bool
  let opacity: Double
  var body: some View {
    VStack(spacing: 7) {
      ZStack {
        LinearGradient(
          colors: [
            Color(red: 0.57, green: 0.73, blue: 0.85), Color(red: 0.85, green: 0.85, blue: 0.7),
            .blue, Color(red: 0, green: 0.12, blue: 0.42),
          ], startPoint: .topLeading, endPoint: .bottomTrailing)
        Ellipse().fill(.blue.opacity(0.7)).frame(width: 91, height: 17).rotationEffect(
          .degrees(-21)
        ).blur(radius: 5)
        if full {
          Color.black.opacity(opacity)
        } else {
          RoundedRectangle(cornerRadius: 6).fill(.black.opacity(opacity)).frame(
            width: 50, height: 30).offset(y:4)
        }
        Capsule().fill(.black.opacity(0.68)).frame(width:30,height:6).offset(y:-16)
        let size: CGFloat = full ? 5 : 4
        LazyVGrid(
          columns: Array(repeating: GridItem(.fixed(size), spacing: 4), count: 5), spacing: 4
        ) {
          ForEach(0..<13, id: \.self) { _ in
            RoundedRectangle(cornerRadius: 1.2).fill(
              Color.white.opacity(0.80)
            ).frame(width: size, height: size)
          }
        }.frame(width: 58).offset(y:4)
      }.frame(width: 72, height: 48).clipShape(RoundedRectangle(cornerRadius: 5))
        .padding(2).overlay(
          RoundedRectangle(cornerRadius: 7).stroke(selected ? .blue : .clear, lineWidth: 2))
      Text(full ? "Toàn màn hình" : "Cửa sổ").font(.system(size: 12)).fixedSize()
    }
  }
}
struct Preferences: View {
  @ObservedObject var lib: Library
  let host = Launcher.shared
  @Environment(\.accessibilityReduceTransparency) var reduced
  @LocalState var tab = 0
  @ObservedObject var login = LoginItem.shared
  @ObservedObject var shortcutStatus = Launcher.shared.shortcut
  @LocalState var recording = false
  @LocalState var source = ""
  @LocalState var rules = false
  @LocalState var feed = false
  @ObservedObject var updater = Updater.shared
  let tabs = ["Chung", "Giao diện", "Ứng dụng", "Nâng cao", "Giới thiệu"]
  let icons = [
    "gearshape", "camera.macro", "square.dotted", "slider.horizontal.2.square", "info.circle",
  ]
  func title(_ name: String, first: Bool = false) -> some View {
    Text(name).font(.system(size: 13, weight: .semibold)).frame(
      maxWidth: .infinity, alignment: .leading
    ).padding(.leading, 10).padding(.top, first ? 0 : 21).padding(.bottom, 2)
  }
  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 0) {
        ForEach(0..<5, id: \.self) { i in
          Button {
            tab = i
            cancelRecord()
          } label: {
            VStack(spacing: 4) {
              TabGlyph(i: i, system: icons[i]).frame(width: 19, height: 21)
              Text(tabs[i]).font(.system(size: 12))
            }.frame(width: 72, height: 48).foregroundStyle(tab == i ? Color.blue : Color.secondary)
              .background(tab == i ? groupBG : .clear, in: RoundedRectangle(cornerRadius: 6))
              .contentShape(Rectangle())
          }.buttonStyle(.plain)
        }
      }.padding(.top, 34).padding(.bottom, 8)
      Divider()
      ScrollView {
        VStack(spacing: 10) {
          switch tab {
          case 0: general
          case 1: interface
          case 2: apps
          case 3: advanced
          default: about
          }
        }.padding(.top, tab == 0 ? 10 : 20).padding(.bottom, 20).frame(width: 360)
      }.id(tab).scrollIndicators(.hidden)
    }.frame(width: 400, height: 630).font(.system(size: 13)).background(.white).foregroundStyle(
      Color(white: 0.145)
    ).buttonStyle(GreyButton()).tint(.blue)
      .onReceive(
        NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
      ) { _ in
        login.refresh()
      }
      .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { n in
        if n.object as? NSWindow === host.preferences { cancelRecord() }
      }
      .sheet(isPresented: $rules) { Rules(lib: lib) }
      .sheet(isPresented: $feed) { FeedSettings(updater: updater) }
  }
  func cancelRecord() {
    host.recording = false
    host.onRecord = nil
    recording = false
  }
  @ViewBuilder var general: some View {
    Card {
      Row("Mở khi đăng nhập") { Switch(Binding(get: { login.enabled }, set: login.set)) }
      LoginStatusNote()
    }
    Card {
      Row("Phím tắt",shortcutStatus.unavailable ? "Phím tắt đang bận. WMOS sẽ thử lại." : "") {
        Button(
          recording
            ? "Nhấn tổ hợp phím…" : (lib.p.shortcut.isEmpty ? "Ghi phím tắt" : lib.p.shortcut)
        ) {
          recording.toggle()
          host.recording = recording
          host.onRecord = { recording = false }
        }.buttonStyle(.plain).foregroundStyle(.secondary).padding(.horizontal, 12).frame(
          minWidth: 123, minHeight: 23
        ).background(.white, in: RoundedRectangle(cornerRadius: 6)).overlay(
          RoundedRectangle(cornerRadius: 6).stroke(.black.opacity(0.09))
        ).help("Nhấn Delete để xóa hoặc Esc để hủy.")
      }
      Divider()
      Row("Góc nóng") {
        Choice(
          ["Tắt", "Trên bên trái", "Trên bên phải", "Dưới bên trái", "Dưới bên phải"], $lib.p.corner
        )
      }
    }
    title("Phím bổ trợ")
    Card {
      Row("Chọn nhiều mục") {
        Choice(
          ["Giữ Command ⌘", "Giữ Option ⌥"],
          Binding(
            get: { lib.p.multi },
            set: {
              lib.p.multi = $0
              lib.p.uninstall = 1 - $0
            }))
      }
      Divider()
      Row("Gỡ cài đặt") {
        Choice(
          ["Giữ Command ⌘", "Giữ Option ⌥"],
          Binding(
            get: { lib.p.uninstall },
            set: {
              lib.p.uninstall = $0
              lib.p.multi = 1 - $0
            }))
      }
    }
  }
  @ViewBuilder var interface: some View {
    Card {
      HStack(alignment: .top) {
        Text("Chế độ hiển thị").padding(.top, 3)
        Spacer()
        HStack(spacing: 10) {
          ForEach([true, false], id: \.self) { v in
            Button {
              lib.p.full = v
            } label: {
              PreviewMode(
                full: v, selected: v == lib.p.full,
                opacity: lib.p.tintOpacity(fullscreen: v, reduced: reduced))
            }.buttonStyle(.plain)
          }
        }.padding(.vertical, 4)
      }.padding(.vertical, 6)
    }
    Card {
      Row("Liquid Glass") { Switch($lib.p.glass) }
      if lib.p.glass {
        Divider()
        if reduced {
          Text("macOS đang bật Giảm độ trong suốt.").font(.callout).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 10)
        } else {
          Row("Độ trong suốt") {
            HStack(spacing: 8) {
              Slider(
                value: Binding(
                  get: { lib.p.clarity * 100 }, set: { lib.p.transparency = $0.rounded() }),
                in: 0...100
              )
              .frame(width: 148).accessibilityLabel("Độ trong suốt")
              .accessibilityValue("\(Int((lib.p.clarity * 100).rounded()))%")
              Text("\(Int((lib.p.clarity * 100).rounded()))%").monospacedDigit()
                .frame(width: 40, alignment: .trailing)
            }
          }
          if lib.p.full && lib.p.wallpaper {
            Text("Tắt Hình nền hệ thống để nhìn thấy các cửa sổ phía sau.")
              .font(.system(size: 11.5)).foregroundStyle(.secondary)
              .frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 10)
          }
        }
      }
    }
    title("Bố cục")
    Card {
      Row("Sắp xếp theo") { Choice(sortTitles, $lib.p.sort) }
      if lib.p.sort > 0 {
        Divider()
        Row("Đảo thứ tự") { Switch($lib.p.reverse) }
      }
    }
    Card {
      Row("Kiểu duyệt") {
        Picker("", selection: $lib.p.scroll) {
          Text("Theo trang").tag(false)
          Text("Cuộn").tag(true)
        }.pickerStyle(.radioGroup).horizontalRadioGroupLayout().labelsHidden()
      }
      Divider()
      Row("Lưới biểu tượng") {
        HStack(spacing: 9) {
          step($lib.p.cols, 3...12)
          if !lib.p.scroll {
            Image(systemName: "multiply").foregroundStyle(.tertiary)
            step($lib.p.rows, 2...8)
          }
        }
      }
      Divider()
      Row("Lấp ô trống", "Dồn các ứng dụng về trước theo số hàng và cột hiện tại.") {
        Button("Sắp xếp lại") {
          var v = lib.layout
          v.order.removeAll { $0 == "" }
          lib.commit(v)
        }
      }
    }
    Card { Row("Ẩn tên") { Switch($lib.p.hideNames) } }
    if lib.p.full {
      title("Nền")
      Card {
        Row("Hình nền hệ thống") { Switch($lib.p.wallpaper) }
        if lib.p.wallpaper {
          Divider()
          Row("Làm mờ hình nền") { Switch($lib.p.blur) }
        }
        Divider()
        Row("Ẩn Dock") { Switch($lib.p.hideDock) }
      }
    }
  }
  func step(_ value: Binding<Int>, _ range: ClosedRange<Int>) -> some View {
    HStack(spacing: 2) {
      Text("\(value.wrappedValue)").monospacedDigit().frame(width: 26)
      Stepper("", value: value, in: range).labelsHidden()
    }.overlay(RoundedRectangle(cornerRadius: 6).stroke(.black.opacity(0.1)))
  }
  @ViewBuilder var apps: some View {
    title("Nguồn ứng dụng", first: true)
    VStack(spacing: 0) {
      ForEach([""] + lib.p.roots, id: \.self) { path in
        HStack(alignment: .top, spacing: 9) {
          Image(nsImage: NSWorkspace.shared.icon(for: .folder)).resizable().frame(
            width: 20, height: 20)
          VStack(alignment: .leading, spacing: 4) {
            Text(path.isEmpty ? "Ứng dụng" : URL(fileURLWithPath: path).lastPathComponent)
            Text(path.isEmpty ? "Đường dẫn mặc định" : path).font(.system(size: 11))
              .foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
          }
          Spacer()
        }.padding(10).frame(minHeight: 52).background(
          source == path && !path.isEmpty ? Color.blue.opacity(0.14) : .clear
        ).contentShape(Rectangle()).onTapGesture { source = path }
      }
      Divider()
      HStack(spacing: 10) {
        Button {
          addSource()
        } label: {
          Image(systemName: "plus").frame(width: 17, height: 22)
        }.help("Thêm thư mục")
        Divider().frame(height: 16)
        Button {
          lib.p.roots.removeAll { $0 == source }
          source = ""
          lib.scan()
        } label: {
          Image(systemName: "minus").frame(width: 17, height: 22)
        }.disabled(source.isEmpty)
        Spacer()
        if let downloads = fm.urls(for: .downloadsDirectory, in: .userDomainMask).first,
          !lib.p.roots.contains(downloads.path)
        {
          Button("Thêm thư mục Tải về…") { addSource(startingAt: downloads) }
            .font(.system(size: 12)).foregroundStyle(.blue)
            .padding(.trailing, 3)
        }
      }.padding(.horizontal, 10).frame(height: 32).background(.black.opacity(0.045)).buttonStyle(
        .plain)
    }.background(groupBG).clipShape(RoundedRectangle(cornerRadius: 12))
    title("Ứng dụng đã ẩn")
    Card { Row("Hiện ứng dụng ẩn khi tìm kiếm") { Switch($lib.p.showHidden) } }
    Card {
      if lib.layout.hidden.isEmpty {
        VStack(spacing: 9) {
          Text("Chưa có ứng dụng")
          Text("Bấm chuột phải vào ứng dụng để ẩn.").font(.system(size: 11.5)).foregroundStyle(
            .secondary)
        }.frame(height: 140)
      } else {
        ForEach(lib.layout.hidden.sorted(), id: \.self) { id in
          HStack {
            Image(nsImage: lib.icon(id)).resizable().frame(width: 30, height: 30)
            Text(lib.name(id)).lineLimit(1)
            Spacer()
            Button("Hiện lại") {
              var v = lib.layout
              v.hidden.remove(id)
              lib.commit(v)
            }
          }.padding(.vertical, 5)
        }
      }
    }
  }
  func addSource(startingAt directory: URL? = nil) {
    let panel = NSOpenPanel()
    if let directory {
      panel.directoryURL = directory
      panel.message = "Chọn thư mục để WMOS tự cập nhật các ứng dụng đã giải nén (.app)."
    }
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.allowsMultipleSelection = true
    panel.prompt = "Thêm"
    if panel.runModal() == .OK {
      for u in panel.urls
      where !lib.p.roots.contains(u.path)
        && !["/", "/Applications", "/System/Applications", NSHomeDirectory() + "/Applications"]
          .contains(u.path)
      {
        lib.p.roots.append(u.path)
        source = u.path
      }
      lib.scan()
    }
  }
  @ViewBuilder var advanced: some View {
    title("Hoạt động", first: true)
    Card {
      Row("Hiển thị WMOS trên") {
        Choice(
          ["Màn hình chính", "Màn hình có con trỏ", "Màn hình đang dùng", "Màn hình có Dock"],
          $lib.p.screen)
      }
      Divider()
      Row("Về trang đầu", "Chọn thời điểm trở về trang đầu khi mở lại WMOS.") {
        Choice(
          [
            "Luôn luôn", "Sau 5 giây", "Sau 15 giây", "Sau 30 giây", "Sau 1 phút", "Sau 5 phút",
            "Không bao giờ",
          ], $lib.p.reset)
      }
      Divider()
      Row("Bấm vào vùng trống để đóng") { Switch($lib.p.closeEmpty) }
    }
    title("Dữ liệu bố cục")
    Card {
      Row("Khôi phục bố cục Launchpad", "Đọc bố cục từ Launchpad của macOS.") {
        Button("Khôi phục") { restore() }
      }
    }
    Card {
      details(
        "Sao lưu bố cục",
        "Nhập hoặc xuất bố cục WMOS để sao lưu, khôi phục hoặc chuyển sang máy khác.")
      Divider()
      HStack {
        Spacer()
        Button("Nhập") { load() }
        Button("Xuất") { save(false) }
      }.padding(.vertical, 10)
    }
    Card {
      details("Sắp xếp lại bố cục", "Sắp xếp ứng dụng và thư mục theo quy tắc bạn chọn.")
      Divider()
      HStack {
        Spacer()
        Button {
          if host.confirm(
            "Đặt lại bố cục?", "Thứ tự, thư mục, tên và các mục ẩn sẽ trở về mặc định.", "Đặt lại")
          {
            lib.p.sort = 0
            lib.commit(lib.initial())
          }
        } label: {
          Text("Đặt lại mặc định").foregroundStyle(.red)
        }
        Button("Tùy chỉnh") { rules = true }
      }.padding(.vertical, 10)
    }
    title("Cập nhật")
    Card {
      Row("Nguồn cập nhật", updater.url.isEmpty ? "Chưa cấu hình máy chủ phát hành." : updater.url)
      { Button("Thiết lập…") { feed = true } }
      Divider()
      Group {
        Row("Tự kiểm tra bản cập nhật") { Switch($updater.auto) }
        Divider()
        Row("Tự tải bản cập nhật") { Switch($updater.download) }
        Divider()
        Row("Bản thử nghiệm") { Switch($updater.beta) }
      }.disabled(updater.url.isEmpty)
    }
    title("Chẩn đoán")
    Card { Row("Nhật ký") { Button("Xuất") { save(true) } } }
  }
  func details(_ t: String, _ s: String) -> some View {
    VStack(alignment: .leading, spacing: 5) {
      Text(t)
      Text(s).font(.system(size: 11.5)).foregroundStyle(.secondary).lineSpacing(2).fixedSize(
        horizontal: false, vertical: true)
    }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 11)
  }
  var about: some View {
    VStack(spacing: 10) {
      Image(nsImage: host.appIcon).resizable().frame(width: 112, height: 112)
      Text("WMOS").font(.system(size: 24, weight: .bold))
      Text("Phiên bản 1.15 (16)").foregroundStyle(.secondary)
      Button("Kiểm tra cập nhật…") {
        if updater.url.isEmpty { feed = true } else { updater.check(true) }
      }
      Card {
        details(
          "Mở ứng dụng",
          "Gõ tên ứng dụng, dùng các phím mũi tên để chọn rồi nhấn Return. Nhấn Esc để quay lại.")
        Divider()
        details(
          "Sắp xếp",
          "Thả vào giữa biểu tượng để gom ứng dụng, thả vào khoảng trống để đổi vị trí. Kéo ra ngoài thư mục để trở về lưới. Giữ ở mép trái hoặc phải để chuyển trang. Nhấn ⌘Z để hoàn tác."
        )
        Divider()
        details(
          "Quyền riêng tư",
          "Bố cục và số lần mở ứng dụng được lưu trên máy Mac này. WMOS chỉ kết nối đến nguồn cập nhật bạn thiết lập."
        )
      }.padding(.top, 14)
      Button("Thoát WMOS") { NSApp.terminate(nil) }
    }
  }
  func save(_ logs: Bool) {
    let panel = NSSavePanel()
    panel.nameFieldStringValue = logs ? "WMOS.log" : "WMOS.wmos"
    panel.prompt = "Xuất"
    guard panel.runModal() == .OK, let url = panel.url else { return }
    do {
      let data =
        logs
        ? Data(
          (["WMOS 1.15", ProcessInfo.processInfo.operatingSystemVersionString] + lib.log).joined(
            separator: "\n"
          ).utf8)
        : try JSONEncoder().encode(
          Backup(layout: lib.layout, columns: lib.p.cols, rows: lib.p.rows))
      try data.write(to: url, options: .atomic)
    } catch { host.alert("Không xuất được tệp", error.localizedDescription) }
  }
  func load() {
    let panel = NSOpenPanel()
    panel.prompt = "Nhập"
    panel.allowedContentTypes = [UTType(filenameExtension: "wmos") ?? .data]
    guard panel.runModal() == .OK, let url = panel.url else { return }
    guard let data = try? Data(contentsOf: url), data.count < 8_000_000,
      let v = try? JSONDecoder().decode(Backup.self, from: data), v.version == 1, v.layout.valid(),
      (3...12).contains(v.columns), (2...8).contains(v.rows)
    else {
      host.alert("Tệp sao lưu WMOS không hợp lệ.")
      return
    }
    if host.confirm(
      "Nhập bố cục mới?", "Bố cục này sẽ thay thế các thư mục và thứ tự hiện tại.", "Nhập")
    {
      lib.p.cols = v.columns
      lib.p.rows = v.rows
      lib.p.sort = 0
      lib.reconcile(v.layout)
    }
  }
  func restore() {
    var path = URL(fileURLWithPath: NSTemporaryDirectory()).deletingLastPathComponent()
      .appendingPathComponent("0/com.apple.dock.launchpad/db/db")
    if !fm.fileExists(atPath: path.path) {
      let p = NSOpenPanel()
      p.message = "Không tìm thấy bố cục Launchpad trên máy. Chọn tệp db của Launchpad cũ."
      p.prompt = "Chọn"
      guard p.runModal() == .OK, let url = p.url else { return }
      path = url
    }
    if host.confirm(
      "Khôi phục bố cục?", "Thư mục và thứ tự ứng dụng trong WMOS sẽ được thay thế.", "Khôi phục"),
      !lib.restoreLegacy(path)
    {
      host.alert("Không đọc được bố cục Launchpad phù hợp.")
    }
  }
}
struct Rules: View {
  @ObservedObject var lib: Library
  @Environment(\.dismiss) var dismiss
  @LocalState var sort = 1
  @LocalState var folders = 0
  @LocalState var apple = 0
  @LocalState var scope = 0
  @LocalState var reverse = false
  @LocalState var within = true
  @LocalState var across = true
  @LocalState var pages = Set<Int>()
  var body: some View {
    VStack(spacing: 12) {
      Text("Sắp xếp lại bố cục").font(.headline)
      Card {
        Row("Phạm vi") { Choice(["Tất cả các trang", "Trang hiện tại", "Chọn trang"], $scope) }
        if scope == 2 {
          ScrollView(.horizontal) {
            HStack {
              ForEach(
                0..<max(1, (lib.layout.order.count + lib.p.capacity - 1) / lib.p.capacity),
                id: \.self
              ) { i in
                Toggle(
                  "\(i+1)",
                  isOn: Binding(
                    get: { pages.contains(i) },
                    set: { if $0 { pages.insert(i) } else { pages.remove(i) } }))
              }
            }
          }.padding(.vertical, 8)
        }
        Divider()
        Row("Sắp xếp theo") { Choice(["Thứ tự hiện tại"] + Array(sortTitles.dropFirst()), $sort) }
        Divider()
        Row("Đảo thứ tự") { Switch($reverse) }
        Divider()
        Row("Vị trí thư mục") { Choice(["Xen kẽ", "Ở đầu", "Ở cuối"], $folders) }
        Divider()
        Row("Ứng dụng Apple") { Choice(["Xen kẽ", "Ở đầu", "Ở cuối"], $apple) }
        Divider()
        Row("Sắp xếp cả trong thư mục") { Switch($within) }
        Divider()
        Row("Dồn ứng dụng giữa các trang") { Switch($across) }
      }
      HStack {
        Button("Tách mọi thư mục") {
          var v = lib.layout
          v.order = v.all
          v.groups.keys.forEach { v.names[$0] = nil }
          v.groups = [:]
          lib.commit(v)
          dismiss()
        }
        Spacer()
        Button("Hủy") { dismiss() }.keyboardShortcut(.cancelAction)
        Button("Áp dụng") {
          lib.reorder(
            sort: sort, reverse: reverse, folders: folders, apple: apple, within: within,
            across: across,
            pages: scope == 0 ? [] : scope == 1 ? [Launcher.shared.board.page] : pages)
          dismiss()
        }.buttonStyle(.borderedProminent).disabled(scope == 2 && pages.isEmpty)
      }
    }.padding(20).frame(width: 370)
  }
}
typealias LocalState<T> = SwiftUI.State<T>

struct TabGlyph: View {
  let i: Int, system: String
  var body: some View {
    switch i {
    case 1:
      ZStack {
        ForEach(0..<6, id: \.self) { j in
          Circle().stroke(lineWidth: 1.45).frame(width: 5.5, height: 5.5).offset(y: -5.5)
            .rotationEffect(.degrees(Double(j) * 60))
        }
      }
    case 2:
      RoundedRectangle(cornerRadius: 4).stroke(lineWidth: 1.5).frame(width: 15, height: 15).overlay(
        alignment: .topLeading
      ) { RoundedRectangle(cornerRadius: 1.2).frame(width: 4.5, height: 4.5).padding(2.3) }
    case 3:
      VStack(spacing: 4) {
        HStack(spacing: 3) {
          Circle().stroke(lineWidth: 1.5).frame(width: 5, height: 5)
          Capsule().frame(width: 6, height: 1.5)
        }
        HStack(spacing: 3) {
          Capsule().frame(width: 6, height: 1.5)
          Circle().stroke(lineWidth: 1.5).frame(width: 5, height: 5)
        }
      }
    default: Image(systemName: system).font(.system(size: 17, weight: .medium))
    }
  }
}
