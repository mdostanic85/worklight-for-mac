import SwiftUI

/// The folders where Claude may change files when it works on a task: a prototype, a website, an app. Only the person chooses them.
struct WorkFolder: Codable, Hashable, Identifiable {
    var path: String
    var id: String { path }
    var name: String { (path as NSString).lastPathComponent }
    var short: String { path.replacingOccurrences(of: NSHomeDirectory(), with: "~") }

    /// The folders where this person already worked with Claude Code, the newest first. It reads only Claude Code's own list and never opens the folders, so macOS asks nothing.
    static func known(_ list: [String], used: (String) -> Date?, projects: [Project], home: String = NSHomeDirectory()) -> [WorkFolder] {
        let off = ["/tmp", "/private", "/var", home + "/Downloads", home + "/Library", home + "/.claude"], roots = [home, home + "/Documents", home + "/Desktop", home + "/Developer", "/"]
        func isOne(_ p: String) -> Bool { p.hasPrefix("/") && !roots.contains(p) && !off.contains { p == $0 || p.hasPrefix($0 + "/") } && !p.contains("/.") && !p.contains("worktrees") }
        let all = list.filter(isOne).compactMap { p in used(p).map { (WorkFolder(path: p), $0) } }.sorted { $0.1 > $1.1 }.map(\.0)
        // A folder with the name of a project of this person is more likely the right one.
        let near = all.filter { f in projects.contains { $0.isIn(f.name.replacingOccurrences(of: "-", with: " ")) } }
        return Array((near + all.filter { !near.contains($0) }).prefix(6))
    }
    static func known(_ projects: [Project]) -> [WorkFolder] {
        let home = NSHomeDirectory()
        guard let d = try? Data(contentsOf: URL(fileURLWithPath: home + "/.claude.json")), let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let p = o["projects"] as? [String: Any] else { return [] }
        return known(Array(p.keys), used: { path in
            let slug = String(path.map { $0.isASCII && ($0.isLetter || $0.isNumber) ? $0 : "-" })
            return (try? FileManager.default.attributesOfItem(atPath: home + "/.claude/projects/" + slug))?[.modificationDate] as? Date
        }, projects: projects)
    }
}

extension Store {
    /// The answer to Claude's question that opens the window for choosing a folder. The words are in the prompt too.
    static let pickFolder = "Choose a folder"

    /// Gives back the folder, and Claude may change files in it from now on.
    @discardableResult func addFolder(_ path: String? = nil) -> WorkFolder? {
        var path = path
        if path == nil {
            let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = false; p.canCreateDirectories = true; p.prompt = "Choose"; p.message = "Choose the folder of your prototype or code, or make a new one. Claude may change files only there."
            guard p.runModal() == .OK else { return nil }
            path = p.url?.path
        }
        guard let path, WorkFolder.fits(path) else { if path != nil { say("Choose one project, not a whole disk or your home folder") }; return nil }
        let f = WorkFolder(path: path)
        var p = Profile.current; if !(p.folders ?? []).contains(f) { p.folders = (p.folders ?? []) + [f]; p.save() }
        return f
    }
    func removeFolder(_ f: WorkFolder) { Profile.current.folders?.removeAll { $0 == f }; Profile.current.save() }
}
extension WorkFolder {
    static func fits(_ path: String, home: String = NSHomeDirectory()) -> Bool {
        let p = URL(fileURLWithPath: path).standardizedFileURL.path
        return p.split(separator: "/").count > 2 && ![home, home + "/Documents", home + "/Desktop", home + "/Downloads", home + "/Library", home + "/.claude"].contains(p) && !p.hasPrefix(home + "/Library/") && !p.hasPrefix(home + "/.")
    }
}

/// One row: which folders are chosen, and a list with the likely ones.
struct FolderRow: View {
    @Environment(Store.self) private var store
    @State private var mine = Profile.current.folders ?? []
    @State private var known: [WorkFolder] = []
    private static let other = "\u{0}other"
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 4) { Text("Prototype or code").font(F.head(17, .semibold)); Text(mine.isEmpty ? "Optional. Claude changes files only in the folder you choose." : "Claude may change files only here.").font(F.text(14)).foregroundStyle(C.mist) }.fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Dropdown(title: "Folder", items: known.filter { !mine.contains($0) }.map { .init(id: $0.path, label: $0.name) } + [.init(id: Self.other, label: "Another or a new folder", icon: "folder")], chosen: "", label: mine.isEmpty ? "Choose" : "Add", most: 28) { id in
                    store.addFolder(id == Self.other ? nil : id); withAnimation(.morph) { mine = Profile.current.folders ?? [] }
                }
            }.frame(minHeight: 70)
            ForEach(mine) { f in
                HStack(spacing: 12) {
                    Image(systemName: "folder").foregroundStyle(C.lilac).accessibilityHidden(true)
                    Text(f.name).font(F.text(15)).foregroundStyle(C.ink).help(f.short)
                    Spacer(minLength: 0)
                    Button("Remove") { store.removeFolder(f); withAnimation(.morph) { mine = Profile.current.folders ?? [] } }.buttonStyle(.link2)
                }.frame(height: 40)
            }
        }
        .onAppear { known = WorkFolder.known(store.projects.mine) }.onChange(of: store.projects.at) { known = WorkFolder.known(store.projects.mine) }
    }
}
