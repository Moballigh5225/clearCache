import AppKit
import Darwin

enum Category: String, CaseIterable, Codable {
    case noIssue = "No issue to remove"
    case rebuildable = "Rebuildable (affects work)"
    case containers = "Docker and VMs"
    case projects = "Projects"
    case apps = "Applications"
    case appData = "App data"
    case tools = "Developer tools and hidden folders"
    case personal = "Personal files"
    case trash = "Trash"
    case system = "System files"
}

struct Item: Identifiable, Codable {
    let path: String
    let category: Category
    let reason: String
    var bytes: Int64 = 0
    var inUse = false
    var id: String { category.rawValue + path }
}

struct ScanResult: Codable {
    var items: [Item] = []
    var scanned: Int64 = 0
    var files = 0
    var unreadable = 0
    var total: Int64 = 0
    var free: Int64 = 0
    var seconds = 0.0
    var date = Date()
    mutating func refreshSpace(_ root: String = Scanner.dataRoot) {
        var fs = statfs()
        guard statfs(root, &fs) == 0 else { return }
        total = Int64(fs.f_blocks) * Int64(fs.f_bsize)
        free = Int64(fs.f_bavail) * Int64(fs.f_bsize)
    }
    var other: Int64 { max(0, total - free - scanned) }
    func bytes(_ c: Category) -> Int64 { items.filter { $0.category == c }.reduce(0) { $0 + $1.bytes } }
}

/// Decides what a folder is from its name, position and contents, so no app list is needed.
struct Classifier {
    let home: String
    let obsolete: Set<String>

    init(home: String = NSHomeDirectory()) {
        self.home = home
        var found = Set<String>()
        for dir in (try? FileManager.default.contentsOfDirectory(atPath: home)) ?? [] where dir.hasPrefix(".") {
            found.formUnion(Classifier.obsoleteExtensions("\(home)/\(dir)/extensions"))
        }
        obsolete = found
    }

    /// An editor extension counts as old only when marked obsolete and no longer registered.
    static func obsoleteExtensions(_ base: String) -> [String] {
        func json(_ name: String) -> Any? {
            FileManager.default.contents(atPath: "\(base)/\(name)").flatMap { try? JSONSerialization.jsonObject(with: $0) }
        }
        guard let marked = json(".obsolete") as? [String: Bool],
              let registry = json("extensions.json") as? [[String: Any]] else { return [] }
        var live = Set<String>()
        for entry in registry {
            if let rel = entry["relativeLocation"] as? String { live.insert(rel) }
            if let path = (entry["location"] as? [String: Any])?["path"] as? String {
                live.insert((path as NSString).lastPathComponent)
            }
        }
        return marked.filter { $0.value && !live.contains($0.key) }.keys.map { "\(base)/\($0)" }
    }

    private func has(_ path: String, _ child: String) -> Bool { access("\(path)/\(child)", F_OK) == 0 }

