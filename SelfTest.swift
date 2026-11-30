import Foundation

@MainActor func selfTest() {
    let fm = FileManager.default
    let tmp = realpath(NSTemporaryDirectory(), nil)!
    defer { free(tmp) }
    let home = String(cString: tmp) + "/cachebar-test-" + UUID().uuidString
    defer { try? fm.removeItem(atPath: home) }
    func file(_ rel: String, _ text: String = String(repeating: "x", count: 8192)) {
        let path = "\(home)/\(rel)"
        try! fm.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try! text.write(toFile: path, atomically: true, encoding: .utf8)
    }
    let support = "Library/Application Support/AnyApp"
    file("\(support)/Cache/Cache_Data/data_0")
    file("\(support)/Other/Cache/notes.txt")
    file("\(support)/IndexedDB/db")
    file("\(support)/Service Worker/CacheStorage/a")
    file("Code/app/node_modules/x/node_modules/y.js")
    file("Code/app/Cache/Cache_Data/data_0")
    file(".tool/node_modules/x.js")
    file(".colima/disk/Cache/Cache_Data/data_0")
    file(".bun/install/cache/links/a")
    file("secret.txt")
    file(".ed/extensions/old-1/a")
    file(".ed/extensions/live-2/a")
    file(".ed/extensions/.obsolete", #"{"old-1":true,"live-2":true}"#)
    file(".ed/extensions/extensions.json", #"[{"relativeLocation":"live-2"}]"#)
    try! fm.createSymbolicLink(atPath: "\(home)/\(support)/GPUCache", withDestinationPath: "\(home)/secret.txt")
    try! fm.linkItem(atPath: "\(home)/secret.txt", toPath: "\(home)/hard.txt")

    var failures = 0
    func check(_ ok: Bool, _ what: String) { if !ok { failures += 1; print("FAIL: \(what)") } }
    let c = Classifier(home: home)
    func cat(_ rel: String) -> Category? { c.match("\(home)/\(rel)")?.0 }
    check(cat("\(support)/Cache") == .noIssue, "any app's web cache is found")
    check(cat("\(support)/Other/Cache") == nil, "a folder only named Cache is not trusted")
    check(cat("\(support)/IndexedDB") == nil, "site data is never no-issue")
    check(cat("\(support)/Service Worker/CacheStorage") == .rebuildable, "offline site data needs review")
    check(cat("Code/app/node_modules") == .rebuildable, "project node_modules")
    check(cat("Code/app/Cache") == nil, "project folders are not caches")
    check(cat(".tool/node_modules") == nil, "installed tool is left alone")
    check(cat(".colima") == .containers, "VM disks")
    check(cat(".bun/install/cache") == nil, "linked bun cache is not no-issue")
    check(cat(".ed/extensions/old-1") == .noIssue, "obsolete extension")
    check(cat(".ed/extensions/live-2") == nil, "registered extension is kept")
    check(Classifier(home: "/nowhere").match("\(home)/\(support)/Cache") == nil, "nothing outside home is no-issue")

    let r = Scanner.scan(root: home, classifier: c)!
    check(r.items.reduce(0) { $0 + $1.bytes } == r.scanned, "categories add up to the total")
    check(r.items.filter { $0.category == .noIssue }.map(\.path).sorted()
        == ["\(home)/.ed/extensions/old-1", "\(home)/\(support)/Cache"].sorted(), "exact no-issue set, symlink ignored")
    check(r.items.filter { $0.path.contains("node_modules") }.count == 1, "nested node_modules counted once")
    check(fm.contents(atPath: "\(home)/secret.txt")?.count == 8192, "scan changes nothing")
    let cancelled = Progress(); cancelled.cancel()
    check(Scanner.scan(root: home, classifier: c, progress: cancelled) == nil, "cancel stops the scan")
    let saved = "\(home)/store/last.json"
    try! Store.save(r, to: saved)
    let loaded = Store.load(from: saved)
    check(loaded?.items.map(\.id) == r.items.map(\.id) && loaded?.scanned == r.scanned, "saved scan loads back")
    file("store/bad.json", "not json")
    check(Store.load(from: "\(home)/store/bad.json") == nil, "damaged save is ignored")
    // Cleaning: only ever inside this temporary home.
    let log = "\(home)/clean.log"
    let web = "\(home)/\(support)/Cache"
    let idle = Usage(home: home)
    func refused(_ rel: String, _ u: Usage) -> Bool { Cleaner.refusal("\(home)/\(rel)", classifier: c, usage: u) != nil }
    for rel in ["\(support)/IndexedDB", "\(support)/Service Worker/CacheStorage", "Code/app/node_modules", ".colima",
                "secret.txt", ".ed/extensions/live-2", "\(support)/GPUCache", "\(support)/../AnyApp/Cache", ""] {
        check(refused(rel, idle), "refuses \(rel)")
    }
    check(Cleaner.refusal("/etc/hosts", classifier: c, usage: idle) != nil, "refuses outside home")
    check(!refused("\(support)/Cache", idle), "idle cache is allowed")
    check(refused("\(support)/Cache", Usage(home: home, known: false)), "unknown usage blocks everything")
    check(refused("\(support)/Cache", Usage(home: home, open: ["\(home)/\(support)/Local Storage/LOCK"])), "app data open blocks its cache")
    check(refused("\(support)/Cache", Usage(home: home, names: ["anyapp"])), "running app blocks its cache")
    check(refused(".ed/extensions/old-1", Usage(home: home, editorFolders: [".ed"])), "running editor blocks old extensions")
    try! fm.createSymbolicLink(atPath: "\(home)/Library/Application Support/Linked", withDestinationPath: "\(home)/\(support)")
    check(refused("Library/Application Support/Linked/Cache", idle), "refuses a linked parent")
    try! fm.createSymbolicLink(atPath: "\(web)/Cache_Data/out", withDestinationPath: "\(home)/Code")

    let blocked = Cleaner.clean([web], classifier: c, usage: { Usage(home: home, known: false) }, log: log)
    check(blocked.freed == 0 && fm.fileExists(atPath: web), "blocked clean deletes nothing")
    let unlogged = Cleaner.clean([web], classifier: c, usage: { idle }, log: "\(home)/missing/x.log")
    check(unlogged.freed == 0 && fm.fileExists(atPath: web), "no log means no delete")
    let done = Cleaner.clean([web, "\(home)/secret.txt", "\(home)/\(support)/IndexedDB"], classifier: c, usage: { idle }, log: log)
    check(!fm.fileExists(atPath: web) && done.freed > 0 && done.remaining[web] == 0, "cache is deleted and counted")
    check(done.skipped.count == 2, "unsafe paths are skipped")
    check(fm.fileExists(atPath: "\(home)/secret.txt") && fm.fileExists(atPath: "\(home)/\(support)/IndexedDB/db")
        && fm.fileExists(atPath: "\(home)/Code/app/node_modules/x/node_modules/y.js"), "data and link targets survive")
    let text = (try? String(contentsOfFile: log, encoding: .utf8)) ?? ""
    check(text.contains("DELETING \(web)") && text.contains("SKIPPED \(home)/secret.txt"), "log records both")
    let model = Model()
    func cached(_ app: String, inUse: Bool) -> Item {
        Item(path: "\(NSHomeDirectory())/Library/Caches/\(app)/Cache", category: .noIssue, reason: "", bytes: 1, inUse: inUse)
    }
    model.result = ScanResult(items: [cached("A", inUse: false), cached("B", inUse: true)])
    check(model.selected.isEmpty, "nothing is selected until ticked")
    model.ticked = ["A"]
    model.result = ScanResult(items: [cached("A", inUse: false), cached("B", inUse: false)])
    check(model.selected.map(\.path) == [cached("A", inUse: false).path], "an app that stops running is not selected by itself")
    print(failures == 0 ? "self-test passed" : "\(failures) failed")
    if failures > 0 { exit(1) }
}
