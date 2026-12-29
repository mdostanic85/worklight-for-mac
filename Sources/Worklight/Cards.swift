import SwiftUI

// MARK: today

struct TodayPage: View {
    @Environment(Store.self) private var store
    /// The tiles show what is still to do. What is finished has its own tab.
    @State private var finished = false
    var body: some View {
        let cards = store.cards(week: store.week), open = store.shownCard, done = finished || open == nil
        if !store.loading {
            Bento(items: cards.filter { $0.id == open?.id || store.isFinished($0.id) == done }, open: open?.id, none: cards.isEmpty ? store.nothing ?? store.L("Nothing here today.", "Danas nema ništa ovde.") : store.L("Everything here is finished.", "Ovde je sve završeno."), middle: cards.count > 1 ? AnyView(tabs(cards, open, done)) : nil) { tile($0) } choose: { c in withAnimation(.morph) { store.openCard = c.id; store.light += 1 } } big: { TaskCard(card: $0, main: $0.id == store.openCards(week: false, all: true).first?.id) }
        }
    }

    /// The open card stands above, so it is not counted here.
    private func tabs(_ cards: [Card], _ open: Card?, _ done: Bool) -> some View {
        let ready = cards.filter { store.isFinished($0.id) }.count, left = cards.count - ready - (open == nil ? 0 : 1)
        return VStack(alignment: .leading, spacing: 10) {
            Segments(items: [(false, store.week ? store.L("Also this week", "Još ove nedelje") : store.L("Also today", "Još za danas"), "\(left)"), (true, store.L("Finished", "Završeno"), "\(ready)")],
                     selection: Binding(get: { done }, set: { v in withAnimation(.morph) { finished = v } }))
            if done ? ready == 0 : left == 0 { Text(done ? store.L("Nothing is finished yet.", "Još ništa nije završeno.") : store.L("Nothing else is left.", "Nema drugih zadataka.")).font(F.text(15)).foregroundStyle(C.mist).padding(.leading, 18) }
        }
        .frame(maxWidth: .infinity, alignment: .leading).appear(.row, 0.4)
    }

    private func tile(_ c: Card) -> TileText {
        var t = TileText(title: c.title, foot: c.when ?? c.reason)
        let job = store.works[c.id].flatMap { $0.task?.running == true ? $0 : nil }
        if store.isFinished(c.id) {
            let last = store.finished.first { $0.task == c.id }
            t.done = true; t.color = C.mint
            // The proof is often only in English. Then a Serbian page says when it was finished, and the proof stays in the record.
            let proof = store.sr ? last?.note_sr ?? (last?.note?.isEmpty == false && last?.by != "you" ? "Završeno \(last?.day.split(separator: "-").reversed().prefix(2).joined(separator: ". ") ?? ""). Dokaz je u izvorima." : nil) : last?.note
            t.foot = proof.flatMap { $0.isEmpty ? nil : $0 } ?? (last?.by == "you" ? store.L("Marked by you", "Ti si označio") : store.L("Checked by Claude", "Claude proverio"))
            if store.ownFinished.contains(c.id) { t.undo = { withAnimation(.morph) { store.undo(c.id) } } }
        }
        else if job?.ask != nil { t.foot = store.L("Claude needs your answer", "Claude čeka tvoj odgovor"); t.color = C.amber }
        else if job != nil { t.foot = store.L("Claude is working on this", "Claude radi na ovome"); t.color = C.sky }
        else if let day = store.local.checks[c.id]?.later { t.foot = store.L("Moved to \(day)", "Pomereno za \(day)"); t.color = C.sky }
        return t
    }
}

struct Empty: View { var text: String; var body: some View { Text(text).font(F.head(17)).foregroundStyle(C.mist).frame(maxWidth: .infinity, minHeight: 90).glass(36).appear(.grow) } }

/// The open card: what it is, why, what to look out for, the steps, and what you can do.
struct TaskCard: View {
    var card: Card, main: Bool
    @Environment(Store.self) private var store
    @State private var ticking = false
    /// "Remove" asks if it is sure. That needs room, so the button to change the task goes away for that moment.
    @State private var removing = false