    /// A match owns everything below it. nil means keep looking deeper.
    func match(_ path: String) -> (Category, String)? {
        if path.hasSuffix("/pkgs"), has((path as NSString).deletingLastPathComponent, "conda-meta") {
            return (.rebuildable, "Conda packages. Use: conda clean --all")
        }
        guard path.hasPrefix(home + "/") else { return nil }
        let rel = String(path.dropFirst(home.count + 1))
        let name = (path as NSString).lastPathComponent
        let parent = (path as NSString).deletingLastPathComponent

        if rel == ".Trash" { return (.trash, "Already deleted, still using disk") }
        if [".colima", ".lima", ".docker", ".orbstack"].contains(rel) || rel == "Library/Containers/com.docker.docker" {
            return (.containers, "May hold databases. Clean from Docker only")
        }
        if obsolete.contains(path) { return (.noIssue, "Old extension version, marked obsolete") }

        let inLibrary = rel.hasPrefix("Library/Application Support/") || rel.hasPrefix("Library/Caches/")
            || rel.hasPrefix("Library/Containers/")
        if inLibrary {
            switch name {
            case "Cache" where has(path, "Cache_Data") || has(path, "data_0"),
                 "Cache_Data" where has(path, "index") || has(path, "data_0"):
                return (.noIssue, "Browser engine web cache")
            case "Code Cache" where has(path, "js") || has(path, "wasm"):
                return (.noIssue, "Compiled script cache")
            case "GPUCache", "DawnWebGPUCache", "DawnGraphiteCache", "GraphiteDawnCache", "ShaderCache", "GrShaderCache":
                return (.noIssue, "Graphics cache")
            case "cache2" where has(path, "entries"):
                return (.noIssue, "Firefox web cache")
            case "fsCachedData" where has(parent, "Cache.db"):
                return (.noIssue, "macOS URL cache")
            case "crx_cache", "component_crx_cache", "extensions_crx_cache":
                return (.noIssue, "Updater download cache")
            case "CachedData" where has(parent, "User/globalStorage"):
                return (.noIssue, "Editor compiled script cache")
            case "ScriptCache" where parent.hasSuffix("/Service Worker"):
                return (.rebuildable, "Site scripts, needed by offline sites")
            case "cache" where path.contains("/storage/default/http"):
                return (.rebuildable, "Site cache, may hold offline data")
            case "CachedExtensionVSIXs":
                return (.noIssue, "Downloaded extension installers")
            case "CacheStorage":
                return (.rebuildable, "Site cache, may hold offline data")
            default: break
            }
        }
        switch rel {
        case ".npm/_cacache", "Library/Caches/Homebrew/downloads", "Library/Caches/pip", "Library/Caches/go-build":
            return (.noIssue, "Package download or build cache")
        case ".bun/install/cache" where !has(path, "links"):
            return (.noIssue, "Package download cache")
        case ".npm/_npx", ".cache/uv": return (.rebuildable, "Tools may be running from here")
        default: break
        }
        if name == "uv", (parent as NSString).lastPathComponent == "cache" || (parent as NSString).lastPathComponent == ".cache",
           has(path, "CACHEDIR.TAG") {
            return (.rebuildable, "Python package cache, may be linked")
        }

        // Only visible project folders: node_modules inside hidden or Library folders belongs to an installed tool.
        let parts = rel.split(separator: "/")
        let visible = !rel.hasPrefix("Library/") && !rel.hasPrefix("Applications/") && !parts.dropLast().contains { $0.hasPrefix(".") }
        if visible {
            if name == "node_modules" { return (.rebuildable, "Needs npm, pnpm or bun install again") }
            if name == ".next" { return (.rebuildable, "Next.js build, needs rebuild") }
            if name == ".venv" || name == "venv", has(path, "pyvenv.cfg") { return (.rebuildable, "Python environment, needs reinstall") }
            if name == "target", has(parent, "Cargo.toml") { return (.rebuildable, "Rust build, needs rebuild") }
        }
        return nil
    }

    /// Group for everything that no rule matched, so the totals cover the whole disk.
    func owner(_ path: String) -> (Category, String) {
        func prefix(_ count: Int) -> String { "/" + path.split(separator: "/").prefix(count).joined(separator: "/") }
        guard path == home || path.hasPrefix(home + "/") else {
            return path.hasPrefix("/Applications") ? (.apps, prefix(2)) : (.system, prefix(2))
        }
        let depth = home.split(separator: "/").count
        let parts = path.split(separator: "/").dropFirst(depth).map(String.init)
        guard let first = parts.first else { return (.personal, home) }
        if first == "Library" {
            if parts.count > 1, parts[1] == "Caches" { return (.rebuildable, prefix(depth + 3)) }
            return (.appData, prefix(depth + 3))
        }
        if first == ".cache" { return (.rebuildable, prefix(depth + 2)) }
        if first == "Applications" { return (.apps, prefix(depth + 2)) }
        if ["Code", "Projects", "Developer", "dev", "src"].contains(first) { return (.projects, prefix(depth + 2)) }
        if first.hasPrefix(".") { return (.tools, prefix(depth + 1)) }
        return (.personal, prefix(depth + 1))
    }
}

/// Shared between the scan thread and the interface.
final class Progress: @unchecked Sendable {
    private let lock = NSLock()
    private var _files = 0, _bytes: Int64 = 0, _path = "", _cancelled = false
    func update(_ files: Int, _ bytes: Int64, _ path: String) { lock.withLock { _files = files; _bytes = bytes; _path = path } }
    var snapshot: (Int, Int64, String) { lock.withLock { (_files, _bytes, _path) } }
    func cancel() { lock.withLock { _cancelled = true } }
    var cancelled: Bool { lock.withLock { _cancelled } }
}

