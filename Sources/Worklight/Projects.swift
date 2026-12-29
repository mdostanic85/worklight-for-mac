import SwiftUI

// The projects that the person works on now, found in Confluence, Jira and the logged hours, confirmed by that person, and which of them the app shows.

/// A project is a whole engagement: a client or a product. Its modules, features and tickets are work inside it, never projects.
struct Project: Codable, Identifiable, Hashable {
    struct Proof: Codable, Hashable { var source: String; var text: String; var text_sr: String?; var url: String? }
    /// The real name, only when a source says it. The code name, only when there is one. Many projects have just one of the two.
    var client: String?, code: String?
    var clientProof: Proof?, codeProof: Proof?
    var what: String, what_sr: String?
    /// How a card is recognised: the keys of its Jira projects, and names that only this project uses.
    var jira: [String], words: [String]
    var last: String?
    var proof: [Proof]
    /// Why it is not sure that the person works on it. Then only the person decides.
    var doubt: String?, doubt_sr: String?
    /// What the person said: it is mine, or it is not.
    var answer: Bool?

    var id: String { (code ?? client ?? "").lowercased() }
    var name: String { switch (client, code) { case (let n?, let c?): "\(n) (\(c))"; case (let n?, nil): n; case (nil, let c): c ?? "" } }
    /// The answer decides. Without one, only a project with no doubt counts.
    var mine: Bool { answer ?? (doubt == nil) }
    var open: Bool { answer == nil && doubt != nil }

    func called(_ t: String) -> Bool { let t = t.trimmingCharacters(in: .whitespaces).lowercased(); return !t.isEmpty && [name, client, code].contains { $0?.lowercased() == t } }
    func isIn(_ text: String) -> Bool {
        jira.contains { !$0.isEmpty && text.contains("\($0)-") && text.range(of: "\\b\(NSRegularExpression.escapedPattern(for: $0))-\\d", options: .regularExpression) != nil }
            || ([client, code].compactMap { $0 } + words).contains { $0.count > 2 && text.range(of: "(?<![\\p{L}\\p{N}])\(NSRegularExpression.escapedPattern(for: $0))(?![\\p{L}\\p{N}])", options: [.regularExpression, .caseInsensitive]) != nil }
    }

    /// Claude's answer is checked here once more, because a wrong project in the list is worse than a question:
    /// a name needs a source that really has this name in it, work older than 30 days is not active, and one single source is not enough to be sure.
    func checked(now: Date, told: String? = nil) -> Project? {
        func clean(_ t: String?) -> String? { t.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : $0 } }
        func says(_ p: Proof?, _ n: String?) -> Bool { p.flatMap { p in n.map { p.text.localizedCaseInsensitiveContains($0) } } ?? false }
        var p = self
        p.client = clean(client); p.code = clean(code); p.answer = nil; p.doubt = clean(doubt); p.doubt_sr = clean(doubt_sr)
        if p.code?.lowercased() == p.client?.lowercased() || !says(codeProof, p.code) && p.client != nil { p.code = nil }
        if !says(clientProof, p.client) {
            if p.code != nil { p.client = nil } else if p.doubt == nil { p.doubt = "No source shows this name clearly."; p.doubt_sr = "Nijedan izvor ne pokazuje jasno ovo ime." }
        }
        p.clientProof = p.client == nil ? nil : p.clientProof; p.codeProof = p.code == nil ? nil : p.codeProof
        guard p.client != nil || p.code != nil else { return nil }
        if let t = clean(told), [p.client, p.code].compactMap({ $0 }).contains(where: { $0.localizedCaseInsensitiveContains(t) || t.localizedCaseInsensitiveContains($0) }) { p.answer = true; p.doubt = nil; p.doubt_sr = nil; return p }
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX")
        guard !proof.isEmpty, let day = last.flatMap({ f.date(from: String($0.prefix(10))) }), now.timeIntervalSince(day) < 31 * 86400 else { return nil }
        let seen = Set(proof.map { $0.source.lowercased() })
        if p.doubt == nil, seen.count < 2 { p.doubt = "Your work on it shows in only one source: \(proof[0].source)."; p.doubt_sr = "Tvoj rad na njemu se vidi samo u jednom izvoru: \(proof[0].source)." }
        return p
    }
}