    var body: some View {
        let title = card.title
        VStack(alignment: .leading, spacing: 20) {
            Gutter {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) { head; Spacer(minLength: 8); names }
                    VStack(alignment: .leading, spacing: 10) { HStack(spacing: 12) { head }; HStack(spacing: 14) { names } }
                    VStack(alignment: .leading, spacing: 10) { HStack(alignment: .firstTextBaseline, spacing: 12) { head }; VStack(alignment: .leading, spacing: 6) { names } }
                }.frame(minHeight: 28)
            }
            Gutter {
                Button { ticking = true; DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { store.finish(card.id); ticking = false } } label: { Tick(on: ticking) }.buttonStyle(Bare()).padding(.top, 4)
                    .accessibilityLabel(store.L("Mark as done: ", "Označi kao gotovo: ") + title)
            } content: { Words(text: title, size: Words.fit(title), delay: store.light == 0 ? 0.7 : 0.1) }
            if !card.reason.isEmpty { Gutter { Description(text: card.reason, explain: card.explain == nil ? nil : explain) }.padding(.top, -6) }
            alert
            if !card.list.isEmpty { WithPictures(pictures: card.visuals ?? [], least: store.openSteps == card.id ? 440 : 300) { StepList(id: card.id, steps: card.list) } }
            else if let v = card.visuals, !v.isEmpty { Gutter { Pictures(list: v) } }
            Spacer(minLength: 0).padding(.top, -20)
            // One main button, one quieter one that checks. What takes the task away stands alone at the other end.
            Gutter {
                HStack(spacing: 10) {
                    WorkButton(id: card.id, title: store.L("Work on this ticket", "Radi na ovom tasku"))
                    CheckButton(id: card.id)
                    if !removing { ChangeButton(card: card) }
                    if card.explain != nil, card.reason.isEmpty { Button(store.L("Explain", "Objasni"), action: explain).buttonStyle(.quiet) }
                    Spacer(minLength: 8)
                    // Whole, or only its first words, or nothing: never cut in the middle. "Explain" says the same.
                    if let b = card.basis, b.type == "mentioned" { ViewThatFits(in: .horizontal) { Text(basis(b)).fixedSize(); Text(store.L("Not assigned", "Nije dodeljeno")).fixedSize(); Color.clear.frame(width: 0, height: 1) }.font(F.text(14)).foregroundStyle(C.amber).help(b.note ?? "") }
                    if store.isOwn(card.id) { RemoveButton(id: card.id, sure: $removing).appear(.pop, 0.46) }
                }
            }
        }
    }

    private func explain() { store.explain(card.title, card.explain, card.deliverable.map { (store.L("What you hand over", "Isporuka"), "\($0.type). \($0.what)") }, card.basis.map { (store.L("Where it comes from", "Odakle je ovo"), basis($0) + ".") }) }

    /// Which card this is and when, and next to it the people whose names are not in the title.
    @ViewBuilder private var head: some View {
        if main { Tag(text: store.L("Main task", "Glavni zadatak"), fill: C.lilac) }
        let due = Due.line(tag: card.tag, when: card.when, sr: store.sr)
        if !due.label.isEmpty || !due.rest.isEmpty { Text(due.text).font(F.text(14)).foregroundStyle(C.mist) }
    }
    private var names: some View { ForEach((card.people ?? []).filter { !card.title.contains($0) }.prefix(3), id: \.self) { Person(name: $0) } }

    private func basis(_ b: Card.Basis) -> String { (b.type == "mentioned" ? store.L("Not assigned", "Nije dodeljeno") : store.L("Assigned to you", "Dodeljeno tebi")) + (b.ref.map { ", " + $0 } ?? "") }

    /// Claude's last check, or the note that came with the card.
    @ViewBuilder private var alert: some View {
        if let c = store.local.checks[card.id], let day = c.later, !c.looksDone {
            Gutter { Alert(kind: .info, title: store.L("Moved to \(day)", "Pomereno za \(day)"), text: store.sr ? c.shortSr ?? c.short : c.short, help: c.note) }
        } else if store.local.checks[card.id] != nil {
            Gutter { CheckResult(id: card.id) { store.finish(card.id, by: "check", note: store.local.checks[card.id]?.note ?? "") } }
        } else if let c = card.confirm { Gutter { Alert(kind: c.kind == "wait" ? .info : .warning, title: c.title, text: c.text ?? "") } }
    }
}

