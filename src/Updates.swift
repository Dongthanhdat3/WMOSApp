import CryptoKit
import SwiftUI

struct Release: Decodable {
  let version: String, url: URL, sha256: String
  let beta: Bool?
}
@MainActor final class Updater: ObservableObject {
  static let shared = Updater()
  @Published var url = UserDefaults.standard.string(forKey: "feed") ?? "" {
    didSet { UserDefaults.standard.set(url, forKey: "feed") }
  }
  @Published var auto = UserDefaults.standard.bool(forKey: "auto") {
    didSet {
      UserDefaults.standard.set(auto, forKey: "auto")
      schedule()
    }
  }
  @Published var download = UserDefaults.standard.bool(forKey: "download") {
    didSet { UserDefaults.standard.set(download, forKey: "download") }
  }
  @Published var beta = UserDefaults.standard.bool(forKey: "beta") {
    didSet { UserDefaults.standard.set(beta, forKey: "beta") }
  }
  var timer: Timer?, checking = false
  func schedule() {
    timer?.invalidate()
    if auto && !url.isEmpty {
      check(false)
      timer = Timer.scheduledTimer(withTimeInterval: 86400, repeats: true) { _ in
        MainActor.assumeIsolated { Updater.shared.check(false) }
      }
    }
  }
  func check(_ manual: Bool) {
    guard !checking, let feed = URL(string: url), feed.scheme == "https", feed.host != nil else {
      return
    }
    checking = true
    Task {
      defer { checking = false }
      let host = Launcher.shared
      do {
        let (data, response) = try await URLSession.shared.data(from: feed)
        guard response.url?.host == feed.host, response.url?.scheme == "https",
          data.count < 1_000_000
        else { throw URLError(.badServerResponse) }
        let releases = try JSONDecoder().decode([Release].self, from: data)
        guard
          let release = releases.filter({ beta || $0.beta != true }).max(by: {
            $0.version.compare($1.version, options: .numeric) == .orderedAscending
          }), release.version.compare(launchVersion, options: .numeric) == .orderedDescending
        else {
          if manual { host.alert("Bạn đang dùng phiên bản mới nhất.") }
          return
        }
        guard release.url.scheme == "https", release.url.host == feed.host,
          release.url.pathExtension == "dmg", release.sha256.count == 64
        else { throw URLError(.badURL) }
        if !manual && UserDefaults.standard.string(forKey: "notified") == release.sha256 { return }
        guard
          download
            || host.confirm(
              "Đã có Sixtwo Launch \(release.version)",
              "Tải bộ cài từ \(feed.host ?? "") vào thư mục Tải về?", "Tải về")
        else { return }
        let (file, reply) = try await URLSession.shared.download(from: release.url)
        guard reply.url?.host == feed.host, reply.url?.scheme == "https",
          SHA256.hash(data: try Data(contentsOf: file, options: .mappedIfSafe)).map({
            String(format: "%02x", $0)
          }).joined() == release.sha256.lowercased()
        else { throw URLError(.cannotDecodeContentData) }
        let dest = try fm.url(
          for: .downloadsDirectory, in: .userDomainMask, appropriateFor: nil, create: false
        ).appendingPathComponent("Sixtwo Launch-\(release.sha256.prefix(8)).dmg")
        try fm.moveItem(at: file, to: dest)
        UserDefaults.standard.set(release.sha256, forKey: "notified")
        if manual {
          NSWorkspace.shared.activateFileViewerSelecting([dest])
        } else {
          host.alert(
            "Đã tải Sixtwo Launch \(release.version)",
            "Mở \(dest.lastPathComponent) trong thư mục Tải về để cài đặt.")
        }
      } catch {
        Library.shared.note("Không thể cập nhật Sixtwo Launch.")
        if manual { host.alert("Không kiểm tra được bản cập nhật", error.localizedDescription) }
      }
    }
  }
}
struct FeedSettings: View {
  @ObservedObject var updater: Updater
  @LocalState var source = ""
  @Environment(\.dismiss) var dismiss
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text("Nguồn cập nhật Sixtwo Launch").font(.headline)
      Text(
        "Chỉ nhập địa chỉ HTTPS của nhà phát hành bạn tin cậy. Sixtwo Launch tải bộ cài vào thư mục Tải về và để bạn quyết định khi nào cài."
      )
      TextField("Địa chỉ tệp JSON", text: $source)
      Text(
        "Tệp JSON gồm danh sách các bản phát hành với trường version, url, sha256 và beta. Bộ cài DMG phải cùng máy chủ."
      ).font(.caption).foregroundStyle(.secondary)
      HStack {
        Spacer()
        Button("Hủy") { dismiss() }
        Button("Lưu") {
          updater.url = source
          updater.schedule()
          dismiss()
        }.buttonStyle(.borderedProminent).disabled(
          !source.isEmpty
            && (URL(string: source)?.scheme != "https" || URL(string: source)?.host == nil))
      }
    }.frame(width: 320).padding(20).onAppear { source = updater.url }
  }
}

var launchVersion: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.20" }
