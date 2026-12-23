import Foundation

public enum Paths {
    /// PULSO_HOME overrides the location, which keeps tests away from the real library.
    public static var home: URL {
        if let h = ProcessInfo.processInfo.environment["PULSO_HOME"] { return URL(fileURLWithPath: h) }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appending(path: "PULSO")
    }
    /// Programs PULSO installs for itself, kept apart from Homebrew and the system.
    public static var tools: URL { FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appending(path: "PULSO/tools") }
    public static var logFile: URL { home.appending(path: "pulso.log") }
}

private let logQueue = DispatchQueue(label: "pulso.log")
public func log(_ message: String) {
    let line = "\(Date().ISO8601Format()) \(message)\n"
    logQueue.async {
        let u = Paths.logFile
        try? FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let size = (try? FileManager.default.attributesOfItem(atPath: u.path))?[.size] as? Int, size > 5_000_000 {
            let old = u.appendingPathExtension("old"); try? FileManager.default.removeItem(at: old); try? FileManager.default.moveItem(at: u, to: old)
        }
        if !FileManager.default.fileExists(atPath: u.path) { FileManager.default.createFile(atPath: u.path, contents: nil, attributes: [.posixPermissions: 0o600]) }
        if let h = try? FileHandle(forWritingTo: u) { _ = try? h.seekToEnd(); try? h.write(contentsOf: Data(line.utf8)); try? h.close() }
    }
}
