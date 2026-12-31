import AppKit
@main @MainActor struct TestInstall {
    static func main() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }
        for (label, id) in [("Stash", "vn.cp.clipboard"),("Launch", "vn.wmos.launcher")] {
            let name = "Sixtwo " + label
            let installer = Installer(name: name, id: id)
            let source = URL(fileURLWithPath: CommandLine.arguments[label == "Stash" ? 1 : 2])
            let target = root.appendingPathComponent(name + ".app")
            func check(_ url: URL) async throws {
                precondition(url.path == target.path)
                try installer.verify(url)
            }
            try await installer.install(source: source, directory: root, stop: {}, launch: check)
            let marker = target.appendingPathComponent("testMarker")
            try Data("old".utf8).write(to: marker)
            do {
                try await installer.install(source: source, directory: root, stop: {}, launch: { _ in
                    throw InstallError("test")
                })
                fatalError("rollback missed")
            } catch let error as InstallError { precondition(error.errorDescription == "test") }
            precondition(fm.fileExists(atPath: marker.path))
            try await installer.install(source: source, directory: root, stop: {}, launch: check)
            precondition(!fm.fileExists(atPath: marker.path))
            print("PASS clean install, failed-open rollback and update", name)
        }
        let items = try fm.contentsOfDirectory(atPath: root.path)
        precondition(items.count == 2)
    }
}
