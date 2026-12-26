import AppKit
import Carbon

enum Trash {
  enum Problem: LocalizedError {
    case changed, denied, remaining
    var errorDescription: String? {
      switch self {
      case .changed: return "Tệp đã thay đổi. Hãy quét lại."
      case .denied: return "macOS chưa cho phép Finder chuyển mục này. Bạn có thể mở vị trí và chọn Chuyển vào Thùng rác trong Finder."
      case .remaining: return "Mục vẫn còn ở vị trí cũ."
      }
    }
  }

  static func permissionError(_ error: Error) -> Bool {
    let e = error as NSError
    if e.domain == NSCocoaErrorDomain && [NSFileWriteNoPermissionError, NSFileReadNoPermissionError].contains(e.code) { return true }
    if e.domain == NSPOSIXErrorDomain && [Int(EACCES), Int(EPERM)].contains(e.code) { return true }
    if let cause = e.userInfo[NSUnderlyingErrorKey] as? NSError, cause !== e {
      return permissionError(cause)
    }
    return false
  }

  static func absent(_ url: URL) -> Bool {
    var info = stat()
    return lstat(url.path, &info) != 0 && errno == ENOENT
  }

  // The Finder receives a single file reference, never an interpolated command.
  // macOS handles both the Automation prompt and any administrator challenge.
  static func finderMove(_ piece: Piece) throws {
    guard piece.unchanged, piece.url.resolvingSymlinksInPath().path == piece.id,
          (try piece.url.resourceValues(forKeys: [.volumeIsLocalKey])).volumeIsLocal == true
    else { throw Problem.changed }
    let event = NSAppleEventDescriptor(eventClass: AEEventClass(kAECoreSuite),
      eventID: AEEventID(kAEDelete), targetDescriptor: NSAppleEventDescriptor(bundleIdentifier: "com.apple.finder"),
      returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
    event.setParam(NSAppleEventDescriptor(fileURL: piece.url), forKeyword: AEKeyword(keyDirectObject))
    let reply = try event.sendEvent(options: [.waitForReply, .canInteract], timeout: 120)
    if let code = reply.paramDescriptor(forKeyword: AEKeyword(keyErrorNumber))?.int32Value, code != 0 {
      if code == userCanceledErr { throw CancellationError() }
      throw Problem.denied
    }
    guard absent(piece.url) else { throw Problem.remaining }
  }

  static func move(_ piece: Piece) async throws {
    guard piece.unchanged else { throw Problem.changed }
    do {
      _ = try await NSWorkspace.shared.recycle([piece.url])
      if !absent(piece.url) { throw Problem.remaining }
    } catch {
      if absent(piece.url) { return }
      if case Problem.remaining = error {
        // Some protected destinations yield an empty result without NSError.
        guard !FileManager.default.isWritableFile(atPath: piece.url.deletingLastPathComponent().path)
        else { throw error }
      } else if !permissionError(error) { throw error }
      try await Task.detached(priority: .userInitiated) { try finderMove(piece) }.value
    }
    guard absent(piece.url) else { throw Problem.remaining }
  }
}
