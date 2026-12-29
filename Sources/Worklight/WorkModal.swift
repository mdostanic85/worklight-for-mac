import SwiftUI

/// The button on a card, a proposal or a note. It starts the work, and later it opens its window again.
struct WorkButton: View {
    var id: String, title: String, delay = 0.3
    @Environment(Store.self) private var store
    var body: some View {
        let j = store.works[id]
        Button { store.work(on: id) } label: {
            HStack(spacing: 8) {
                if j?.ask != nil { Image(systemName: "questionmark.circle.fill"); Text(store.L("Answer Claude", "Odgovori Claude-u")) }
                else if j?.task?.running == true { ProgressView().controlSize(.small).environment(\.colorScheme, .light); Text(store.L("Claude is working", "Claude radi")) }
                else if j != nil { Image(systemName: "text.document"); Text(store.L("See what Claude did", "Vidi šta je Claude uradio")) }
                else { Image(systemName: "play.fill"); Text(title) }
            }
        }
        .buttonStyle(.ice).appear(.pop, delay)
    }
}

/// The work on one task: what Claude does, its questions with ready answers, and the result. Closing it does not stop the work.
struct WorkModal: View {
    var job: Job
    @Environment(Store.self) private var store
    @State private var more = ""
    /// The question that waits while the person looks at the work.
    @State private var peek: String?
    /// the person scrolled up to read, so new lines do not pull the text away.
    @State private var held = false
    @FocusState private var typing: Bool

    var body: some View {
        // While Claude asks, only the question is on the screen. "See the work" shows this window, and "Answer" goes back.
        if let k = job.ask?.key, peek != k { AskModal(job: job, work: { withAnimation(.smooth(duration: 0.2)) { peek = k } }, close: close) } else if let t = job.task {
            GeometryReader { g in
                Modal(title: t.title, width: 820, height: min(880, g.size.height - 112), works: t.running && job.ask == nil, close: close) {
                    TimelineView(.periodic(from: .now, by: 1)) { now in
                        let s = status(t)
                        HStack(spacing: 8) { Text(s.0).foregroundStyle(s.1); Text(time(t, now.date)).foregroundStyle(C.mist).monospacedDigit() }.font(F.head(15)).contentTransition(.identity)
                    }
                } content: {
                    VStack(spacing: 0) { feed(t); others }.frame(maxHeight: .infinity)
                } foot: { foot(t) }
            }
        }
    }

    private func status(_ t: TaskWork) -> (String, Color) {
        switch t.state {
        case .running: job.ask != nil ? (store.L("Claude waits for your answer", "Claude čeka tvoj odgovor"), C.amber) : (t.act.map { store.sr ? $0.sr : $0.en } ?? store.L("Claude is thinking", "Claude razmišlja"), C.sky)
        case .stopped: (store.L("Stopped", "Zaustavljeno"), C.mist)
        case .failed(let p): (p.title, C.coral)
        case .finished(let r): r.done ? (store.L("Finished", "Završeno"), C.mint) : (store.L("Claude finished its part", "Claude je završio svoj deo"), C.amber)
        }
    }
    private func time(_ t: TaskWork, _ now: Date) -> String { let s = max(0, Int((t.ended ?? now).timeIntervalSince(job.started))); return "\(s / 60):" + String(format: "%02d", s % 60) }

    // MARK: middle