struct ProjectBook: Codable {
    /// The list from before 29 Dec 2026 had modules in it instead of projects. It has no version, so it cannot be read and a new search starts.
    var version = 2
    var found: [Project] = []
    /// Nothing here means all projects, also the ones that are found later.
    var chosen: [String]?
    var at: Date?
    /// When the person said that the list is right. Before that the app does not use it.
    var confirmed: Date?
    /// Whose list it is, as Jira and Confluence know the person.
    var who: String?
    /// The cards of the brief that Claude sorted in the search, for the days before a new brief writes the project on every card.
    var sorted: [String: String] = [:]

    static var file: URL { Config.support.appendingPathComponent("projects.json") }
    static func load() -> ProjectBook { (try? JSONDecoder().decode(ProjectBook.self, from: Data(contentsOf: file))) ?? .init() }
    func save() { if let d = try? JSONEncoder().encode(self) { try? d.write(to: Self.file, options: .atomic) } }

    var mine: [Project] { found.filter(\.mine) }
    var open: Bool { found.contains(where: \.open) }
    var ready: Bool { confirmed != nil && !mine.isEmpty }
    func shows(_ p: Project) -> Bool { p.mine && chosen?.contains(p.id) ?? true }

    /// Turns one project on or off. One always stays on, and all of them together are the same as no choice.
    mutating func toggle(_ p: Project) {
        var now = Set(mine.filter(shows).map(\.id))
        if now.contains(p.id) { now.remove(p.id) } else { now.insert(p.id) }
        guard !now.isEmpty else { return }
        chosen = now.count == mine.count ? nil : mine.map(\.id).filter(now.contains)
    }
    mutating func answer(_ p: Project, _ mine: Bool) {
        guard let i = found.firstIndex(where: { $0.id == p.id }) else { return }
        found[i].answer = mine; chosen = nil
    }

    /// Which projects a card belongs to. The name on the card decides, then what Claude sorted, then its title and its ticket. Only when they all say nothing, the rest of the text does.
    func projects(of t: BriefFile.Text) -> Set<String> {
        if let n = t.project, let f = mine.first(where: { $0.called(n) }) { return [f.id] }
        if let s = sorted[t.id] { return mine.contains { $0.id == s } ? [s] : [] }
        let near = Set(mine.filter { $0.isIn(t.head) }.map(\.id))
        return near.isEmpty ? Set(mine.filter { $0.isIn(t.rest) }.map(\.id)) : near
    }

    /// A new search keeps the answers and the choice. The person confirms again only when the list is not the same.
    func with(_ new: [Project], who: String? = nil, sorted: [String: String] = [:], at: Date) -> ProjectBook {
        let old = Dictionary(found.map { ($0.id, $0.answer) }) { a, _ in a }
        let list = new.map { p in var p = p; p.answer = p.answer ?? old[p.id] ?? nil; return p }
        var b = ProjectBook(found: list, at: at, who: who ?? self.who, sorted: sorted)
        let ids = Set(b.mine.map(\.id)), left = chosen?.filter(ids.contains)
        b.chosen = left?.isEmpty == true || left?.count == ids.count ? nil : left
        if ids == Set(mine.map(\.id)), !b.open { b.confirmed = confirmed }
        return b
    }
}

extension BriefFile {
    /// The words of one card, for finding its project.
    struct Text: Decodable { var id: String; var project: String?; var head: String; var rest: String }
    static func texts(_ url: URL) -> [Text] {
        guard let source = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return texts(js: source + "\n;const ALL = [BRIEF.top, BRIEF.week, BRIEF.strategy?.items, BRIEF.decisions, BRIEF.checks, BRIEF.later].flatMap(x => x ?? []);")
    }
    /// A task that was made in the chat.
    static func text(card json: String) -> Text? { texts(js: "const ALL = [\(json)];").first }
}

extension Store {
    /// The choice in the switcher for everything that belongs to no project.
    static let other = "\u{0}other"

    /// A card without a known project always shows. It is better to see one too many than to miss a deadline.
    func wanted(_ id: String) -> Bool { projects.chosen == nil || projectsOf[id].map { $0.isEmpty || $0.contains { projects.chosen!.contains($0) } } ?? true }
    func wanted(text: String) -> Bool { projects.chosen == nil || { let p = projects.mine.filter { $0.isIn(text) }; return p.isEmpty || p.contains(where: projects.shows) }() }

