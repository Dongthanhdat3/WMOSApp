import AppKit
import Carbon.HIToolbox
import ServiceManagement
import SwiftUI

@MainActor final class LoginItem: ObservableObject {
  static let shared = LoginItem()
  private let service = SMAppService.mainApp
  private static let autoCloser = "onebadidea.Swift-Quit"
  @Published private(set) var status = SMAppService.mainApp.status
  @Published private(set) var message: String?
  var enabled: Bool { status == .enabled }
  func refresh() {
    status = service.status
    if enabled { message = nil }
  }
  func set(_ on: Bool) {
    message = nil
    do {
      if on {
        guard
          Bundle.main.bundleURL.path.hasPrefix("/Applications/")
            || Bundle.main.bundleURL.path.hasPrefix(
              FileManager.default.homeDirectoryForCurrentUser.path + "/Applications/")
        else {
          message = "Hãy kéo ứng dụng vào thư mục Ứng dụng rồi mở lại để đăng ký."
          return
        }
        if service.status != .enabled && service.status != .requiresApproval {
          try service.register()
        }
      } else if service.status == .enabled || service.status == .requiresApproval {
        try service.unregister()
      }
    } catch { message = "Không thay đổi được mục đăng nhập. " + error.localizedDescription }
    refresh()
    if on && status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
    if on != enabled && status != .requiresApproval && message == nil {
      message = "macOS chưa áp dụng thay đổi. Hãy kiểm tra Mục đăng nhập."
    }
  }
  // Only a quit event addressed to this utility by the known automatic
  // window closer is optional. Menu Quit, logout and all other senders pass.
  func shouldTerminate() -> NSApplication.TerminateReply {
    guard let event = NSAppleEventManager.shared().currentAppleEvent,
      event.eventClass == kCoreEventClass, event.eventID == kAEQuitApplication,
      let pid = event.attributeDescriptor(forKeyword: AEKeyword(keySenderPIDAttr))?.int32Value,
      pid > 0,
      NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == Self.autoCloser
    else { return .terminateNow }
    return .terminateCancel
  }
}

struct LoginStatusNote: View {
  @ObservedObject var login = LoginItem.shared
  var body: some View {
    if login.status == .requiresApproval || login.message != nil {
      VStack(alignment: .leading, spacing: 6) {
        Text(
          login.status == .requiresApproval
            ? "macOS đang chờ bạn cho phép mở khi đăng nhập." : login.message ?? ""
        )
        .fixedSize(horizontal: false, vertical: true).font(.callout)
        Button("Mở Mục đăng nhập…") { SMAppService.openSystemSettingsLoginItems() }
      }.padding(.vertical, 6)
    }
  }
}