/// Opens the chat, which asks what to change: in the Jira ticket of the card, or in the card itself when it has none.
struct ChangeButton: View {
    var card: Card
    @Environment(Store.self) private var store
    var body: some View {
        let ticket = card.ticket, busy = store.chat.working
        Button { store.change(card) } label: { Text(ticket != nil ? store.L("Change the ticket", "Izmeni tiket") : store.L("Change the task", "Izmeni task")) }
            .buttonStyle(.quiet).disabled(busy).appear(.pop, 0.42)
            .help(busy ? store.L("Claude is still answering in the chat. Wait for the end of the answer.", "Claude još odgovara u chatu. Sačekaj kraj odgovora.")
                : ticket.map { store.L("Say in the chat what to change in \($0). You check it before it goes to Jira.", "Napiši u chatu šta da se izmeni u \($0). Proveravaš pre nego što ode u Jiru.") } ?? store.L("Say in the chat what to change in this task", "Napiši u chatu šta da se izmeni u ovom tasku"))
    }
}

extension Card {
    /// The Jira ticket that the card is about. One that only stands in a step or a source does not count.
    var ticket: String? { Record.refs(in: [basis?.ref, title, link.flatMap { $0.url.hasPrefix(Config.jira) ? $0.url : nil }]).first }
}

extension Store {
    func change(_ c: Card) {
        chat.change(c.id, asking: c.ticket.map { L("What do you want to change in \($0)? If you mean only the task here in Worklight, say so.", "Šta želiš da izmeniš u tiketu \($0)? Ako misliš samo na task ovde u Worklightu, napiši i to.") }
            ?? L("What do you want to change in the task \"\(c.title)\"?", "Šta želiš da izmeniš u tasku \"\(c.title)\"?"))
    }

    /// What Claude gets together with the answer: the question, the ticket and the whole card in both languages.
    func changeBlock(_ id: String, asked: String) -> String? {
        let file = Config.folder.appendingPathComponent("data.js")
        guard let c = en?.card(id), let raw = rawCard(id, file) else { return nil }
        return """
        <change>
        The app asked: \(asked)
        Jira ticket: \(c.ticket ?? "none")
        The card "\(id)" in Worklight, under \(en?.week?.items.contains { $0.id == id } == true ? "week" : "today"):
        \(raw)
        The same card in Serbian:
        \(rawCard(id, file, sr: true) ?? raw)
        </change>
        """
    }
}

/// Takes a task away that was made in the chat. The question stands in the same place, so no window opens for it.
struct RemoveButton: View {
    var id: String
    @Binding var sure: Bool
    @Environment(Store.self) private var store
    var body: some View {
        HStack(spacing: 8) {
            if sure {
                Button(store.L("Keep it", "Ostavi")) { withAnimation(.smooth(duration: 0.14)) { sure = false } }.buttonStyle(.quiet).keyboardShortcut(.cancelAction)
                Button { withAnimation(.morph) { store.removeTask(id) } } label: { Label(store.L("Remove the task", "Ukloni task"), systemImage: "trash") }.buttonStyle(GlassButton(look: .dangerOn))
            } else {
                Button { withAnimation(.smooth(duration: 0.14)) { sure = true } } label: { Label(store.L("Remove", "Ukloni"), systemImage: "trash") }.buttonStyle(.danger).help(store.L("You made this task in the chat", "Ovaj task je napravljen u chatu"))
            }
        }
    }
}

/// When a card is due, as one sentence: "Deadline is today at 15:00". Only the first words have a colour.
struct Due: Equatable {
    var label: String, rest: String
    var text: AttributedString { var a = AttributedString(label); a.foregroundColor = C.amber; return a + AttributedString(rest) }

    /// Words that can follow "is" and then get a small letter. English days and months keep their capital.
    private static let joins: Set<String> = ["today", "tomorrow", "before", "by", "on", "at", "in", "about", "around", "until", "after", "early", "late", "this", "next", "end",
                                             "danas", "sutra", "prekosutra", "pre", "do", "u", "oko", "posle", "nakon", "početkom", "početak", "krajem", "kraj", "sledeće", "ove", "ponedeljak", "utorak", "sreda", "četvrtak", "petak", "subota", "nedelja", "januar", "februar", "mart", "april", "maj", "jun", "jul", "avgust", "septembar", "oktobar", "novembar", "decembar"]

