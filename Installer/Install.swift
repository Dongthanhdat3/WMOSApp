import AppKit
import Darwin

struct InstallError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

struct Installer {
    let name: String
    let id: String

    func version(_ url: URL) throws -> String {
        let info = url.appendingPathComponent("Contents/Info.plist")
        guard try url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true,
              let plist = try PropertyListSerialization.propertyList(from: Data(contentsOf: info), format: nil)
                as? [String: Any], plist["CFBundleIdentifier"] as? String == id,
              let version = plist["CFBundleVersion"] as? String else {
            throw InstallError("Không thể xác minh ứng dụng tại " + url.path)
        }
        return version
    }

    func verify(_ url: URL) throws {
        let check = Process()
        check.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        check.arguments = ["--verify", "--deep", "--strict", url.path]
        try check.run()
        check.waitUntilExit()
        if check.terminationStatus != 0 { throw InstallError("Chữ ký ứng dụng không hợp lệ.") }
    }

    @MainActor func install(source: URL, directory: URL,
                            stop: () async throws -> Void, launch: (URL) async throws -> Void) async throws {
        let fm = FileManager.default
        let target = directory.appendingPathComponent(name + ".app")
        let stage = directory.appendingPathComponent(".sixtwo-" + UUID().uuidString)
        try fm.createDirectory(at: stage, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        var keepBackup = false
        defer { if !keepBackup { try? fm.removeItem(at: stage) } }
        let copy = stage.appendingPathComponent(target.lastPathComponent)
        try fm.copyItem(at: source, to: copy)
        let build = try version(copy)
        try verify(copy)
        let old = fm.fileExists(atPath: target.path)
        if old, try version(target).compare(build, options: .numeric) == .orderedDescending {
            throw InstallError("Máy đã có phiên bản mới hơn.")
        }
        try await stop()
        func swap() throws {
            guard renamex_np(copy.path, target.path, UInt32(RENAME_SWAP)) == 0 else {
                throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
            }
        }
        if old {
            _ = try version(target)
            try swap()
        } else {
            try fm.moveItem(at: copy, to: target)
        }
        do {
            try await launch(target)
        } catch {
            if old {
                keepBackup = true
                do { try swap() }
                catch { throw InstallError("Bản trước được giữ tại " + copy.path) }
                keepBackup = false
            } else { try fm.moveItem(at: target, to: copy) }
            throw error
        }
    }
}

#if !INSTALL_TEST
@main @MainActor struct Setup {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        Task { @MainActor in
            do {
                guard let id = Bundle.main.bundleIdentifier,
                      let name = ["vn.cp.clipboard.install": "Sixtwo Stash",
                                  "vn.wmos.launcher.install": "Sixtwo Launch"][id] else {
                    throw InstallError("Không nhận diện được bộ cài.")
                }
                let installer = Installer(name: name, id: String(id.dropLast(".install".count)))
                let source = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/" + name + ".app")
                let directory = URL(fileURLWithPath: "/Applications", isDirectory: true)
                try await installer.install(source: source, directory: directory, stop: {
                    let running = NSRunningApplication.runningApplications(withBundleIdentifier: installer.id)
                    for app in running { app.terminate() }
                    for _ in 0..<80 {
                        if running.allSatisfy({ $0.isTerminated }) { return }
                        try await Task.sleep(for: .milliseconds(100))
                    }
                    throw InstallError("Hãy thoát " + name + " rồi mở lại bộ cài.")
                }, launch: { url in
                    let config = NSWorkspace.OpenConfiguration()
                    config.activates = true
                    let opened = try await NSWorkspace.shared.openApplication(at: url, configuration: config)
                    guard opened.bundleIdentifier == installer.id else {
                        throw InstallError("Không mở được " + name)
                    }
                })
            } catch {
                app.activate(ignoringOtherApps: true)
                let alert = NSAlert()
                alert.messageText = "Không thể cài ứng dụng vào Applications"
                alert.informativeText = error.localizedDescription
                alert.runModal()
            }
            app.terminate(nil)
        }
        app.run()
    }
}
#endif
