import SwiftUI

func size(_ bytes: Int64) -> String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }

@MainActor final class Model: ObservableObject {
    @Published var result: ScanResult?
    @Published var scanning = false
    @Published var message = ""
    @Published var live: (Int, Int64, String) = (0, 0, "")
    private var progress = Progress()

    init() {
        guard let saved = Store.load() else { return }
        result = saved
        // What is running has changed since the scan, so only that part is checked again.
        Task {
            let fresh = await Task.detached { var r = saved; Scanner.markInUse(&r.items); return r }.value
            if result?.date == saved.date { result = fresh }
        }
    }

    func scan() {
        guard !scanning else { return }
        scanning = true
        message = ""
        let progress = Progress()
        self.progress = progress
        let work = Task.detached(priority: .utility) { Scanner.scan(progress: progress) }
        Task {
            while scanning { live = progress.snapshot; try? await Task.sleep(for: .milliseconds(250)) }
        }
        Task {
            let found = await work.value
            scanning = false
            if let found {
                result = found
                ticked = []
                do { try Store.save(found) } catch { message = "Scan finished but could not be saved: \(error.localizedDescription)" }
            } else { message = progress.cancelled ? "Scan cancelled" : "Could not read the disk" }
        }
    }
    func cancel() { progress.cancel() }

    @Published var ticked: Set<String> = []     // only these are ever cleaned
    @Published var confirming = false
    @Published var cleaning = false

    var groups: [CacheGroup] {
        let items = result?.items.filter { $0.category == .noIssue } ?? []
        return Dictionary(grouping: items) { CacheGroup.name($0.path) }
            .map { CacheGroup(name: $0.key, items: $0.value) }.sorted { $0.bytes > $1.bytes }
    }
    var selected: [Item] { groups.filter { ticked.contains($0.name) }.flatMap(\.items).filter { !$0.inUse } }

    /// Refreshes what is in use, then asks for confirmation.
    func askToClean() {
        guard let before = result, !cleaning, !scanning else { return }
        cleaning = true
        Task {
            let fresh = await Task.detached { var r = before; Scanner.markInUse(&r.items); return r }.value
            result = fresh
            cleaning = false
            confirming = !selected.isEmpty
            if selected.isEmpty { message = "Everything selected is in use. Close the apps first." }
        }
    }

    func clean() {
        let paths = selected.map(\.path)
        ticked = []
        confirming = false
        cleaning = true
        message = ""
        Task {
            let report = await Task.detached { Cleaner.clean(paths) }.value
            if var r = result {
                for i in r.items.indices where r.items[i].category == .noIssue {
                    if let left = report.remaining[r.items[i].path] {
                        r.scanned -= r.items[i].bytes - left
                        r.items[i].bytes = left
                    }
                }
                r.items.removeAll { $0.category == .noIssue && ($0.bytes == 0 || access($0.path, F_OK) != 0) }
                r.refreshSpace()
                result = r
                message = "Removed \(size(report.freed))." + (report.skipped.isEmpty ? "" : " \(report.skipped.count) skipped, see log.")
                do { try Store.save(r) } catch { message += " Result could not be saved." }
            }
            cleaning = false
        }
    }
}

extension Category {
    var color: Color {
        switch self {
        case .noIssue: .green
        case .rebuildable: .orange
        case .containers: .blue
        case .projects: .purple
        case .apps: .pink
        case .appData: .teal
        case .tools: .indigo
        case .personal: .yellow
        case .trash: .brown
        case .system: .mint
        }
    }
}

struct CacheGroup: Identifiable {
    let name: String
    let items: [Item]
    var id: String { name }
    var bytes: Int64 { items.reduce(0) { $0 + $1.bytes } }
    var busy: Bool { items.allSatisfy(\.inUse) }
    static func name(_ path: String) -> String {
        if let owner = Usage.owner(path, home: NSHomeDirectory()) { return owner }
        return String(path.dropFirst(NSHomeDirectory().count + 1).split(separator: "/").first ?? "Other")
    }
}

/// One fixed size, so the popover never grows past the top of the screen after it opens.
@MainActor enum Layout {
    static var size: NSSize {
        let room = (NSScreen.screens.map(\.visibleFrame.height).min() ?? 700) - 60
        return NSSize(width: 460, height: min(680, room))
    }
}

struct Panel: View {
    @ObservedObject var model: Model
    @State var open: Category?
    @State private var details: Set<String> = []
    @State private var allGroups = false
    private let maxRows = 30