    /// Only the tags that say something special get a label. "Your plan" and "To do" are true for almost every card.
    static func line(tag: String?, when: String?, sr: Bool) -> Due {
        let w = when ?? "", due = tag == "Deadline"
        let label = due ? (sr ? "Rok" : "Deadline") : tag == "Blocks dev" ? (sr ? "Blokira razvoj" : "Blocks dev") : ""
        guard !label.isEmpty, !w.isEmpty else { return .init(label: label, rest: w) }
        let first = String(w.prefix { $0.isLetter }), small = joins.contains(first.lowercased()) && !(!sr && ["April", "May"].contains(first))
        let rest = small ? first.lowercased() + w.dropFirst(first.count) : w
        guard due else { return .init(label: label, rest: ", " + rest) }
        // A text that cannot follow "is", like "Promised on 24 Dec", stands after a colon.
        let joined = small || w.first?.isNumber == true || (!sr && ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday", "January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"].contains(first))
        return .init(label: label, rest: joined ? (sr ? " je " : " is ") + rest : ": " + w)
    }
}

struct StepDot: View {
    var n: Int, text = "", on: Bool, tap: () -> Void
    @Environment(Store.self) private var store
    var body: some View {
        Button(action: tap) {
            ZStack {
                Circle().fill(on ? C.mint : .clear); Circle().strokeBorder(on ? C.mint : C.line.opacity(0.42), lineWidth: 1.5)
                if on { Image(systemName: "checkmark").font(.system(size: 11, weight: .heavy)).foregroundStyle(C.dark).transition(.scale(scale: 0.1).combined(with: .opacity)) }
            }
            .frame(width: 24, height: 24).animation(.pop, value: on).frame(width: 36, height: 36).contentShape(Rectangle())
        }
        .buttonStyle(Bare()).accessibilityLabel(store.L("Step \(n): ", "Korak \(n): ") + text).accessibilityValue(on ? store.L("done", "završeno") : "")
    }
}

/// One message in four kinds, like the Alert in Ant Design: one line when it is short, a title with text under it when it is long.
struct Alert<Action: View>: View {
    enum Kind { case info, success, warning, error }
    var kind: Kind, title: String, text = "", help: String? = nil
    var close: (() -> Void)? = nil
    @ViewBuilder var action: Action
    @Environment(Store.self) private var store

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous), long = title.count + text.count > 130
        HStack(alignment: long ? .top : .center, spacing: long ? 14 : 12) {
            Image(systemName: icon).font(.system(size: 18)).symbolRenderingMode(.palette).foregroundStyle(C.dark, color).padding(.top, long ? 2 : 0).accessibilityHidden(true)
            Group {
                if long { VStack(alignment: .leading, spacing: 4) { Text(title).font(F.head(16, .semibold)); if !text.isEmpty { words } } }
                else { Trail(space: 10) { Text(title).font(F.head(16, .semibold)); if !text.isEmpty { words } } }
            }
            .textSelection(.enabled).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 14) { action }.fixedSize()
            if let close { Button(action: close) { Image(systemName: "xmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(C.mist).frame(width: 28, height: 28).contentShape(Rectangle()) }.buttonStyle(Bare()).accessibilityLabel(store.L("Close this message", "Zatvori poruku")) }
        }
        .padding(.horizontal, 20).padding(.vertical, long ? 18 : 12).frame(minHeight: 50).fixedSize(horizontal: false, vertical: true) // never lower than its text
        .background(shape.fill(color.opacity(0.08))).overlay(shape.strokeBorder(color.opacity(0.3)))
        .help(help ?? "").accessibilityElement(children: .contain)
    }
    private var words: some View { Text(Rich.links(text)).font(F.text(15)).foregroundStyle(C.soft) }
    private var icon: String { switch kind { case .info: "info.circle.fill"; case .success: "checkmark.circle.fill"; case .warning: "exclamationmark.circle.fill"; case .error: "xmark.circle.fill" } }
    private var color: Color { switch kind { case .info: C.sky; case .success: C.mint; case .warning: C.amber; case .error: C.coral } }
}
extension Alert where Action == EmptyView { init(kind: Kind, title: String, text: String = "", help: String? = nil, close: (() -> Void)? = nil) { self.init(kind: kind, title: title, text: text, help: help, close: close) { EmptyView() } } }
extension Alert {
    /// The older way to make one, by colour. The window with Claude's work uses it.
    init(color: Color, icon: String, title: String, text: String, help: String? = nil, @ViewBuilder action: () -> Action) { self.init(kind: color == C.sky ? .info : color == C.mint ? .success : color == C.coral ? .error : .warning, title: title, text: text, help: help, action: action) }
}

// MARK: progress and questions

extension Job.Ask {
    /// What goes back to Claude: the written text, or else the chosen answers.
    func answer(_ pick: Set<String>, _ own: String) -> String { let t = own.trimmingCharacters(in: .whitespacesAndNewlines); return t.isEmpty ? current.options.map(\.label).filter(pick.contains).joined(separator: ", ") : t }
}

/// What a question is about, the ready answers, and a field for an own answer.
struct AskBody: View {
    var a: Job.Ask
    @Binding var pick: Set<String>
    @Binding var own: String
    /// The text that would go out. The person can change it before the approval.
    var edit: Binding<String>? = nil
    var send: () -> Void
    @Environment(Store.self) private var store
    @FocusState private var typing: Bool

