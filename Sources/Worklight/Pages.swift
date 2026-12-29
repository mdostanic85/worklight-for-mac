import SwiftUI

// MARK: strategy

struct StrategyPage: View {
    var view: Store.ProposalView
    @Environment(Store.self) private var store
    var body: some View {
        Bento(items: store.proposals(view), open: store.proposal(in: view)?.id, none: store.nothing ?? store.L("Nothing is here yet.", "Još nema ništa ovde.")) { p in TileText(title: p.title, foot: StatusMenu.name(store.status(p), store)) } choose: { p in withAnimation(.morph) { store.openProposal = p.id; store.light += 1 } } big: { ProposalView(p: $0) }
    }
}

struct StatusMenu: View {
    var p: Proposal
    @Environment(Store.self) private var store
    static func name(_ s: String, _ store: Store) -> String { ["proposed": store.L("Proposed", "Predloženo"), "progress": store.L("In progress", "U toku"), "accepted": store.L("Accepted", "Prihvaćeno"), "done": store.L("Finished", "Završeno"), "declined": store.L("Declined", "Odbijeno")][s] ?? s }
    var body: some View {
        Dropdown(title: store.L("Status", "Status"), items: ["proposed", "progress", "accepted", "done", "declined"].map { .init(id: $0, label: Self.name($0, store)) }, chosen: store.status(p), look: .quiet, side: 13) { store.setStatus(p, $0) }
    }
}

struct ProposalView: View {
    var p: Proposal
    @Environment(Store.self) private var store
    static let layers = ["Observed behaviour", "Domain", "User needs", "Product strategy", "Conceptual model", "Interaction flow", "Surface"]

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 6) {
                ForEach(Array(Self.layers.enumerated()), id: \.offset) { i, l in
                    let on = p.layers?.contains(l) == true
                    VStack(alignment: .leading, spacing: 7) {
                        Capsule().fill(on ? AnyShapeStyle(C.lilac) : AnyShapeStyle(.white.opacity(0.1))).frame(height: 6)
                        Text(on ? l : " ").font(F.text(12)).foregroundStyle(C.ink).lineLimit(1).minimumScaleFactor(0.8)
                    }.frame(maxWidth: .infinity, alignment: .leading).appear(.row, 0.08 + Double(i) * 0.04).help(l).accessibilityElement().accessibilityLabel(l).accessibilityValue(on ? store.L("used here", "koristi se ovde") : "")
                }
            }
            Gutter { Image(systemName: "lightbulb").font(.system(size: 19)).foregroundStyle(C.lilac).padding(.top, 7) } content: {
                HStack(alignment: .top, spacing: 20) { Words(text: p.title, size: Words.fit(p.title), delay: 0.12).frame(maxWidth: .infinity, alignment: .leading); StatusMenu(p: p).padding(.trailing, -13) }
            }
            if let c = p.callout { Gutter { Description(strong: c.title + (c.title.hasSuffix(".") ? "" : "."), text: c.text ?? "", explain: p.explain == nil ? nil : explain) }.padding(.top, -6) }
            if store.status(p) != "done", store.local.checks[p.id] != nil { Gutter { CheckResult(id: p.id) { store.setStatus(p, "done") } } }
            Gutter {
                // One under the other, with a thin line between them: what is true, why now, what to propose.
                let parts = [(store.L("What the sources show", "Šta pokazuju izvori"), p.insight), (store.L("Why now", "Zašto baš sada"), p.why), (store.L("What you can propose", "Šta možeš da predložiš"), p.propose)].compactMap { t, x in x.map { (title: t, text: $0) } }
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(Array(parts.enumerated()), id: \.offset) { i, x in
                        if i > 0 { Rectangle().fill(C.line.opacity(0.12)).frame(height: 1).accessibilityHidden(true) }
                        Told(title: x.title, text: x.text, quiet: true, tint: C.lilac)
                    }
                }.padding(.vertical, 4)
            }.appear(.row, 0.15)
            if let s = p.steps, !s.isEmpty { StepList(id: p.id, steps: s, proposal: true) }
            Spacer(minLength: 0).padding(.top, -20)
            Gutter {
                HStack(spacing: 8) {
                    WorkButton(id: p.id, title: store.L("Work on this", "Radi na ovome"))
                    if store.status(p) != "done" { CheckButton(id: p.id, proposal: true) }
                    if p.explain != nil, p.callout == nil { Button(store.L("Explain", "Objasni"), action: explain).buttonStyle(.quiet) }
                }
            }
        }
    }

    private func explain() { store.explain(p.title, p.explain, p.verified.map { (store.L("How it was checked", "Kako je provereno"), $0) }) }
}