    var body: some View {
        VStack(spacing: 0) {
            header.padding(16)
            Divider()
            if model.scanning { scanning }
            else if let result = model.result { results(result) }
            else { welcome }
            Divider()
            footer.padding(.horizontal, 16).padding(.vertical, 12)
        }
        .frame(width: Layout.size.width, height: Layout.size.height)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                if let r = model.result {
                    Text(size(r.free)).font(.title.bold()).monospacedDigit()
                    Text("free of \(size(r.total))").foregroundStyle(.secondary)
                } else { Text("CacheBar").font(.title.bold()) }
                Spacer()
                if model.scanning { Button("Cancel") { model.cancel() } }
                else {
                    Button { model.scan() } label: { Label("Scan", systemImage: "arrow.clockwise") }
                        .disabled(model.cleaning || model.confirming)
                }
                Menu {
                    Button("Full Disk Access...") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!)
                    }
                    Button("Show Clean Log") { NSWorkspace.shared.selectFile(Cleaner.log, inFileViewerRootedAtPath: "") }
                    Divider()
                    Button("Quit CacheBar") { NSApp.terminate(nil) }
                } label: { Image(systemName: "ellipsis.circle") }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("More")
            }
            if let r = model.result, !model.scanning {
                bar(r)
                Text("Scanned \(r.date.formatted(date: .abbreviated, time: .shortened)), \(r.unreadable) items not readable")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func bar(_ r: ScanResult) -> some View {
        GeometryReader { g in
            HStack(spacing: 1) {
                ForEach(Category.allCases, id: \.self) { c in
                    Rectangle().fill(c.color).frame(width: g.size.width * 0.96 * Double(r.bytes(c)) / Double(max(r.total, 1)))
                        .help("\(c.rawValue): \(size(r.bytes(c)))")
                }
                Rectangle().fill(.gray).frame(width: g.size.width * 0.96 * Double(r.other) / Double(max(r.total, 1)))
                    .help("macOS, swap, snapshots, unreadable: \(size(r.other))")
                Spacer(minLength: 0)
            }.background(.quaternary)
        }.frame(height: 12).clipShape(Capsule()).accessibilityHidden(true)
    }

    private var welcome: some View {
        VStack(spacing: 10) {
            Image(nsImage: Icon.image(64)).accessibilityHidden(true)
            Text("Press Scan to read the whole disk").font(.headline)
            Text("Scanning never deletes anything.").foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var scanning: some View {
        VStack(spacing: 12) {
            ProgressView().controlSize(.large)
            Text("\(model.live.0.formatted()) files, \(size(model.live.1))").font(.headline).monospacedDigit()
            Text(model.live.2).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle).padding(.horizontal, 30)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func results(_ r: ScanResult) -> some View {
        ScrollViewReader { scroll in ScrollView {
            VStack(spacing: 8) {
                cleanCard
                ForEach(Category.allCases.filter { $0 != .noIssue && r.bytes($0) > 0 }, id: \.self) { section($0, r).id($0) }
                HStack {
                    Circle().fill(.gray).frame(width: 10, height: 10)
                    Text("macOS, swap, snapshots, unreadable")
                    Spacer()
                    Text(size(r.other)).monospacedDigit()
                }.font(.callout).foregroundStyle(.secondary).padding(.horizontal, 12).padding(.vertical, 6)
            }.padding(16)
        }.onChange(of: open, initial: true) { _, now in
            if let now { DispatchQueue.main.async { withAnimation { scroll.scrollTo(now, anchor: .top) } } }
        } }.frame(maxHeight: .infinity)
    }

    private func card<V: View>(_ tint: Color, @ViewBuilder _ content: () -> V) -> some View {
        VStack(alignment: .leading, spacing: 0, content: content)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10).fill(tint))
    }

    private var cleanCard: some View {
        let groups = model.groups
        return card(.green.opacity(0.10)) {
            HStack {
                Image(systemName: "checkmark.shield.fill").foregroundStyle(.green)
                Text("No issue to remove").font(.headline)
                Spacer()
                Text(size(groups.reduce(0) { $0 + $1.bytes })).font(.title3.bold()).monospacedDigit().foregroundStyle(.green)
            }.padding(.horizontal, 12).padding(.top, 12)
            Text("Apps recreate this by themselves. Logins, chats and projects are not included.")
                .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 12).padding(.vertical, 4)
            if groups.isEmpty { Text("All clean").foregroundStyle(.secondary).padding(12) }
            ForEach(allGroups ? groups : Array(groups.prefix(6))) { group($0) }
            if groups.count > 6 {
                Button(allGroups ? "Show less" : "Show \(groups.count - 6) more") { allGroups.toggle() }
                    .buttonStyle(.plain).font(.callout).foregroundStyle(.green).padding(.horizontal, 12).padding(.vertical, 6)
            }
            Spacer().frame(height: 6)
        }
    }

    @ViewBuilder private func group(_ g: CacheGroup) -> some View {
        let shown = details.contains(g.name)
        HStack(spacing: 8) {
            Toggle(g.name, isOn: Binding(get: { !g.busy && model.ticked.contains(g.name) },
                                         set: { if $0 { model.ticked.insert(g.name) } else { model.ticked.remove(g.name) } }))
                .toggleStyle(.checkbox).labelsHidden().disabled(g.busy || model.confirming || model.cleaning)
            Button { if shown { details.remove(g.name) } else { details.insert(g.name) } } label: {
                HStack {
                    Text(g.name).lineLimit(1).truncationMode(.middle).foregroundStyle(g.busy ? .secondary : .primary)
                    if g.busy {
                        Text("in use").font(.caption2).foregroundStyle(.orange)
                            .padding(.horizontal, 6).padding(.vertical, 1).background(Capsule().fill(.orange.opacity(0.15)))
                    }
                    Spacer()
                    Text(size(g.bytes)).monospacedDigit()
                    chevron(shown)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityHint("Shows folders")
        }.padding(.horizontal, 12).padding(.vertical, 4)
        if shown { rows(g.items, .green).padding(.leading, 22) }
    }

    private func section(_ c: Category, _ r: ScanResult) -> some View {
        let items = r.items.filter { $0.category == c }
        let shown = open == c
        return card(.primary.opacity(shown ? 0.07 : 0.04)) {
            Button { open = shown ? nil : c } label: {
                HStack(spacing: 10) {
                    Circle().fill(c.color).frame(width: 10, height: 10)
                    Text(c.rawValue).fontWeight(.medium)
                    Spacer()
                    Text(size(r.bytes(c))).monospacedDigit().foregroundStyle(.secondary)
                    chevron(shown)
                }.padding(.horizontal, 12).padding(.vertical, 10).contentShape(Rectangle())
            }.buttonStyle(.plain)
            if shown { rows(items, c.color).padding(.bottom, 8) }
        }
    }

    private func chevron(_ shown: Bool) -> some View {
        Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.tertiary)
            .rotationEffect(.degrees(shown ? 90 : 0)).frame(width: 14)
    }

    private func rows(_ items: [Item], _ color: Color) -> some View {
        let top = items.first?.bytes ?? 1
        let rest = items.dropFirst(maxRows)
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(items.prefix(maxRows)) { Row(item: $0, share: Double($0.bytes) / Double(max(top, 1)), color: color) }
            if !rest.isEmpty {
                Text("\(rest.count) smaller items, \(size(rest.reduce(0) { $0 + $1.bytes }))")
                    .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 12).padding(.top, 4)
            }
        }
    }

    @ViewBuilder private var footer: some View {
        let bytes = model.selected.reduce(Int64(0)) { $0 + $1.bytes }
        VStack(spacing: 8) {
            if !model.message.isEmpty { Text(model.message).font(.caption).foregroundStyle(.orange) }
            if model.confirming {
                Text("Delete \(size(bytes)) from \(model.selected.count) folders? This cannot be undone.").font(.callout.bold())
                HStack {
                    Button { model.confirming = false } label: { Text("Keep").frame(maxWidth: .infinity) }.keyboardShortcut(.cancelAction)
                    Button(role: .destructive) { model.clean() } label: { Text("Delete \(size(bytes))").frame(maxWidth: .infinity) }
                        .buttonStyle(.borderedProminent).tint(.red)
                }.controlSize(.large)
            } else {
                Button { model.askToClean() } label: {
                    Text(model.cleaning ? "Working..." : model.selected.isEmpty ? "Tick apps to clean" : "Clean \(size(bytes))").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).tint(Color(red: 0.08, green: 0.50, blue: 0.24)).controlSize(.large)
                .disabled(model.scanning || model.cleaning || model.selected.isEmpty)
            }
        }
    }
}