    var body: some View {
        let q = a.current
        VStack(alignment: .leading, spacing: 0) {
            if let f = q.finding { Text(Rich.links(f)).font(F.text(15)).foregroundStyle(C.mist).fixedSize(horizontal: false, vertical: true).padding(.top, 4) }
            if a.permission {
                VStack(alignment: .leading, spacing: 8) {
                    Text(a.answers["what"] ?? "").font(F.text(16)).foregroundStyle(C.ink).textSelection(.enabled)
                    if let edit {
                        TextBox(text: edit, name: store.L("The text. You can change it.", "Tekst. Možeš da ga izmeniš."), focus: $typing)
                    }
                    if let d = a.answers["details"], !d.isEmpty { Details(text: d, whole: a.answers["leaves"] != nil) }
                    if let u = a.answers["place"] { Place(url: u) }
                }
                .padding(14).frame(maxWidth: .infinity, alignment: .leading).glass(18, .control).padding(.top, 10)
            }
        }
    }
}

/// The head of a question: what kind it is and which one of how many.
struct AskHead: View {
    /// Inside the window of a task the line under the title already says that Claude waits.
    var a: Job.Ask, inside = false
    @Environment(Store.self) private var store
    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: a.permission ? "hand.raised" : "questionmark.circle"); Text(a.permission ? store.L("Claude asks for permission", "Claude traži dozvolu") : inside ? store.L("Question", "Pitanje") : store.L("Claude needs your answer", "Claude čeka tvoj odgovor"))
            if a.questions.count > 1 { Text("\(a.index + 1) / \(a.questions.count)").foregroundStyle(C.mist) }
        }.font(F.head(15, .semibold)).foregroundStyle(C.amber)
    }
}

/// The answers of a question that belong to a job. The choice and the text live in the job.
struct AskFields: View {
    var job: Job
    @Environment(Store.self) private var store
    private func bind<T>(_ key: WritableKeyPath<Job.Ask, T>, _ empty: T) -> Binding<T> { Binding(get: { job.ask?[keyPath: key] ?? empty }, set: { if !job.asks.isEmpty { job.asks[0][keyPath: key] = $0 } }) }
    var body: some View {
        if let a = job.ask {
            AskBody(a: a, pick: bind(\.pick, []), own: bind(\.own, ""), edit: a.edit == nil ? nil : Binding(get: { job.ask?.edit ?? "" }, set: { if !job.asks.isEmpty { job.asks[0].edit = $0 } }), send: { store.reply(job) }).id(a.key)
        }
    }
}

/// The buttons of a question. For a permission one click is the answer. Return does nothing there, so nothing is allowed by accident.
struct AskButtons: View {
    var job: Job
    @Environment(Store.self) private var store
    var body: some View {
        if let a = job.ask {
            Button(store.L("Stop the work", "Zaustavi rad")) { store.stop(job) }.buttonStyle(.quiet).padding(.leading, -13)
            Spacer(minLength: 0)
            if a.permission {
                ForEach(Array(a.current.options.enumerated().reversed()), id: \.element.id) { i, o in Button(o.label) { store.answer(job, o.label) }.buttonStyle(i == 0 ? .ice : .frost).help(o.detail).disabled(i == 0 && a.edit?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true) }
            } else {
                Button(store.L("Send answer", "Pošalji odgovor")) { store.reply(job) }.buttonStyle(.ice).disabled(a.reply.isEmpty).keyboardShortcut(.defaultAction)
            }
        }
    }
}

