import AppKit

/// What is running right now. If that cannot be read, everything counts as in use.
struct Usage {
    var home = NSHomeDirectory()
    var known = true
    var open: [String] = []
    var commands: [String] = []
    var names = Set<String>()
    var editorFolders = Set<String>()
    private static let roots = ["Application Support", "Caches", "Containers", "HTTPStorages", "WebKit"]

    /// The app folder a Library path belongs to, shared by its data and its caches: "Google", "RealtimeBoard".
    static func owner(_ path: String, home: String) -> String? {
        for root in roots {
            let prefix = "\(home)/Library/\(root)/"
            if path.hasPrefix(prefix) { return path.dropFirst(prefix.count).split(separator: "/").first.map(String.init) }
        }
        return nil
    }

    private var busyOwners: Set<String> { Set(open.compactMap { Usage.owner($0, home: home)?.lowercased() }).union(names) }

    func blocks(_ path: String) -> Bool {
        guard known else { return true }
        if open.contains(where: { $0 == path || $0.hasPrefix(path + "/") }) || commands.contains(where: { $0.contains(path + "/") }) { return true }
        if let owner = Usage.owner(path, home: home), busyOwners.contains(owner.lowercased()) { return true }
        let rel = path.hasPrefix(home + "/") ? String(path.dropFirst(home.count + 1)) : path
        if rel.contains("/extensions/"), let folder = rel.split(separator: "/").first, editorFolders.contains(String(folder)) { return true }
        let tools = [".npm/": ["npm ", "npx "], ".bun/": ["bun ", "bunx "], "Library/Caches/Homebrew": ["brew "],
                     "Library/Caches/pip": ["pip "], "Library/Caches/go-build": ["go build", "go run", "go test", "gopls"]]
        for (prefix, words) in tools where rel.hasPrefix(prefix) {
            if commands.contains(where: { c in words.contains { c.contains($0) } }) { return true }
        }
        return false
    }

    static func current() -> Usage {
        var usage = Usage()
        let pid = String(ProcessInfo.processInfo.processIdentifier)
        guard let files = run("/usr/sbin/lsof", ["-n", "-P", "-a", "-u", NSUserName(), "-p", "^\(pid)", "-Fn"]),
              let ps = run("/bin/ps", ["-axww", "-o", "command="]), !files.isEmpty, !ps.isEmpty else {
            usage.known = false
            return usage
        }
        usage.open = files.filter { $0.hasPrefix("n/") }.map { String($0.dropFirst()) }
        usage.commands = ps
        if usage.open.isEmpty { usage.known = false }
        for app in NSWorkspace.shared.runningApplications {
            if let name = app.localizedName { usage.names.insert(name.lowercased()) }
            if let id = app.bundleIdentifier { usage.names.insert(id.lowercased()) }
            // Editors say in product.json which home folder holds their extensions.
            if let url = app.bundleURL?.appendingPathComponent("Contents/Resources/app/product.json"),
               let data = try? Data(contentsOf: url),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let folder = json["dataFolderName"] as? String { usage.editorFolders.insert(folder) }
        }
        return usage
    }

    private static func run(_ tool: String, _ args: [String]) -> [String]? {
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = args
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        let text = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        return text.split(separator: "\n").map(String.init)
    }
}

struct CleanReport {
    var freed: Int64 = 0
    var remaining: [String: Int64] = [:]
    var skipped: [String] = []
}

enum Cleaner {
    static let log = NSHomeDirectory() + "/Library/Logs/CacheBar.log"

    /// Every path is checked again here. The saved scan is never trusted for deleting.
    static func refusal(_ path: String, classifier: Classifier, usage: Usage) -> String? {
        guard path.hasPrefix(classifier.home + "/"), !path.split(separator: "/").contains("..") else { return "outside home folder" }
        guard let real = realpath(path, nil) else { return "already gone" }
        defer { free(real) }
        guard String(cString: real) == path else { return "path goes through a link" }
        guard classifier.match(path)?.0 == .noIssue else { return "no longer recognised as safe cache" }
        return usage.blocks(path) ? "in use" : nil
    }

    static func clean(_ paths: [String], classifier: Classifier = Classifier(), usage: () -> Usage = Usage.current, log: String = log) -> CleanReport {
        var report = CleanReport()
        var now = usage(), checked = Date()
        for path in paths {
            if Date().timeIntervalSince(checked) > 3 { now = usage(); checked = Date() }
            if let why = refusal(path, classifier: classifier, usage: now) {
                report.skipped.append("\(path): \(why)")
                write("SKIPPED \(path) (\(why))", log)
                continue
            }
            let before = measure(path)
            guard write("DELETING \(path) (\(before) bytes)", log) else {
                report.skipped.append("\(path): the log could not be written")
                continue
            }
            do { try FileManager.default.removeItem(atPath: path) }
            catch {
                report.skipped.append("\(path): \(error.localizedDescription)")
                write("FAILED \(path) (\(error.localizedDescription))", log)
            }
            let after = measure(path)
            report.remaining[path] = after
            report.freed += max(0, before - after)
        }
        return report
    }

    static func measure(_ path: String) -> Int64 {
        guard access(path, F_OK) == 0 else { return 0 }
        return Scanner.scan(root: path, classifier: Classifier(home: "/nonexistent"), markUsage: false)?.scanned ?? 0
    }

    @discardableResult private static func write(_ line: String, _ log: String) -> Bool {
        let fd = open(log, O_WRONLY | O_APPEND | O_CREAT | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        let data = Array("\(Date().ISO8601Format()) \(line)\n".utf8)
        return Darwin.write(fd, data, data.count) == data.count
    }
}