/// A folder: its name, where it is, and how big it is next to the largest one. Click opens Finder.
struct Row: View {
    let item: Item
    let share: Double
    let color: Color
    @State private var hover = false

    var body: some View {
        Button { NSWorkspace.shared.selectFile(item.path, inFileViewerRootedAtPath: "") } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text((item.path as NSString).lastPathComponent).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    if hover { Image(systemName: "arrow.up.forward.square").font(.caption).foregroundStyle(.secondary) }
                    Text(size(item.bytes)).monospacedDigit()
                }.font(.callout)
                HStack(spacing: 8) {
                    Text((((item.path as NSString).deletingLastPathComponent) as NSString).abbreviatingWithTildeInPath)
                        .lineLimit(1).truncationMode(.middle)
                    Spacer()
                    if item.inUse { Text("in use").foregroundStyle(.orange) }
                    else if !item.reason.isEmpty { Text(item.reason).lineLimit(1).layoutPriority(1) }
                }.font(.caption2).foregroundStyle(.secondary)
                GeometryReader { g in
                    Capsule().fill(color.opacity(0.6)).frame(width: max(3, g.size.width * share))
                }.frame(height: 3).accessibilityHidden(true)
            }
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 6).fill(.primary.opacity(hover ? 0.07 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help("Show in Finder: \(item.path)")
    }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = Model()
    private var status: NSStatusItem?
    private let popover = NSPopover()
    private var window: NSWindow?
    var snapshotPath: String?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // New icons start at the far left, which is hidden behind the notch when the menu bar is full.
        UserDefaults.standard.register(defaults: ["NSStatusItem Preferred Position CacheBar": 320])
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.autosaveName = "CacheBar"
        item.button?.image = Icon.image(18)
        item.button?.target = self
        item.button?.action = #selector(toggle)
        status = item
        popover.behavior = .transient
        popover.contentViewController = NSHostingController(rootView: Panel(model: model))
        showWindow()
        if let snapshotPath { snapshot(to: snapshotPath) }
    }

    /// Opening the app again (Spotlight, Finder) brings the window back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showWindow()
        return false
    }

    @objc private func toggle() {
        guard let button = status?.button else { return }
        if popover.isShown { popover.performClose(nil); return }
        window?.orderOut(nil)
        popover.contentSize = Layout.size
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func showWindow() {
        popover.performClose(nil)
        if window == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: Panel(model: model)))
            w.title = "CacheBar"
            w.setContentSize(Layout.size)
            w.styleMask = [.titled, .closable, .miniaturizable]
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Saves pictures of the window before, during and after a scan, for checking the layout.
    private func snapshot(to path: String) {
        func save(_ name: String) {
            guard let view = window?.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(path)-\(name).png"))
        }
        Task {
            try? await Task.sleep(for: .seconds(1)); save("idle")
            model.scan()
            try? await Task.sleep(for: .seconds(3)); save("scanning")
            while model.scanning { try? await Task.sleep(for: .milliseconds(500)) }
            try? await Task.sleep(for: .seconds(1)); save("result")
            let shown = NSHostingController(rootView: Panel(model: model, open: .appData))
            window?.contentViewController = shown
            try? await Task.sleep(for: .seconds(1)); save("open")
            model.ticked = Set(model.groups.map(\.name))
            model.confirming = true
            try? await Task.sleep(for: .seconds(1)); save("confirm")
            model.confirming = false
            model.ticked = []
            toggle()
            try? await Task.sleep(for: .seconds(1))
            if let f = popover.contentViewController?.view.window?.frame, let screen = NSScreen.main?.visibleFrame {
                print("popover \(f) screen \(screen) top visible: \(f.maxY <= screen.maxY + 1 && f.minY >= screen.minY)")
            } else { print("popover did not open") }
            NSApp.terminate(nil)
        }
    }
}