/// Every question and every approval stands alone in its own window. What Claude did before is one click away and never around the question.
/// Closing it without an answer only puts it away: the card opens it again.
struct AskModal: View {
    var job: Job
    /// Shows the work behind the question. A sync has no window for that.
    var work: (() -> Void)? = nil
    var close: () -> Void
    @Environment(Store.self) private var store
    var body: some View {
        if let a = job.ask {
            if a.permission {
                GeometryReader { g in
                    Modal(title: a.current.headline, width: a.current.options.count > 2 ? 800 : 660, dim: work == nil ? 0.45 : 0.56, holds: true, close: close) { AskHead(a: a) } content: {
                        ScrollView { AskFields(job: job).padding(.horizontal, 34).padding(.bottom, 26) }
                            .scrollIndicators(.never).scrollBounceBehavior(.basedOnSize).frame(maxHeight: max(200, g.size.height - 340)).fixedSize(horizontal: false, vertical: true)
                    } foot: { AskButtons(job: job) }
                }
            } else { QuestionModal(job: job, a: a, work: work, close: close).id(a.key) }
        }
    }
}

/// One question: the question, at most two lines of what is behind it, the answers and one button. The recommended answer is chosen already, so often one click is enough.
struct QuestionModal: View {
    var job: Job, a: Job.Ask, work: (() -> Void)?, close: () -> Void
    @Environment(Store.self) private var store
    @State private var other = false
    @State private var all = false
    @FocusState private var typing: Bool

    /// "Option A (recommended)" is "Option A" with a mark. The answer that goes back to Claude keeps its words.
    static func parts(_ label: String) -> (text: String, best: Bool) {
        let t = label.replacing(#/\s*\((?i)(?:recommended|preporuka|preporučeno)\)\s*$/#, with: "")
        return (t, t != label)
    }
    private func set(_ change: (inout Job.Ask) -> Void) { if !job.asks.isEmpty, job.asks[0].key == a.key { change(&job.asks[0]) } }

    var body: some View {
        let q = a.current, pick = job.ask?.pick ?? [], long = (q.finding?.count ?? 0) > 150
        GeometryReader { g in
            Modal(title: q.headline, width: 620, dim: 0.6, holds: true, close: close) {
                if let f = q.finding {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(Rich.links(f)).font(F.text(15)).foregroundStyle(C.mist).lineLimit(all || !long ? nil : 2).fixedSize(horizontal: false, vertical: true)
                        if long { Button(all ? store.L("Less", "Manje") : store.L("More", "Više")) { withAnimation(.morph) { all.toggle() } }.buttonStyle(.link2) }
                    }.padding(.top, 3)
                }
            } content: {
                ScrollView {
                    VStack(spacing: 10) {
                        ForEach(q.options) { o in
                            row(Self.parts(o.label).text, o.detail, on: pick.contains(o.label), best: Self.parts(o.label).best, many: q.many) {
                                set { x in if q.many { x.pick.formSymmetricDifference([o.label]) } else { x.pick = [o.label] }; if !q.many { x.own = "" } }
                                if !q.many { other = false }
                            }
                        }
                        row(store.L("Something else", "Nešto drugo"), other ? "" : store.L("Write your own answer", "Napiši svoj odgovor"), on: other, best: false, many: q.many) {
                            other = q.many ? !other : true; set { x in if !q.many { x.pick = [] }; if !other { x.own = "" } }; typing = other
                        }
                        if other {
                            TextField("", text: Binding(get: { job.ask?.own ?? "" }, set: { t in set { $0.own = t } }), axis: .vertical).lineLimit(1...4).textFieldStyle(.plain).font(F.text(16)).focused($typing).padding(.horizontal, 20).padding(.vertical, 13)
                                .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color(0x050608, 0.4))).overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(typing ? C.sky : C.line.opacity(0.42)))
                                .accessibilityLabel(store.L("Your own answer", "Tvoj odgovor")).transition(.opacity)
                        }
                    }.padding(.horizontal, 34).padding(.top, 8).padding(.bottom, 28)
                }
                .scrollIndicators(.never).scrollBounceBehavior(.basedOnSize).frame(maxHeight: max(220, g.size.height - 330)).fixedSize(horizontal: false, vertical: true)
            } foot: {
                if let work { Button(store.L("See the work", "Vidi rad"), action: work).buttonStyle(.quiet).padding(.leading, -13) }
                Spacer(minLength: 0)
                if a.questions.count > 1 { Text(store.L("\(a.index + 1) of \(a.questions.count)", "\(a.index + 1) od \(a.questions.count)")).font(F.text(15)).foregroundStyle(C.mist).padding(.trailing, 6) }
                Button(a.index + 1 < a.questions.count ? store.L("Next", "Dalje") : store.L("Continue", "Nastavi")) { store.reply(job) }.buttonStyle(.ice).disabled((job.ask?.reply ?? "").isEmpty).keyboardShortcut(.defaultAction)
            }
        }
        .onAppear {
            if !(job.ask?.own ?? "").isEmpty { other = true }
            else if !q.many, pick.isEmpty, let best = q.options.first(where: { Self.parts($0.label).best }) { set { $0.pick = [best.label] } }
        }
    }

    private func row(_ title: String, _ detail: String, on: Bool, best: Bool, many: Bool, _ act: @escaping () -> Void) -> some View {
        Button { withAnimation(.pop) { act() } } label: {
            HStack(spacing: 16) {
                if many { Tick(on: on, size: 22) } else { Circle().strokeBorder(on ? C.lilac : C.line.opacity(0.5), lineWidth: on ? 7 : 1.5).frame(width: 22, height: 22) }
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(title).font(F.head(17, .semibold)).foregroundStyle(C.ink).multilineTextAlignment(.leading)
                        if best { Text(store.L("Recommended", "Preporuka")).font(F.head(13, .semibold)).foregroundStyle(C.lilac) }
                    }
                    if !detail.isEmpty { Text(detail).font(F.text(14)).foregroundStyle(C.mist).multilineTextAlignment(.leading) }
                }.fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 20).padding(.vertical, 14).frame(minHeight: 64)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color(0xC8D7FF, on ? 0.13 : 0.05)))
            .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        }.buttonStyle(Bare()).accessibilityAddTraits(on ? .isSelected : [])
    }
}