    /// The same with the switcher on the page. There only what surely belongs to the project shows, because that is what a person asks for with it.
    func inView(_ id: String) -> Bool { wanted(id) && chose(projectsOf[id] ?? []) }
    /// Nothing chosen is everything. What belongs to no project counts as "other".
    private func chose(_ of: Set<String>) -> Bool { only.isEmpty || !only.isDisjoint(with: of.isEmpty ? [Self.other] : of) }
    func inView(text: String) -> Bool {
        wanted(text: text) && chose(Set(projects.mine.filter { $0.isIn(text) }.map(\.id)))
    }
    /// Something opens from the chat, the menu bar or a widget. When the switcher hides it, all projects show again.
    func reveal(_ id: String?) { if !only.isEmpty, let id, projectsOf[id] != nil, !inView(id) { only = [] } }

    /// The projects that the switcher offers: the ones that are on in the settings, first those with something open.
    var switchable: [Project] { let l = projects.mine.filter(projects.shows); return l.filter { count($0) > 0 } + l.filter { count($0) == 0 } }
    /// What an empty page says while one project is chosen: that it is empty, and where the open things of the chosen projects are.
    var nothing: String? {
        guard let first = only.first else { return nil }
        let name = only.count > 1 ? L("the chosen projects", "izabrane projekte") : first == Self.other ? L("Other", "Ostalo") : projects.mine.first { $0.id == first }?.name ?? first
        let notes = NoteTab.allCases.flatMap { notes($0) }.filter { !isFinished($0.id) }.count
        let places = [(L("Today", "Danas"), openCards(week: false).count), (L("Week", "Nedelja"), openCards(week: true).count), (L("Strategy", "Strategija"), proposals(.progress).count + proposals(.proposed).count), (L("Context", "Kontekst"), notes)]
            .filter { $0.1 > 0 }.map { "\($0.0) (\($0.1))" }
        return L("Nothing here for \(name).", "Ovde nema ništa za \(name).") + (places.isEmpty ? "" : "\n" + L("Look in: ", "Pogledaj: ") + places.joined(separator: ", "))
    }
    /// The text for the daily, without the parts about other projects. A part that names no project belongs to the project of the meeting.
    var dailyText: String? {
        guard let d = brief?.daily else { return nil }
        guard !only.isEmpty else { return d.text }
        let home = Set(projects.mine.filter { $0.isIn(d.meeting ?? "") }.map(\.id))
        let parts = d.text.components(separatedBy: "\n\n").filter { t in let at = Set(projects.mine.filter { $0.isIn(t) }.map(\.id)); return chose(at.isEmpty ? home : at) }
        return parts.isEmpty ? nil : parts.joined(separator: "\n\n")
    }
    /// The same for an earlier day. A card that is not in today's brief any more is found by its title and tickets, and only when they say nothing, by everything else that it says.
    func inView(_ t: PastTask) -> Bool {
        if projectsOf[t.id] != nil { return inView(t.id) }
        let c = t.card, n = t.note
        var head: [String?] = [t.title, c?.basis?.ref, c?.link?.label, c?.link?.url, n?.link?.label, n?.link?.url]
        head += t.record?.refs ?? []
        var rest: [String?] = [c?.why, c?.detail, c?.context, c?.explain?.what, n?.what, n?.you, n?.more, t.record?.note]
        for s in (c?.next ?? []) + (c?.steps ?? []) { rest += [s.text, s.url] }
        rest += (c?.sources ?? []).map(\.label)
        for w in t.work { rest.append(w.summary); rest += w.links.map(\.label) }
        for words in [head, rest] {
            let text = words.compactMap { $0 }.joined(separator: "\n")
            if projects.mine.contains(where: { $0.isIn(text) }) { return inView(text: text) }
        }
        return inView(text: "")
    }
    /// Nothing means all projects.
    func look(at project: String?) { show(project.map { [$0] } ?? []) }
    /// Adds a project to the view or takes it out. The last one that goes, and all of them together, are the same as all projects.
    func lookAlso(at project: String) {
        let next = only.symmetricDifference([project]), all = Set(switchable.map(\.id)).union(others > 0 ? [Self.other] : [])
        show(all.isSubset(of: next) ? [] : next)
    }
    private func show(_ next: Set<String>) { withAnimation(.morph) { only = next; light += 1; openFirst() } }

