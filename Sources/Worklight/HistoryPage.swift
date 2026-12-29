import SwiftUI

/// One earlier day: its tasks, with one of them open. The days stand on the right.
struct HistoryPage: View {
    var day: String?
    @Environment(Store.self) private var store
    var body: some View {
        if let day {
            let all = store.pastTasks(day), open = all.first { $0.id == store.pastCard } ?? all.first
            Bento(items: all, open: open?.id, none: store.L("Nothing is saved for this day.", "Za ovaj dan ništa nije sačuvano.")) { tile($0, day) } choose: { t in withAnimation(.morph) { store.pastCard = t.id; store.light += 1 } } big: { PastCard(t: $0, day: day) }
        } else if store.pastReady {
            Empty(text: store.L("There are no earlier days yet. Tomorrow you will find today here.", "Još nema ranijih dana. Sutra ćeš ovde naći današnji."))
        }
    }

    private func tile(_ t: PastTask, _ day: String) -> TileText {
        var x = TileText(title: t.title); x.opens = true
        let n = t.steps.filter { $0 }.count, steps = t.steps.isEmpty ? "" : store.L("\(n) of \(t.steps.count) steps done", "Završeni koraci: \(n) od \(t.steps.count)")
        switch t.state {
        case .finished(let d): x.done = true; x.color = C.mint; x.foot = d == day ? store.L("Finished that day", "Završeno tog dana") : store.finishedOn(d)
        case .open: x.foot = [steps, store.L("still open", "još otvoreno")].filter { !$0.isEmpty }.joined(separator: ", "); if steps.isEmpty { x.foot = store.L("Still open", "Još otvoreno") }
        case .lost: x.color = C.amber; x.foot = store.L("Check this one", "Proveri ovo")
        }
        return x
    }
}

extension Store {
    func finishedOn(_ d: String) -> String { L("Finished on \(History.short(d, sr: false))", "Završeno \(History.short(d, sr: true))") }
}

/// An old task: what became of it, what was done, and where to look. Nothing here changes the old brief.
struct PastCard: View {
    var t: PastTask, day: String
    @Environment(Store.self) private var store
    @State private var ticking = false

    var body: some View {
        let done = if case .finished = t.state { true } else { false }
        VStack(alignment: .leading, spacing: 20) {
            Gutter {
                Group { if done || ticking { Mark(mark: .done, size: 28) } else {
                    Button { ticking = true; DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { store.finish(t.id); ticking = false } } label: { Tick(on: false) }.buttonStyle(Bare())
                        .accessibilityLabel(store.L("Mark as done: ", "Označi kao gotovo: ") + t.title)
                } }.padding(.top, 4)
            } content: { Words(text: t.title, size: Words.fit(t.title), delay: 0.1) }
            if let s = t.card?.reason ?? t.note?.what, !s.isEmpty { Gutter { Description(text: s) }.padding(.top, -6) }
            Gutter { outcome }
            ForEach(Array(t.work.enumerated()), id: \.offset) { _, w in Gutter { claude(w) } }
            if let c = t.card, c.list.isEmpty, let v = c.visuals, !v.isEmpty { Gutter { Pictures(list: v) } }
            if let c = t.card, !c.list.isEmpty { WithPictures(pictures: c.visuals ?? []) { StepList(id: c.id, steps: c.list, past: t.steps, gone: t.gone) } }
            if let y = t.note?.you { Gutter { Told(title: store.L("What it meant for you", "Šta je to značilo za tebe"), text: y) } }
            if let c = t.card?.confirm { Gutter { Told(title: store.L("What was open that day", "Šta je tog dana bilo otvoreno"), text: c.title + (c.text.map { ". " + $0 } ?? ""), quiet: true) } }
            if !links.isEmpty { Gutter { VStack(alignment: .leading, spacing: 4) {
                Text(store.L("Where to check it", "Gde to možeš da proveriš")).font(F.head(15, .semibold)).foregroundStyle(C.mist)
                ForEach(links, id: \.self) { OpenLink(label: $0.label, url: $0.url) }
            } } }
            Spacer(minLength: 0).padding(.top, -20)
            Gutter { HStack(spacing: 8) { buttons } }
        }
    }

    /// What became of the task since that day.
    @ViewBuilder private var outcome: some View {
        switch t.state {
        case .finished(let d):
            let note = store.sr ? t.record?.note_sr ?? t.record?.note : t.record?.note
            Alert(kind: .success, title: d == day ? store.L("Finished that day", "Završeno tog dana") : store.finishedOn(d),
                  text: note.flatMap { $0.isEmpty ? nil : $0 } ?? (t.record?.by == "you" ? store.L("You marked it as done. No other proof is saved.", "Ti si označio da je gotovo. Drugi dokaz nije sačuvan.") : store.L("Claude found it in your sources.", "Claude je to našao u tvojim izvorima.")))
        case .open(let home):
            Alert(kind: .info, title: store.L("Still open", "Još otvoreno"), text: home == .today ? store.L("It is in today's brief, under Today.", "U današnjem je briefu, pod Danas.") : home == .week ? store.L("It is in today's brief, under Week.", "U današnjem je briefu, pod Nedelja.") : store.L("It is in today's brief, under Context.", "U današnjem je briefu, pod Kontekst."))
        case .lost:
            Alert(kind: .warning, title: store.L("Check this one", "Proveri ovo"), text: store.L("Nobody marked it as finished, and it is not in today's brief any more.", "Niko nije označio da je gotovo, a nema ga više ni u današnjem briefu."))
        }
    }