    private func feed(_ t: TaskWork) -> some View {
        ScrollViewReader { r in
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if t.beats.isEmpty, t.running { HStack(spacing: 12) { Spinner(size: 18); Text(store.L("Opening the task", "Otvaram task")).font(F.text(16)).foregroundStyle(C.mist) } }
                    ForEach(t.beats) { b in BeatView(beat: b, last: b.id == t.beats.last?.id && t.running).transition(.opacity) }
                    end(t).id("end")
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 34).padding(.top, 8).padding(.bottom, 26)
            }
            .scrollIndicators(.never).scrollBounceBehavior(.basedOnSize).fadeTop(8).clipped()
            .onScrollPhaseChange { _, phase, c in
                if phase == .interacting { held = true }
                else if phase == .idle { held = c.geometry.contentOffset.y + c.geometry.containerSize.height < c.geometry.contentSize.height - 60 && held }
            }
            .onAppear { follow(r, t) }
            .onChange(of: t.beats.last?.acts.count) { if !held { follow(r, t) } }
            .onChange(of: t.beats.count) { if !held { follow(r, t) } }
            .onChange(of: job.ask.map { $0.request + "\($0.index)" }) { held = false; follow(r, t) }
            .onChange(of: t.running) { held = false; follow(r, t) }
        }
    }

    private func follow(_ r: ScrollViewProxy, _ t: TaskWork) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { withAnimation(.smooth(duration: 0.245)) { r.scrollTo("end", anchor: t.running ? .bottom : .top) } }
    }

    @ViewBuilder private func end(_ t: TaskWork) -> some View {
        switch t.state {
        case .running: Color.clear.frame(height: 1)
        case .stopped: Alert(color: C.sky, icon: "stop.circle", title: store.L("You stopped the work", "Rad je zaustavljen"), text: store.L("What was already done stays. You can go on from here.", "Ono što je već urađeno ostaje. Možeš da nastaviš odavde.")) { EmptyView() }
        case .failed(let p): Alert(color: C.coral, icon: "exclamationmark.triangle", title: p.title, text: p.text) { EmptyView() }
        case .finished(let r): ResultView(job: job, result: r, message: message(r)).appear(.grow)
        }
    }

    /// Something else waits too. It says so here and opens only with a click.
    @ViewBuilder private var others: some View {
        let l = store.otherQuestions(job), chat = store.chat.permission
        if let first = l.first {
            other(l.count > 1 ? store.L("\(l.count) other questions wait", "Čekaju još pitanja: \(l.count)") : store.L("Another question waits: \(first.task?.title ?? store.L("Sync", "Sinhronizacija"))", "Čeka još jedno pitanje: \(first.task?.title ?? store.L("Sync", "Sinhronizacija"))")) { store.openQuestion(first) }
        } else if let chat { other(store.L("The chat waits for your permission", "Chat čeka tvoju dozvolu")) { store.putAway.remove(chat.request); store.showWork(nil) } }
    }
    private func other(_ t: String, _ open: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "questionmark.circle").foregroundStyle(C.amber).accessibilityHidden(true)
            Text(t).font(F.text(14)).foregroundStyle(C.mist).lineLimit(1); Spacer(minLength: 8)
            Button(store.L("Open", "Otvori"), action: open).buttonStyle(.link2)
        }.padding(.horizontal, 34).frame(height: 44).overlay(alignment: .top) { Rectangle().fill(C.line.opacity(0.14)).frame(height: 1) }
    }

    // MARK: bottom

    @ViewBuilder private func foot(_ t: TaskWork) -> some View {
        if job.ask != nil {
            Button(store.L("Stop the work", "Zaustavi rad")) { store.stop(job) }.buttonStyle(.quiet).padding(.leading, -13)
            Spacer(minLength: 0)
            Button(store.L("Answer", "Odgovori")) { withAnimation(.smooth(duration: 0.2)) { peek = nil } }.buttonStyle(.ice)
        }
        else if t.running {
            Text(store.L("You can close this window. The work goes on.", "Možeš da zatvoriš prozor. Rad se nastavlja.")).font(F.text(14)).foregroundStyle(C.mist)
            Spacer(minLength: 12)
            Button { store.stop(job) } label: { Label(store.L("Stop the work", "Zaustavi rad"), systemImage: "stop.fill") }.buttonStyle(.frost)
        } else {
            TextField("", text: $more, prompt: nil).textFieldStyle(.plain).font(F.text(16)).focused($typing).accessibilityLabel(store.L("Write what else Claude should do", "Napiši šta još Claude treba da uradi"))
                .background(alignment: .leading) { if more.isEmpty { Text(store.L("Write what else Claude should do", "Napiši šta još Claude treba da uradi")).font(F.text(16)).foregroundStyle(Color(0xAEB8CA)).lineLimit(1).accessibilityHidden(true) } }.padding(.horizontal, 20).frame(height: 44).background(Capsule().fill(Color(0x050608, 0.4))).overlay(Capsule().strokeBorder(typing ? C.sky : C.line.opacity(0.42))).onSubmit { if !empty { send() } }
                .accessibilityLabel(store.L("What else Claude should do", "Šta još Claude treba da uradi"))
            if case .finished(let r) = t.state {
                if !empty { Button(store.L("Send", "Pošalji"), action: send).buttonStyle(.ice) }
                else if r.done || message(r)?.isSent == true { Button { store.finishWork(job) } label: { Label(job.card.flatMap(Store.source) == nil ? store.L("Mark as done", "Označi kao gotovo") : store.L("Close", "Zatvori"), systemImage: "checkmark") }.buttonStyle(.ice) }
                else { Button(store.L("Mark as done", "Označi kao gotovo")) { store.finishWork(job) }.buttonStyle(.frost) }
            } else { Button(store.L("Go on", "Nastavi"), action: send).buttonStyle(.ice) }
        }
    }

    /// The message of this result. When it is sent, nothing is left to hand over.
    private func message(_ r: TaskWork.Result) -> Outgoing? { r.message.map { store.outgoing("work:" + (job.card ?? ""), to: $0.to, url: $0.url, text: $0.text) } }
    private var empty: Bool { more.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private func send() { store.goOn(job, more); more = "" }
    private func close() { store.showWork(nil) }
}