    private var cardTexts: [BriefFile.Text] { BriefFile.texts(Config.folder.appendingPathComponent("data.js")) + own.filter { $0.base == nil }.compactMap { BriefFile.text(card: $0.en) } }
    func sortProjects() {
        guard !projects.mine.isEmpty else { projectsOf = [:]; return }
        projectsOf = Dictionary(cardTexts.map { ($0.id, projects.projects(of: $0)) }) { a, _ in a }
    }

    func choose(_ change: (inout ProjectBook) -> Void) {
        withAnimation(.morph) { change(&projects); only = []; sortProjects(); light += 1; openFirst() }
        projects.save()
    }
    func confirmProjects() { choose { $0.confirmed = Date() } }

    /// How many open things of the brief belong to a project, or to none.
    func count(_ p: Project) -> Int { open { $0.contains(p.id) } }
    var others: Int { open(\.isEmpty) }
    private func open(_ fits: (Set<String>) -> Bool) -> Int {
        let closed = Set((en?.strategy?.items?.items ?? []).filter { ["done", "declined"].contains(status($0)) }.map(\.id))
        return projectsOf.filter { fits($0.value) && !isFinished($0.key) && !closed.contains($0.key) }.count
    }

    var projectSearch: Job? { jobs.first { $0.kind == .projects } }
    /// `told` is the name of a project that the person misses in the list.
    func findProjects(told: String? = nil) {
        guard projectSearch == nil else { return }
        withAnimation(.smooth(duration: 0.231)) { problem = nil }
        toldProject = told
        let job = Job(.projects, lines: ["Confluence", "Jira", "Calendar", "Granola"].map { .init(id: $0, title: $0, titleSr: $0, mark: .waiting) })
        launch(job, prompt: Prompts.projects(mine: projects.found.filter { $0.answer == true }.map(\.name), notMine: projects.found.filter { $0.answer == false }.map(\.name), told: told, cards: cardTexts.map { ($0.id, $0.head) }), schema: Prompts.projectSchema)
    }