@main enum Main {
    @MainActor static func main() {
        if CommandLine.arguments.contains("--self-test") { selfTest(); return }
        if CommandLine.arguments.contains("--scan") {
            guard let r = Scanner.scan() else { print("scan failed"); exit(1) }
            print("total \(size(r.total)) free \(size(r.free)) scanned \(size(r.scanned)) other \(size(r.other)) files \(r.files) unreadable \(r.unreadable) seconds \(Int(r.seconds))")
            for c in Category.allCases {
                print("\n\(c.rawValue): \(size(r.bytes(c)))")
                for i in r.items.filter({ $0.category == c }).prefix(c == .noIssue ? 25 : 6) {
                    print("  \(size(i.bytes))\(i.inUse ? " [in use]" : "")  \(i.path)  \(i.reason)")
                }
            }
            return
        }
        let arguments = CommandLine.arguments
        if let i = arguments.firstIndex(of: "--iconset"), i + 1 < arguments.count {
            do { try Icon.writeIconset(to: arguments[i + 1]) } catch { print("iconset failed: \(error)"); exit(1) }
            return
        }
        let app = NSApplication.shared
        let delegate = AppDelegate()
        if let i = arguments.firstIndex(of: "--snapshot"), i + 1 < arguments.count { delegate.snapshotPath = arguments[i + 1] }
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
}