/// One sentence from Claude with the actions under it, or one answer from the person.
struct BeatView: View {
    var beat: TaskWork.Beat, last: Bool
    @Environment(Store.self) private var store
    @State private var open = false

    var body: some View {
        switch beat.kind {
        case .you(let q, let a):
            VStack(alignment: .leading, spacing: 4) {
                if let q { Text(Rich.links(q)).font(F.text(14)).foregroundStyle(C.mist) }
                Text(Rich.links(a)).font(F.head(16)).foregroundStyle(C.ink)
            }
            .textSelection(.enabled).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 20).padding(.vertical, 13).frame(maxWidth: .infinity, alignment: .leading).glass(24, .control)
            .accessibilityElement(children: .combine)
        case .claude(let t):
            VStack(alignment: .leading, spacing: 10) {
                if let t { Text(Rich.chat(t)).font(F.text(17)).foregroundStyle(C.ink).textSelection(.enabled).fixedSize(horizontal: false, vertical: true) }
                if !beat.acts.isEmpty {
                    if last || open || beat.acts.count == 1 { ForEach(last && !open ? Array(beat.acts.suffix(6)) : beat.acts) { line($0) } }
                    if beat.acts.count > (last ? 6 : 1) {
                        Button { withAnimation(.morph) { open.toggle() } } label: {
                            HStack(spacing: 7) { Text(open ? store.L("Show less", "Prikaži manje") : store.L("Show all \(beat.acts.count) actions", "Prikaži sve radnje: \(beat.acts.count)")); Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold)).rotationEffect(.degrees(open ? 180 : 0)) }.font(F.text(14)).foregroundStyle(C.mist)
                        }.buttonStyle(Bare())
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func line(_ a: TaskWork.Act) -> some View {
        HStack(spacing: 11) {
            // An action that did not work is normal: Claude tries another way. So it is quiet, not an alarm.
            if a.mark == .failed { Image(systemName: "minus.circle").font(.system(size: 15)).foregroundStyle(C.mist).frame(width: 18, height: 18).accessibilityLabel(store.L("Did not work", "Nije uspelo")) } else { Mark(mark: a.mark, size: 18) }
            Text(store.sr ? a.sr : a.en).font(F.text(15)).foregroundStyle(a.mark == .reading ? C.ink : C.mist).lineLimit(2)
        }
        .transition(.opacity)
    }
}

struct ResultView: View {
    var job: Job, result: TaskWork.Result, message: Outgoing? = nil
    @Environment(Store.self) private var store
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text(store.L("What was done", "Šta je urađeno")).font(F.head(15, .semibold)).foregroundStyle(result.done ? C.mint : C.amber)
                Text(Rich.chat(result.summary)).font(F.text(17)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }
            if !result.changes.isEmpty || result.preview != nil { ChangesView(job: job, result: result) }
            let links = result.links.filter { l in !result.changes.contains { $0.url == l.url } }
            if !links.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(links.enumerated()), id: \.offset) { _, l in
                        Button { store.open(l.url) } label: { HStack(spacing: 6) { Text(l.label).multilineTextAlignment(.leading); Image(systemName: "arrow.up.right").font(.system(size: 11, weight: .semibold)) }.font(F.head(16)).foregroundStyle(C.ice) }.buttonStyle(Bare())
                    }
                }
            }
            if let o = message { DraftView(o: o).padding(20).frame(maxWidth: .infinity, alignment: .leading).glass(26, .control) }
        }
        .padding(24).frame(maxWidth: .infinity, alignment: .leading).glass(32, .well)
    }
}

/// One line that says what Claude does now, for the places outside the window.
struct Doing: View {
    var task: TaskWork
    @Environment(Store.self) private var store
    var body: some View { HStack(spacing: 10) { Spinner(size: 16); Text(task.act.map { store.sr ? $0.sr : $0.en } ?? store.L("Claude is thinking", "Claude razmišlja")).font(F.text(14)).foregroundStyle(C.mist).lineLimit(1) } }
}