// MARK: context

struct ContextPage: View {
    var tab: Store.NoteTab
    @Environment(Store.self) private var store
    var body: some View {
        Bento(items: store.notes(tab), open: store.note(in: tab)?.id, none: store.nothing ?? store.L("Nothing is open here.", "Ovde nema otvorenih stvari.")) { tile($0) } choose: { n in withAnimation(.morph) { store.openNote = n.id; store.light += 1 } } big: { NoteView(n: $0) }
    }
    private func tile(_ n: Note) -> TileText {
        guard store.isFinished(n.id) else { 
            // Most are short dates. A longer one would be cut in a badge, so it stays a line of text.
            let when = n.when ?? "", short = !when.isEmpty && when.count <= 24
            return TileText(title: n.title, text: n.you ?? n.what ?? "", foot: short ? "" : when, badge: short ? when : nil)
        }
        return TileText(title: n.title, foot: store.L("Finished", "Završeno"), color: C.mint, done: true, undo: store.ownFinished.contains(n.id) ? { withAnimation(.morph) { store.undo(n.id) } } : nil)
    }
}

struct NoteView: View {
    var n: Note
    @Environment(Store.self) private var store
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Words(text: n.title, size: Words.fit(n.title), delay: 0.1)
            if let w = n.what { Gutter { Description(text: w) }.padding(.top, -6) }
            // Everything is on the card: what it means, the background, and how it looks. Nothing waits behind a button.
            WithPictures(pictures: n.visuals ?? []) {
                VStack(alignment: .leading, spacing: 18) {
                    if let y = n.you { Gutter { Told(title: store.L("What it means for you", "Šta to znači za tebe"), text: y) }.appear(.row, 0.15) }
                    if let m = n.more { Gutter { Told(title: store.L("Background", "Pozadina"), text: m, quiet: true) }.appear(.row, 0.22) }
                }
            }
            Spacer(minLength: 0).padding(.top, -20)
            Gutter {
                HStack(spacing: 8) {
                    WorkButton(id: n.id, title: store.L("Work on this", "Radi na ovome"), delay: 0.24)
                    Button(store.L("Mark as done", "Označi kao gotovo")) { withAnimation(.morph) { store.finish(n.id) } }.buttonStyle(.frost).appear(.pop, 0.32)
                }
            }
        }
        .environment(\.hasGutter, false)
    }
}

/// A small title and the text that belongs to it.
struct Told: View {
    /// Quiet is for what supports the main thing.
    var title: String, text: String, quiet = false
    /// The colour of the small title, when it is not the usual one.
    var tint: Color? = nil
    var body: some View { VStack(alignment: .leading, spacing: 5) { Text(title).font(F.head(15, .semibold)).foregroundStyle(tint ?? (quiet ? C.mist : C.lilac)); Text(Rich.links(text)).font(F.text(quiet ? 15 : 16)).foregroundStyle(quiet ? C.mist : C.ink).textSelection(.enabled).fixedSize(horizontal: false, vertical: true) }.frame(maxWidth: .infinity, alignment: .leading) }
}

// MARK: daily

struct DailyPage: View {
    @Environment(Store.self) private var store
    @Environment(\.measures) private var m
    var body: some View {
        if let d = store.brief?.daily, let text = store.dailyText {
            VStack(alignment: .leading, spacing: 28) {
                HStack { if let m = d.meeting { Text(m).font(F.head(14, .semibold)) }; Spacer(); Text(seconds(text)).font(F.text(14)).foregroundStyle(C.mist) }
                VStack(alignment: .leading, spacing: 22) { ForEach(Array(text.components(separatedBy: "\n\n").enumerated()), id: \.offset) { i, p in Text(p).font(F.head(22, .regular)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).appear(.row, 0.2 + Double(i) * 0.12) } }
                Spacer(minLength: 0).padding(.top, -28)
                Button { store.copy(text); store.say(store.L("Copied", "Kopirano")) } label: { Label(store.L("Copy text", "Kopiraj tekst"), systemImage: "doc.on.doc") }.buttonStyle(.ice).appear(.pop, 0.5)
            }
            .padding(.horizontal, m.pad).padding(.vertical, m.rise).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).glass(36, dark: true).appear(.grow, 0.05)
        } else { Empty(text: store.brief?.daily != nil ? store.nothing ?? "" : store.L("No text for the daily yet.", "Još nema teksta za daily.")) }
    }
    private func seconds(_ t: String) -> String { let s = Int((Double(t.split(whereSeparator: \.isWhitespace).count) / 2.5 / 5).rounded()) * 5; return store.L("About \(s) seconds", "Oko \(s) sekundi") }
}