    func foundProjects(_ job: Job, _ outcome: ClaudeRun.Outcome) {
        end(job)
        let told = toldProject; toldProject = nil
        switch outcome {
        case .stopped: break
        case .failed(let why): RunLog.add(job, "failed", ["why": why]); show(why, job)
        case .done(let o, _):
            RunLog.add(job, "result", o)
            let new = Self.projects(in: o, now: Date(), told: told)
            guard !new.isEmpty else { return show(L("No active project was found for you. Check that Jira and Confluence are connected.", "Za tebe nije pronađen nijedan aktivan projekat. Proveri da li su Jira i Confluence povezani."), job) }
            let sorted = Self.sorted(in: o, new)
            withAnimation(.morph) { projects = projects.with(new, who: o["who"] as? String, sorted: sorted, at: Date()); only = []; sortProjects(); light += 1 }
            projects.save()
            takeProfile(o)
            let words = L("Projects found: \(new.count). Check if they are right.", "Pronađeno projekata: \(new.count). Proveri da li su tačni.")
            say(words); notify(words, new.map(\.name).joined(separator: ", "), question: false)
        }
    }
    /// The same search says who the person works with, what they do and where their Jira is. An answer that the person gave stays.
    private func takeProfile(_ o: [String: Any]) {
        guard Config.own else { return }
        var p = Profile.current
        if let w = o["who"] as? String, w.contains(" ") { p.name = w }
        p.role = p.role ?? (o["role"] as? String).flatMap(Profile.Role.init)
        if let s = o["site"] as? String, let m = s.firstMatch(of: #/^https:\/\/[a-z0-9-]+\.atlassian\.net/#) { p.site = String(m.output) }
        p.mates = ((o["people"] as? [[String: Any]]) ?? []).compactMap { d in (d["name"] as? String).map { .init(name: $0, why: d["why"] as? String ?? "") } }
        p.save()
    }
    nonisolated static func projects(in o: [String: Any], now: Date, told: String? = nil) -> [Project] {
        guard let d = try? JSONSerialization.data(withJSONObject: o["projects"] ?? []), let all = try? JSONDecoder().decode(Lossy<Project>.self, from: d) else { return [] }
        var seen = Set<String>()
        return all.items.compactMap { $0.checked(now: now, told: told) }.filter { seen.insert($0.id).inserted }
    }
    /// The card's id and the project's id. A card that Claude put nowhere stays in the list with an empty name, so nothing guesses later.
    nonisolated static func sorted(in o: [String: Any], _ all: [Project]) -> [String: String] {
        Dictionary(((o["cards"] as? [[String: Any]]) ?? []).compactMap { c in (c["id"] as? String).map { id in (id, all.first { $0.called(c["project"] as? String ?? "") }?.id ?? "") } }) { a, _ in a }
    }

    /// For the runs that write the brief.
    var projectsForBrief: String {
        guard projects.ready else { return "" }
        let names = projects.mine.map(\.name).joined(separator: "; ")
        let tag = " Give every card, decision, check, later item and proposal that you write a \"project\", with exactly one of these names: \(names). Leave the field out when it belongs to none of them. Modules, features and tickets are parts of a project, so write the project and not the module."
        guard projects.chosen != nil else { return tag }
        let on = projects.mine.filter(projects.shows).map(\.name).joined(separator: "; "), off = projects.mine.filter { !projects.shows($0) }.map(\.name).joined(separator: "; ")
        return tag + " \(Config.me) chose to see only these projects: \(on). Do not read or add anything for: \(off). Items of those projects that already stand in data.js stay as they are. The meetings of the day, the people who are away, and work that belongs to no project always stay in."
    }
}

// MARK: the switcher in the top bar

/// All projects, one or more of them, or what belongs to none. It stands in the top bar before the pages, because it changes all of them.
/// A small window has little room between the logo and the ring, so there the button has no title.
struct ProjectSwitcher: View {
    var wide: Bool
    @Environment(Store.self) private var store
    private static let all = "", more = "\u{0}settings"
    var body: some View {
        let list = store.switchable, others = store.others, book = store.projects
        HStack(spacing: wide ? 20 : 12) {
            Rectangle().fill(C.line.opacity(0.3)).frame(width: 1, height: 26).accessibilityHidden(true)
            if book.ready {
                Dropdown(title: store.L("Project", "Projekat"),
                         items: [.init(id: Self.all, label: store.L("All projects", "Svi projekti"))]
                            + list.map { p in .init(id: p.id, label: p.name, note: note(store.count(p))) }
                            + (others > 0 ? [.init(id: Store.other, label: store.L("Other", "Ostalo"), note: note(others))] : [])
                            + [.init(id: Self.more, label: store.L("Choose in Settings", "Izaberi u podešavanjima"), icon: "gearshape")],
                         chosen: store.only.count > 1 ? "\u{0}many" : store.only.first ?? Self.all, label: store.L("\(store.only.count) selected", "Izabrano: \(store.only.count)"), look: store.only.isEmpty ? .framed : .framedOn, side: wide ? 18 : 14, named: wide, most: wide ? 32 : 14,
                         several: list.count > 1 ? .init(on: { store.only }, flip: store.lookAlso) : nil) { id in
                    if id == Self.more { settings() } else { store.look(at: id == Self.all ? nil : id) }
                }
                .help(store.L("Changes only what you see. The sync still reads all your projects.", "Menja samo ono što vidiš. Sinhronizacija i dalje čita sve tvoje projekte."))
            } else {
                Button(action: settings) { HStack(spacing: 9) { if wide { Text(store.L("Project", "Projekat")).fontWeight(.medium).foregroundStyle(C.lilac) }; Text(book.found.isEmpty ? store.L("Find projects", "Nađi projekte") : store.L("Check projects", "Proveri projekte")) } }.buttonStyle(GlassButton(look: .framed, side: 18))
            }
        }
        .fixedSize()
    }
    private func note(_ n: Int) -> String? { n > 0 ? store.L("\(n) open", "\(n) otvoreno") : nil }
    private func settings() { store.settingsTab = .projects; store.showSettings(true) }
}

// MARK: the list that the person checks, in the first setup and in the settings

struct ProjectList: View {
    @Environment(Store.self) private var store
    @State private var missing = ""
    var body: some View {
        let book = store.projects, job = store.projectSearch
        VStack(alignment: .leading, spacing: 0) {
            if let job {
                VStack(alignment: .leading, spacing: 12) {
                    HStack { Text(job.now.map { store.L("Looking in \($0.title)", "Gledam: \($0.titleSr)") } ?? store.L("Putting the list together", "Sastavljam listu")).font(F.text(15)).foregroundStyle(C.mist); Spacer(); Button(store.L("Stop", "Zaustavi")) { store.stop(job) }.buttonStyle(.link2) }
                    WorkBar(value: job.progress, height: 7)
                }.padding(.vertical, 16)
                if !book.found.isEmpty { line }
            } else if book.found.isEmpty {
                VStack(alignment: .leading, spacing: 16) {
                    Text(store.L("Claude looks in Confluence, Jira and your logged hours, and lists only the projects you work on now. You then check if the list is right.", "Claude gleda Confluence, Jiru i tvoje upisane sate, i izdvaja samo projekte na kojima sada radiš. Onda ti proveravaš da li je lista tačna.")).font(F.text(15)).foregroundStyle(C.mist).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                    Button(store.L("Find my projects", "Pronađi moje projekte")) { store.findProjects() }.buttonStyle(.ice)
                }.padding(.vertical, 14)
            }
            ForEach(Array(book.found.enumerated()), id: \.element.id) { i, p in
                if i > 0 { line }
                ProjectRow(p: p)
            }
            if job == nil, !book.found.isEmpty {
                line
                HStack(spacing: 12) {
                    TextField(store.L("Is a project missing? Write its name", "Nedostaje projekat? Napiši ime"), text: $missing).textFieldStyle(.plain).font(F.text(15)).padding(.horizontal, 18).frame(height: 44).background(Capsule().fill(.white.opacity(0.06))).onSubmit(search)
                    Button(store.L("Search", "Potraži"), action: search).buttonStyle(.frost).disabled(missing.trimmingCharacters(in: .whitespaces).isEmpty)
                }.padding(.vertical, 14)
            }
        }
    }
    private func search() { let t = missing.trimmingCharacters(in: .whitespaces); guard !t.isEmpty else { return }; missing = ""; store.findProjects(told: t) }
    private var line: some View { Rectangle().fill(C.line.opacity(0.12)).frame(height: 1) }
}

/// One project: its name, what it is, how the app knows it, and what the person says about it.
private struct ProjectRow: View {
    var p: Project
    @Environment(Store.self) private var store
    var body: some View {
        let book = store.projects, on = book.shows(p), alone = on && book.mine.filter(book.shows).count == 1, sure = p.mine
        HStack(alignment: .center, spacing: 20) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 10) { Text(p.name).font(F.head(17, .semibold)).foregroundStyle(C.ink); state }
                Text(store.sr ? p.what_sr ?? p.what : p.what).font(F.text(14)).foregroundStyle(C.mist)
                if p.open { Text(store.sr ? p.doubt_sr ?? p.doubt ?? "" : p.doubt ?? "").font(F.text(14)).foregroundStyle(C.amber) }
                Text(p.answer == false ? store.L("You said that this is not your project.", "Označeno je da ovo nije tvoj projekat.") : store.L("Your work shows in: ", "Tvoj rad se vidi u: ") + p.proof.map(\.source).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }.joined(separator: ", ")).font(F.text(13)).foregroundStyle(C.mist.opacity(0.8))
                    .help(p.proof.map { "\($0.source): " + (store.sr ? $0.text_sr ?? $0.text : $0.text) }.joined(separator: "\n"))
                if let n = p.clientProof ?? p.codeProof {
                    HStack(spacing: 6) {
                        Text(p.client == nil ? store.L("Only a code name. No source names the client.", "Samo kodno ime. Nijedan izvor ne navodi klijenta.") : store.L("Real name from \(n.source)", "Pravo ime iz: \(n.source)")).font(F.text(13)).foregroundStyle(C.mist.opacity(0.8)).help(n.text)
                        if let u = n.url, u.hasPrefix("https://") { Button(store.L("Open", "Otvori")) { store.open(u) }.buttonStyle(.link2) }
                    }
                }
            }
            .opacity(sure || p.open ? 1 : 0.6).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 8) {
                if p.open {
                    Button(store.L("Yes", "Da")) { store.choose { $0.answer(p, true) } }.buttonStyle(.frost).accessibilityLabel(store.L("Yes, \(p.name) is my project", "Da, \(p.name) je moj projekat"))
                    Button(store.L("No", "Ne")) { store.choose { $0.answer(p, false) } }.buttonStyle(.frost).accessibilityLabel(store.L("No, \(p.name) is not my project", "Ne, \(p.name) nije moj projekat"))
                } else if p.answer == false {
                    Button(store.L("Add it back", "Vrati ga")) { store.choose { $0.answer(p, true) } }.buttonStyle(.link2)
                } else {
                    Button(store.L("Remove", "Ukloni")) { store.choose { $0.answer(p, false) } }.buttonStyle(.link2).padding(.trailing, book.ready && book.mine.count > 1 ? 6 : 0).help(store.L("Take it off your list. You can add it back.", "Skini ga sa svoje liste. Možeš da ga vratiš."))
                    if book.ready, book.mine.count > 1 {
                        Toggle(p.name, isOn: Binding(get: { on }, set: { _ in store.choose { $0.toggle(p) } })).labelsHidden().toggleStyle(Switch()).disabled(alone).help(alone ? store.L("One project always stays on", "Jedan projekat uvek ostaje uključen") : "")
                    }
                }
            }.fixedSize()
        }
        .padding(.vertical, 14)
    }

    /// Whose it is stands beside the name, as a fact. The buttons on the right only say what a click does.
    @ViewBuilder private var state: some View {
        if p.open { word(store.L("Is this your project?", "Da li je ovo tvoj projekat?"), C.amber) }
        else if p.answer == false { word(store.L("Not yours", "Nije tvoj"), C.mist) }
        else { HStack(spacing: 5) { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).accessibilityHidden(true); Text(store.L("Yours", "Tvoj")).font(F.head(14, .semibold)) }.foregroundStyle(C.mint).fixedSize() }
    }
    private func word(_ t: String, _ c: Color) -> some View { Text(t).font(F.head(14, .semibold)).foregroundStyle(c).fixedSize() }
}