extension Store {
    func reply(_ job: Job) { guard let t = job.ask?.reply, !t.isEmpty else { return }; answer(job, t) }
    /// Shows a question again that was closed: in the window of its task, or in its own.
    func openQuestion(_ job: Job) { if job.task != nil { showWork(job) } else { if let k = job.ask?.key { putAway.remove(k) }; showWork(nil) } }
    /// The questions that wait outside of the window of this task.
    func otherQuestions(_ job: Job) -> [Job] { questions.filter { $0.id != job.id } }
}

/// A question that has no window of its own. There is never more than one, and it never lies over the window of a task: there a line says that something else waits.
struct Asking: View {
    @Environment(Store.self) private var store
    var body: some View {
        if store.openWork == nil {
            if let j = store.questions.first(where: { $0.task == nil && !store.putAway.contains($0.ask?.key ?? "") }) { AskModal(job: j, close: { withAnimation(.smooth(duration: 0.119)) { if let k = j.ask?.key { store.putAway.insert(k) } } }).id(j.id).transition(.opacity) }
            else if let p = store.chat.permission, !store.putAway.contains(p.request) { ChatPermission(p: p).transition(.opacity) }
        }
    }
}

/// The chat wants to change or send something.
struct ChatPermission: View {
    var p: Chat.Permission
    @Environment(Store.self) private var store
    var body: some View {
        GeometryReader { g in
            Modal(title: p.leaves ? store.L("Check it before it goes out", "Proveri pre nego što ode") : store.L("May Claude do this?", "Sme li Claude ovo da uradi?"), width: 660, holds: true, close: { withAnimation(.smooth(duration: 0.119)) { _ = store.putAway.insert(p.request) } }) {
                HStack(spacing: 9) { Image(systemName: "hand.raised"); Text(store.L("Claude asks for permission in the chat", "Claude traži dozvolu u razgovoru")) }.font(F.head(15, .semibold)).foregroundStyle(C.amber)
            } content: {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        if !p.why.isEmpty { Text(Rich.chat(p.why)).font(F.text(16)).foregroundStyle(C.ink).textSelection(.enabled).fixedSize(horizontal: false, vertical: true).padding(.bottom, 6) }
                        Text(p.what).font(F.text(16)).foregroundStyle(p.why.isEmpty ? C.ink : C.mist).textSelection(.enabled)
                        if !p.details.isEmpty { AskBody.Details(text: p.details, whole: p.leaves) }
                        if let u = p.place { AskBody.Place(url: u) }
                    }.padding(16).frame(maxWidth: .infinity, alignment: .leading).glass(18, .control).padding(.horizontal, 34).padding(.bottom, 26)
                }.scrollIndicators(.never).scrollBounceBehavior(.basedOnSize).frame(maxHeight: max(200, g.size.height - 340)).fixedSize(horizontal: false, vertical: true)
            } foot: {
                Spacer(minLength: 0)
                Button(p.leaves ? store.L("Keep it as a draft", "Ostavi kao draft") : store.L("Do not allow", "Ne dozvoli")) { store.chat.decide(false) }.buttonStyle(.frost)
                Button(p.leaves ? store.L("Approve", "Odobri") : store.L("Allow once", "Dozvoli jednom")) { store.chat.decide(true) }.buttonStyle(.ice)
            }
        }
    }
}

