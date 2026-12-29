import SwiftUI

// Check if one card is done. the person may have worked on it since the last sync, so Claude looks at its sources again, and only at this card.

extension Store {
    func checking(_ id: String) -> Job? { jobs.first { $0.kind == .check(id) } }

    func check(_ id: String, proposal: Bool) {
        guard checking(id) == nil, works[id]?.task?.running != true else { return }
        let folder = Config.folder, raw = rawCard(id, folder.appendingPathComponent("data.js")) ?? ""
        let steps = en?.card(id)?.list ?? en?.strategy?.items?.items.first { $0.id == id }?.steps ?? []
        let job = Job(.check(id), lines: Self.checkLines(raw))
        job.mark("card", .reading)
        withAnimation(.smooth(duration: 0.231)) { problem = nil }
        let since = (local.lastSync ?? Date()).formatted(date: .long, time: .shortened)
        launch(job, prompt: Prompts.check(id: id, proposal: proposal, since: since, open: stepNotes(id, steps, proposal: proposal, done: "Steps that \(Config.me) already ticked"), folder: folder), schema: Prompts.checkSchema)
    }

    /// The card, the sources that its links name, and the decision. With Discord among them, the app makes sure that Claude really opens it.
    nonisolated static func checkLines(_ raw: String) -> [Job.Line] {
        let used = Set(raw.matches(of: #/https?:\/\/[^\s"\\]+/#).compactMap { Source.of(url: String($0.output)) })
        return [.init(id: "card", title: "Opening its sources", titleSr: "Otvaram izvore", mark: .waiting)]
            + Source.allCases.filter(used.contains).map { .init(id: $0.rawValue, title: $0.rawValue, titleSr: $0.rawValue, mark: .waiting) }
            + [.init(id: "decide", title: "Deciding if it is done", titleSr: "Odlučujem da li je gotovo", mark: .waiting)]
    }

    /// The result stands on the card. Only the person marks it as done.
    func checked(_ job: Job, _ id: String, _ outcome: ClaudeRun.Outcome) {
        end(job)
        switch outcome {
        case .stopped: break
        case .failed(let why): RunLog.add(job, "failed", ["why": why]); show(why, job)
        case .done(let o, _):
            RunLog.add(job, "result", o)
            guard let c = Self.checkResult(o, later: local.checks[id]?.later) else { return show("The check gave no clear answer. Try it again.", job) }
            withAnimation(.morph) { local.checks[id] = c; light += 1 }
            local.save()
            let words = c.looksDone ? L("Claude found proof that it is done", "Claude je našao dokaz da je gotovo") : L("Checked just now: not done yet", "Upravo provereno: još nije gotovo")
            say(words); notify(words, title(of: id) ?? "", question: false)
        }
    }

    /// A card that was moved to another day stays there after a check.
    nonisolated static func checkResult(_ o: [String: Any], later: String?) -> LocalState.Check? {
        guard let done = o["done"] as? Bool, let short = o["short"] as? String, !short.isEmpty else { return nil }
        return .init(short: short, shortSr: o["short_sr"] as? String, note: o["note"] as? String, at: Date(), looksDone: done, later: later)
    }
}

/// Stands beside "Work on this". A second click stops the check.
struct CheckButton: View {
    var id: String, proposal = false
    @Environment(Store.self) private var store
    var body: some View {
        let job = store.checking(id), what = proposal ? store.L("proposal", "predlog") : store.L("ticket", "tiket")
        Button { if let job { store.stop(job) } else { store.check(id, proposal: proposal) } } label: {
            HStack(spacing: 8) {
                if job != nil { Spinner(size: 15); Text(store.L("Checking", "Proveravam")) } else { Text(store.L("Check if done", "Proveri da li je gotovo")) }
            }
        }
        .buttonStyle(.frost).disabled(store.works[id]?.task?.running == true).appear(.pop, 0.38)
        .help(job != nil ? store.L("Claude is looking at the sources. Click to stop.", "Claude gleda izvore. Klikni da zaustaviš.")
            : store.L("Worked on this since the last sync? Claude checks the latest updates for this \(what) only.", "Radiš na ovome od poslednje sinhronizacije? Claude proverava samo najnovije izmene za ovaj \(what)."))
    }
}

/// What the last check found, with "Mark as done" when there is proof.
struct CheckResult: View {
    var id: String, finish: () -> Void
    @Environment(Store.self) private var store
    var body: some View {
        if let c = store.local.checks[id] {
            Alert(kind: c.looksDone ? .success : .warning, title: c.looksDone ? store.L("Claude found proof that this is done", "Claude je našao dokaz da je gotovo") : store.L("Claude checked: not done yet", "Claude proverio: još nije gotovo"), text: store.sr ? c.shortSr ?? c.short : c.short, help: c.note) {
                if c.looksDone { Button(store.L("Mark as done", "Označi kao gotovo"), action: finish).buttonStyle(.link2) }
            }
        }
    }
}