/// "Yes, this is right". It waits until every question in the list has an answer.
struct ConfirmProjects: View {
    var title: String, then: () -> Void = {}
    @Environment(Store.self) private var store
    var body: some View {
        let book = store.projects, ok = store.projectSearch == nil && !book.mine.isEmpty && !book.open
        Button(title) { store.confirmProjects(); then() }.buttonStyle(GlassButton(look: .ice, height: 50, side: 26)).disabled(!ok)
            .help(book.open ? store.L("Answer the open question in the list first", "Prvo odgovori na otvoreno pitanje u listi") : "")
    }
}

// MARK: the tab in the settings

extension SettingsPage {
    @ViewBuilder var projectsTab: some View {
        let book = store.projects
        group(store.L("My active projects", "Moji aktivni projekti"), 0.1, extra: {
            if book.chosen != nil { Button(store.L("Show all", "Prikaži sve")) { store.choose { $0.chosen = nil } }.buttonStyle(.link2) } else if let w = book.who, !w.isEmpty { Text(w).font(F.text(14)).foregroundStyle(C.mist) }
        }) {
            ProjectList()
            if !book.found.isEmpty, book.confirmed == nil {
                line
                HStack(spacing: 16) {
                    ConfirmProjects(title: store.L("Yes, this is right", "Da, ovo je tačno"))
                    Text(store.L("The switcher works after you confirm the list.", "Prekidač radi kad potvrdiš listu.")).font(F.text(14)).foregroundStyle(C.mist)
                    Spacer(minLength: 0)
                }.padding(.vertical, 16)
            }
        }
    }