extension AskBody {
    /// Opens the place where it would go.
    struct Place: View {
        var url: String
        @Environment(Store.self) private var store
        var body: some View { Button { store.open(url) } label: { HStack(spacing: 5) { Text(store.L("Open where it goes", "Otvori gde ide")); Image(systemName: "arrow.up.right").font(.system(size: 11, weight: .semibold)) } }.buttonStyle(.link2).help(url).padding(.top, 4) }
    }

    /// What Claude would write or send. A long text shows its start, and the rest with a click.
    struct Details: View {
        var text: String
        /// Something that goes to other people is always shown whole.
        var whole = false
        @State private var open = false
        @Environment(Store.self) private var store
        var body: some View {
            let long = !whole && (text.count > 700 || text.components(separatedBy: "\n").count > 12)
            Text(text).font(.system(size: 13, design: .monospaced)).foregroundStyle(C.mist).textSelection(.enabled).lineLimit(long && !open ? 10 : nil).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            if long { Button { withAnimation(.morph) { open.toggle() } } label: { Text(open ? store.L("Show less", "Prikaži manje") : store.L("Show everything", "Prikaži sve")).font(F.head(14, .semibold)).foregroundStyle(C.ice) }.buttonStyle(Bare()) }
        }
    }
}

// MARK: text with ticket links

enum Rich {
    /// An answer in the chat: bold and links from Claude, tickets that open, and line breaks as they are.
    static func chat(_ s: String) -> AttributedString {
        let tidy = s.replacing(#/(?m)^[ \t]*[-*] /#, with: "•  ").replacing(#/(?m)^#+ /#, with: "")
        var a = (try? AttributedString(markdown: tidy, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(tidy)
        for r in a.runs where r.link != nil { a[r.range].underlineStyle = .single; a[r.range].foregroundColor = C.ice }
        let plain = String(a.characters)
        for m in plain.matches(of: #/\b[A-Z]{2,8}-\d+\b/#) {
            let lo = a.index(a.startIndex, offsetByCharacters: plain.distance(from: plain.startIndex, to: m.range.lowerBound)), hi = a.index(lo, offsetByCharacters: m.output.count)
            if a[lo..<hi].link == nil { a[lo..<hi].link = URL(string: Config.jira + m.output); a[lo..<hi].foregroundColor = C.ice; a[lo..<hi].underlineStyle = .single }
        }
        return a
    }
    static func links(_ s: String) -> AttributedString {
        var a = AttributedString(s)
        for m in s.matches(of: #/\b[A-Z]{2,8}-\d+\b/#) {
            guard let lo = AttributedString.Index(m.range.lowerBound, within: a), let hi = AttributedString.Index(m.range.upperBound, within: a) else { continue }
            a[lo..<hi].link = URL(string: Config.jira + m.output); a[lo..<hi].foregroundColor = C.ice; a[lo..<hi].underlineStyle = .single
        }
        return a
    }
    static func label(_ url: String, _ tool: String?) -> String {
        if let k = url.firstMatch(of: #/browse/([A-Z]+-\d+)/#) { return String(k.output.1) }
        if url.contains("figma.com") { return "Figma" }; if url.contains("claude.ai") { return "Claude" }; if url.contains("workers.dev") { return "Prototype" }; if url.contains("staging.example.com") { return "Staging" }
        return Source.of(url: url)?.rawValue ?? tool?.capitalized ?? "Open"
    }
}