enum Scanner {
    static let dataRoot = "/System/Volumes/Data"

    /// Returns nil when cancelled or when the root cannot be opened. Never changes any file.
    static func scan(root: String = dataRoot, classifier: Classifier = Classifier(), progress: Progress = Progress(), markUsage: Bool = true) -> ScanResult? {
        let start = Date()
        var result = ScanResult()
        guard let cRoot = strdup(root) else { return nil }
        defer { free(cRoot) }
        var argv: [UnsafeMutablePointer<CChar>?] = [cRoot, nil]
        // XDEV keeps the walk on this volume, PHYSICAL means symlinks are never followed.
        guard let stream = fts_open(&argv, FTS_PHYSICAL | FTS_NOCHDIR | FTS_XDEV, nil) else { return nil }
        defer { fts_close(stream) }

        var index: [String: Int] = [:]
        func item(_ category: Category, _ path: String, _ reason: String) -> Int {
            let key = category.rawValue + path
            if let i = index[key] { return i }
            result.items.append(Item(path: path, category: category, reason: reason))
            index[key] = result.items.count - 1
            return result.items.count - 1
        }
        func display(_ raw: String) -> String {
            guard root == dataRoot, raw.hasPrefix(dataRoot) else { return raw }
            let path = String(raw.dropFirst(dataRoot.count))
            return path.isEmpty ? "/" : path
        }

        var owners: [Int] = [], owned: [Bool] = []
        var hardLinks = Set<UInt64>()
        while let entry = fts_read(stream) {
            let info = Int32(entry.pointee.fts_info)
            let level = Int(entry.pointee.fts_level)
            if info == FTS_DP { continue }
            if info == FTS_DNR || info == FTS_ERR || info == FTS_NS { result.unreadable += 1; continue }
            guard let st = entry.pointee.fts_statp?.pointee else { continue }

            if info == FTS_D {
                // Reading a cloud placeholder folder would download it.
                if st.st_flags & 0x4000_0000 != 0 { _ = fts_set(stream, entry, FTS_SKIP); continue }
                let path = display(String(cString: entry.pointee.fts_path))
                while owners.count <= level { owners.append(0); owned.append(false) }
                if level > 0, owned[level - 1] {
                    owners[level] = owners[level - 1]; owned[level] = true
                } else if let (category, reason) = classifier.match(path) {
                    owners[level] = item(category, path, reason); owned[level] = true
                } else {
                    let (category, group) = classifier.owner(path)
                    owners[level] = item(category, group, ""); owned[level] = false
                }
                if progress.cancelled { return nil }
                progress.update(result.files, result.scanned, path)
            } else {
                result.files += 1
                if st.st_nlink > 1, !hardLinks.insert(UInt64(st.st_ino)).inserted { continue }
            }
            let bytes = Int64(st.st_blocks) * 512
            let slot = info == FTS_D ? level : level - 1
            if slot >= 0, slot < owners.count { result.items[owners[slot]].bytes += bytes }
            result.scanned += bytes
        }

        if markUsage { markInUse(&result.items) }
        result.items = result.items.filter { $0.bytes > 0 }.sorted { $0.bytes > $1.bytes }
        result.refreshSpace(root)
        result.seconds = Date().timeIntervalSince(start)
        return result
    }

    static func markInUse(_ items: inout [Item]) {
        let usage = Usage.current()
        for i in items.indices where items[i].category == .noIssue { items[i].inUse = usage.blocks(items[i].path) }
    }
}

/// Keeps the last scan so it is still there after quitting or restarting the Mac.
enum Store {
    static let file = NSHomeDirectory() + "/Library/Application Support/CacheBar/last-scan.json"

    static func save(_ result: ScanResult, to file: String = file) throws {
        let dir = (file as NSString).deletingLastPathComponent
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try JSONEncoder().encode(result).write(to: URL(fileURLWithPath: file), options: .atomic)
    }

    static func load(from file: String = file) -> ScanResult? {
        FileManager.default.contents(atPath: file).flatMap { try? JSONDecoder().decode(ScanResult.self, from: $0) }
    }
}