    @ViewBuilder var projectsSide: some View {
        let book = store.projects
        group(store.L("How this works", "Kako ovo radi"), 0.18) {
            VStack(alignment: .leading, spacing: 10) {
                Text(store.L("A project is a client or a product. Modules, features and tickets are work inside it.", "Projekat je klijent ili proizvod. Moduli, funkcije i tiketi su posao unutar njega."))
                Text(store.L("The real name comes first and the code name stands in brackets. Some projects have only one of the two.", "Pravo ime stoji prvo, a kodno u zagradi. Neki projekti imaju samo jedno od ta dva."))
                Text(store.L("Meetings, people who are away and things that belong to no project always stay visible.", "Sastanci, odsutni ljudi i stvari koje ne pripadaju nijednom projektu uvek ostaju vidljivi."))
            }.font(F.text(15)).foregroundStyle(C.mist).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 12)
            if !book.found.isEmpty {
                line
                row(store.L("Do you work on something else now?", "Radiš na drugom projektu?"), book.at.map { store.L("Last search: ", "Poslednja pretraga: ") + $0.formatted(.dateTime.day().month(.abbreviated).hour().minute().locale(Locale(identifier: store.sr ? "sr-Latn" : "en_GB"))) }) {
                    Button(store.L("Search again", "Potraži ponovo")) { store.findProjects() }.buttonStyle(.frost).disabled(store.projectSearch != nil)
                }
            }
        }
    }
}