    private func claude(_ w: LocalState.Work) -> some View {
        Layer {
            Text(store.L("What Claude did", "Šta je Claude uradio")).font(F.head(18, .semibold)).foregroundStyle(C.ink)
            Text(Rich.chat(w.summary)).font(F.text(16)).foregroundStyle(C.ink).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            ForEach(w.links, id: \.self) { OpenLink(label: $0.label, url: $0.url) }
        }
    }

    /// The sources that no step already opens, or the tickets of a task without a saved card.
    private var links: [Link] {
        /// Two addresses of one ticket, like the ticket and a comment on it, are the same place.
        func place(_ u: String) -> String { u.contains("/browse/") ? String(u.prefix { $0 != "?" }) : u }
        let used = Set(((t.card?.list ?? []).compactMap(\.url) + t.work.flatMap(\.links).map(\.url)).map(place))
        var all = t.card?.sources ?? []
        if let l = t.card?.link ?? t.note?.link { all.append(l) }
        if all.isEmpty { all = (t.record?.refs ?? []).map { Link(label: store.opens($0), url: Config.jira + $0) } }
        var seen = used
        return all.filter { seen.insert(place($0.url)).inserted }.prefix(4).map { $0 }
    }

    @ViewBuilder private var buttons: some View {
        let ask = Button { store.check(t) } label: { Label(store.L("Check with Claude", "Proveri sa Claude-om"), systemImage: "checkmark.bubble") }.disabled(store.chat.working)
            .help(store.L("Claude looks in your sources and answers in the chat", "Claude gleda u tvoje izvore i odgovara u chatu"))
        switch t.state {
        case .open:
            Button(store.L("Open it as it is now", "Otvori kako je sada")) { store.openNow(t) }.buttonStyle(.ice).appear(.pop, 0.3)
            ask.buttonStyle(.quiet).appear(.pop, 0.38)
        case .lost:
            ask.buttonStyle(.ice).appear(.pop, 0.3)
            Button(store.L("Mark as done", "Označi kao gotovo")) { store.finish(t.id) }.buttonStyle(.quiet).appear(.pop, 0.38)
        case .finished:
            ask.buttonStyle(.frost).appear(.pop, 0.3)
            if store.ownFinished.contains(t.id) { Button(store.L("Undo", "Vrati")) { store.undo(t.id) }.buttonStyle(.quiet).help(store.L("It is not finished after all", "Ipak nije završeno")).appear(.pop, 0.38) }
        }
        if let c = t.card, c.explain != nil { Button(store.L("Explain", "Objasni")) { store.explain(t.title, c.explain, c.deliverable.map { (store.L("What you hand over", "Isporuka"), "\($0.type). \($0.what)") }) }.buttonStyle(.quiet).appear(.pop, 0.46) }
    }
}

/// The right column of the history: all the days, and what else belongs to the open one.
struct HistorySide: View {
    var day: String?
    @Environment(Store.self) private var store
    @Environment(\.measures) private var m
    var body: some View {
        let days = store.pastDays
        if !days.isEmpty { Panel(title: store.L("Days", "Dani"), delay: 0.3, grow: true) { VStack(spacing: 4) { ForEach(days, id: \.self) { row($0) } }.padding(.horizontal, -16).padding(.vertical, -6) } }
        if let day {
            let made = store.pastResults(day)
            if !made.isEmpty { Panel(title: store.L("Also made that day", "Napravljeno i ovo"), delay: 0.4, shut: m.tight) { SourceList(rows: made.map { .init(label: $0.label, url: $0.url, note: $0.note) }) } }
        }
    }

    private func row(_ iso: String) -> some View {
        let all = store.pastTasks(iso), n = all.filter { $0.isFinished(on: iso) }.count, check = all.filter { $0.state == .lost }.count, on = iso == day
        let name = History.long(iso, sr: store.sr, now: store.localDay())
        return Button { withAnimation(.morph) { store.pastDay = iso; store.light += 1 } } label: {
            Hover { over in
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).font(F.head(16, on ? .semibold : .medium)).foregroundStyle(on || over ? C.ink : C.soft)
                    HStack(spacing: 12) {
                        Text(n == 0 ? store.L("Nothing finished", "Ništa nije završeno") : store.L("\(n) finished", "Završeno: \(n)")).foregroundStyle(C.mist)
                        if check > 0 { Text(store.L("\(check) to check", "Proveri: \(check)")).foregroundStyle(C.amber) }
                    }.font(F.text(13))
                }
                .multilineTextAlignment(.leading).padding(.horizontal, 16).padding(.vertical, 7).frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(C.line.opacity(on ? 0.13 : over ? 0.06 : 0))).contentShape(Rectangle())
            }
        }
        .buttonStyle(Bare()).accessibilityElement(children: .combine).accessibilityAddTraits(on ? .isSelected : [])
    }
}
