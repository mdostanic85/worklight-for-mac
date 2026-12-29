import SwiftUI

/// The shared look of a widget on the right. Quiet, so the open card stays the main thing.
/// `SideColumn` gives it its height. When the content does not fit, "Show more" opens this widget and folds the others.
struct Panel<V: View, Extra: View>: View {
    var title: String, delay = 0.2, grow = false
    /// Shows only its title until somebody opens it, so another widget keeps the room.
    var shut = false
    @ViewBuilder var extra: Extra
    @ViewBuilder var content: V
    @Environment(Store.self) private var store
    @State private var full: CGFloat = 0
    @State private var seen: CGFloat = 0

    var body: some View {
        let open = store.openWidget == title, folded = !open && (shut || store.openWidget != nil), cut = !folded && full > seen + 2
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(F.head(20)).accessibilityAddTraits(.isHeader); Spacer(minLength: 8)
                if folded { Image(systemName: "chevron.down").font(.system(size: 12, weight: .semibold)).foregroundStyle(C.mist) } else { extra }
            }
            Fold(shut: folded) {
                VStack(alignment: .leading, spacing: 18) { content }.padding(.top, 18).frame(maxWidth: .infinity, alignment: .topLeading)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { full = $0 }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { seen = $0 }
            .mask { VStack(spacing: 0) { Color.black; LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black.opacity(cut ? 0 : 1), location: 0.6)], startPoint: .top, endPoint: .bottom).frame(height: cut ? 72 : 0) }.padding(.horizontal, -32) }
            .opacity(folded ? 0 : 1).disabled(folded).accessibilityHidden(folded)
            if open { Spacer(minLength: 12); more(store.L("Show less", "Prikaži manje"), "chevron.up", nil) }
        }
        .padding(.horizontal, 32).padding(.top, 24).padding(.bottom, open ? 16 : 26).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .overlay(alignment: .bottomTrailing) { if cut, !open { more(store.L("Show more", "Prikaži više"), "chevron.down", title).padding(.horizontal, 32).padding(.bottom, 16) } }
        .overlay { if folded { Button { choose(title) } label: { Color.clear.contentShape(Rectangle()) }.buttonStyle(Still()).accessibilityLabel(store.L("Show \(title)", "Prikaži: \(title)")) } }
        .glass(32, .soft).appear(.grow, delay)
        .layoutValue(key: SideColumn.Part.self, value: .widget(grow: grow, open: open))
    }
    private func more(_ words: String, _ icon: String, _ next: String?) -> some View {
        Button { choose(next) } label: { HStack(spacing: 6) { Text(words).font(F.head(14, .semibold)); Image(systemName: icon).font(.system(size: 11, weight: .semibold)) }.foregroundStyle(C.link).frame(height: 24).contentShape(Rectangle()) }
            .buttonStyle(Bare()).frame(maxWidth: .infinity, alignment: .trailing).transition(.opacity)
    }
    private func choose(_ next: String?) { withAnimation(.morph) { store.openWidget = next } }
}
extension Panel where Extra == EmptyView { init(title: String, delay: Double = 0.2, grow: Bool = false, shut: Bool = false, @ViewBuilder content: () -> V) { self.init(title: title, delay: delay, grow: grow, shut: shut, extra: { EmptyView() }, content: content) } }

/// Shows as much of its content as there is room for, from the top. Shut, it takes no height at all.
struct Fold: Layout {
    var shut: Bool
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let z = subviews.first?.sizeThatFits(.init(width: proposal.width, height: nil)) ?? .zero
        return CGSize(width: proposal.width ?? z.width, height: shut ? 0 : min(z.height, max(0, proposal.height ?? .infinity)))
    }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) { subviews.first?.place(at: b.origin, proposal: .init(width: b.width, height: nil)) }
}

/// The right column. It shares the height of the window between the widgets, so a long one does not push the others out.
struct SideColumn: Layout {
    enum Kind: Equatable { case fixed, widget(grow: Bool, open: Bool) }
    struct Part: LayoutValueKey { static let defaultValue = Kind.fixed }
    var height: CGFloat, gap: CGFloat
    /// No widget gets smaller than this. In a very low window the column scrolls instead.
    static let least: CGFloat = 170

    /// `full` is the height each part needs for everything in it.
    static func share(_ full: [CGFloat], _ kinds: [Kind], room: CGFloat) -> [CGFloat] {
        var out = full, left = room
        let isOpen = kinds.contains { if case .widget(_, true) = $0 { true } else { false } }
        if !isOpen, full.reduce(0, +) > room {
            let free = kinds.indices.filter { kinds[$0] != .fixed }.sorted { full[$0] < full[$1] }
            for i in kinds.indices where kinds[i] == .fixed { left -= full[i] }
            // The short ones first: what they do not need goes to the longer ones.
            for (k, i) in free.enumerated() { out[i] = min(full[i], max(least, left / CGFloat(free.count - k))); left -= out[i] }
        }
        let rest = room - out.reduce(0, +)
        if rest > 0, let i = kinds.lastIndex(where: { if case .widget(let grow, let open) = $0 { isOpen ? open : grow } else { false } }) { out[i] += rest }
        return out
    }
    private func heights(_ s: Subviews, _ width: CGFloat?) -> [CGFloat] {
        Self.share(s.map { $0.sizeThatFits(.init(width: width, height: nil)).height }, s.map { $0[Part.self] }, room: height - gap * CGFloat(max(0, s.count - 1)))
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: proposal.width ?? 0, height: max(height, heights(subviews, proposal.width).reduce(0, +) + gap * CGFloat(max(0, subviews.count - 1))))
    }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = b.minY
        for (v, h) in zip(subviews, heights(subviews, b.width)) { v.place(at: CGPoint(x: b.minX, y: y), proposal: .init(width: b.width, height: h)); y += h + gap }
    }
}

/// Each widget stands only on the page where it helps.
struct Widgets: View {
    var tab: Store.NoteTab, view: Store.ProposalView
    @Environment(Store.self) private var store

    var body: some View {
        if store.reader != nil || store.banner != nil { SyncCard(job: store.reader, aside: true) }
        if store.showChanges { whatChanged }
        ForEach(store.jobs.filter { $0.card != nil && (store.page != .today || store.span == .history || $0.card != store.shownCard?.id) && (store.page != .strategy || $0.kind != .check(store.proposal(in: view)?.id ?? "")) }) { background($0) }
        if store.brief != nil {
            switch store.page {
            case .today: if store.span == .history { HistorySide(day: store.shownDay) } else if store.week { away } else { MeetingsPanel(); awayToday; waiting }
            case .strategy: if let p = store.proposal(in: view) { ProposalSide(p: p).id(p.id).transition(.opacity) }
            case .context: if let n = store.note(in: tab) { origin(n).id(n.id).transition(.opacity) }; sources
            case .daily: facts
            case .settings: EmptyView()
            }
        }
    }

    private var whatChanged: some View {
        Panel(title: store.L("What changed", "Šta je novo")) { Button(store.L("Got it", "Važi")) { withAnimation(.morph) { store.showChanges = false } }.buttonStyle(.link2) } content: {
            ForEach(Array(store.changes.enumerated()), id: \.element.id) { i, c in
                Button { if let id = c.card, store.en?.card(id) != nil { show(id) } } label: {
                    VStack(alignment: .leading, spacing: 4) { Text(store.sr ? c.titleSr : c.title).font(F.head(16)).foregroundStyle(C.ink); Text(store.sr ? c.detailSr : c.detail).font(F.text(14)).foregroundStyle(C.mist) }.multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                }.buttonStyle(Bare()).appear(.row, 0.2 + Double(i) * 0.08)
            }
        }
        .transition(.scale(scale: 0.7, anchor: .top).combined(with: .opacity))
    }

    private func background(_ j: Job) -> some View {
        Button { if j.task != nil { store.showWork(j) } else if let id = j.card { show(id) } } label: {
            VStack(alignment: .leading, spacing: 10) {
                Text(j.ask != nil ? store.L("Claude needs your answer", "Claude čeka tvoj odgovor") : store.L("Working in the background", "Radi u pozadini")).font(F.head(15, .semibold)).foregroundStyle(j.ask != nil ? C.amber : C.mist)
                Text(j.task?.title ?? j.card.flatMap(store.title(of:)) ?? "").font(F.head(16)).foregroundStyle(C.ink).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                if j.ask == nil { if let t = j.task { Doing(task: t) } else { WorkBar(value: j.progress, height: 7) } }
            }.padding(.horizontal, 32).padding(.vertical, 22).frame(maxWidth: .infinity, alignment: .leading).glass(32, .soft)
        }.buttonStyle(Bare()).transition(.scale(scale: 0.7, anchor: .top).combined(with: .opacity))
    }
    private func show(_ id: String) {
        if store.brief?.strategy?.items?.items.contains(where: { $0.id == id }) == true { return withAnimation(.morph) { store.page = .strategy; store.openProposal = id; store.light += 1 } }
        withAnimation(.morph) { store.page = .today; store.week = store.brief?.top?.items.contains { $0.id == id } != true; store.openCard = id }
    }

    private var waiting: some View {
        Panel(title: store.L("Waiting on others", "Čekaš druge"), delay: 0.5, grow: true) { Text(store.L("since", "od")).font(F.text(13)).foregroundStyle(C.mist) } content: {
            if store.waitingByPerson.isEmpty { Text(store.L("No one right now", "Trenutno nikoga")).font(F.text(15)).foregroundStyle(C.mist) }
            VStack(alignment: .leading, spacing: 18) { ForEach(Array(store.waitingByPerson.enumerated()), id: \.element.who) { i, w in WaitRow(w: w).appear(.row, 0.6 + Double(i) * 0.06) } }
        }
    }

    /// First you and the people from this week's cards, then the others.
    private var away: some View { Panel(title: teamAway, grow: true) { everyone } content: { people(store.brief?.away?.items ?? []) } }
    /// These widgets show only the people of the team, and their title says so. The button shows the whole company.
    private var teamAway: String { Config.own ? store.L("Away in the team", "Odsutni iz tima") : store.L("Away in the team", "Odsutni iz tima") }
    private var everyone: some View { Button(store.L("All away", "Svi odsutni")) { withAnimation(.smooth(duration: 0.14)) { store.showAway = true } }.buttonStyle(.link2).fixedSize().help(store.L("Everyone who is away today, with a search", "Svi koji su danas odsutni, sa pretragom")) }

    /// The same list on Today, but only with the people who are away on the day of the brief.
    private var awayToday: some View {
        Panel(title: teamAway, delay: 0.45) { everyone } content: {
            let list = store.awayToday
            if list.isEmpty { Text(store.L("No one is away", "Niko nije odsutan")).font(F.text(15)).foregroundStyle(C.mist) } else { people(list) }
        }
    }
    @ViewBuilder private func people(_ all: [Away]) -> some View {
            let near = Set(((store.brief?.top?.items ?? []) + (store.brief?.week?.items ?? [])).flatMap { $0.people ?? [] })
            let mine: (Away) -> Int = { a in let n = a.who.split(separator: " ").first.map(String.init) ?? a.who; return ["You", "Ti"].contains(a.who) ? 0 : near.contains(n) || near.contains(a.who) ? 1 : 2 }
            VStack(alignment: .leading, spacing: 13) {
                ForEach(Array(all.enumerated().sorted { (mine($0.element), $0.offset) < (mine($1.element), $1.offset) }), id: \.offset) { _, a in
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 16) { Person(name: a.who); Spacer(minLength: 0); when(a).fixedSize() }
                        VStack(alignment: .leading, spacing: 4) { Person(name: a.who); when(a).padding(.leading, 18).fixedSize(horizontal: false, vertical: true) }
                    }
                }
            }
    }
    private func when(_ a: Away) -> some View { Text(a.when).font(F.text(14)).foregroundStyle(C.mist) }

    private func origin(_ n: Note) -> some View {
        Panel(title: store.L("Where this comes from", "Odakle je ovo")) {
            VStack(alignment: .leading, spacing: 6) {
                if let w = n.who { Text(w).font(F.text(15)).foregroundStyle(C.ink) }
                if let w = n.when { Text(w).font(F.text(14)).foregroundStyle(C.mist) }
                if let l = n.link { OpenLink(label: l.label.hasPrefix("Chat with ") ? store.L("Open the chat with \(l.label.dropFirst(10))", "Otvori chat (\(l.label.dropFirst(10)))") : store.opens(l.label), url: l.url, lines: 2).padding(.top, 4) }
            }.fixedSize(horizontal: false, vertical: true)
        }
    }

    private var sources: some View {
        let list = store.brief?.sources?.items ?? [], bad = list.filter { !$0.ok }, broken = bad.contains { !store.isFixed($0.name) }
        return Panel(title: store.L("Sources read", "Pročitani izvori"), delay: 0.3, grow: true) {
            HStack(spacing: 8) { Mark(mark: broken ? .failed : .done, size: 17); Text(bad.isEmpty ? store.L("all \(list.count)", "svih \(list.count)") : store.L("\(list.count - bad.count) of \(list.count)", "\(list.count - bad.count) od \(list.count)")).font(F.text(13)).foregroundStyle(C.mist) }
        } content: {
            VStack(alignment: .leading, spacing: 16) {
                ForEach(Array(bad.enumerated()), id: \.offset) { _, s in UnreadSource(s: s) }
                LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)], alignment: .leading, spacing: 14) { ForEach(Array(list.filter(\.ok).enumerated()), id: \.offset) { _, s in
                    HStack(alignment: .top, spacing: 9) { Mark(mark: .done, size: 16).padding(.top, 1).accessibilityHidden(true); Text(s.name).font(F.text(15)).foregroundStyle(C.mist) }.help(s.note ?? "")
                } }
            }
        }
    }

    private var facts: some View {
        Panel(title: store.L("Facts behind it", "Činjenice iza toga"), grow: true) {
            SourceList(rows: (store.brief?.daily?.facts ?? []).map { .init(label: $0.label, url: $0.url) })
            if let e = store.brief?.daily?.explain { Text(e).font(F.text(14)).foregroundStyle(C.mist).fixedSize(horizontal: false, vertical: true) }
        }
    }
}

/// A source that was not read, in the same list as the others: a cross in place of the tick, the reason, and Claude Code one click away.
struct UnreadSource: View {
    var s: SourceRead
    @Environment(Store.self) private var store
    var body: some View {
        let id = Store.fixID(s.name), job = store.works[id], ok = store.isFixed(s.name), runs = job?.task?.running == true
        HStack(alignment: .top, spacing: 9) {
            Group {
                if ok { Mark(mark: .done, size: 16) } else if runs { Spinner(size: 16) }
                else { Circle().fill(C.coral).overlay(Image(systemName: "xmark").font(.system(size: 8, weight: .heavy)).foregroundStyle(C.dark)).frame(width: 16, height: 16) }
            }.padding(.top, 1).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(s.name).font(F.text(15)).foregroundStyle(ok ? C.mist : C.ink)
                Text(ok ? store.L("Fixed. The next brief reads it.", "Popravljeno. Sledeći brief ga čita.") : reason).font(F.text(13)).foregroundStyle(C.mist)
            }.fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            if !ok || runs {
                Button { store.work(on: id) } label: {
                    Text(job?.ask != nil ? store.L("Answer", "Odgovori") : runs ? store.L("Fixing", "Popravlja se") : job != nil ? store.L("See the result", "Vidi rezultat") : store.L("Fix", "Popravi")).fixedSize()
                }
                .buttonStyle(.link2).help(store.L("Claude Code finds out why and fixes it", "Claude Code nalazi uzrok i popravlja ga")).accessibilityLabel(store.L("Fix \(s.name)", "Popravi: \(s.name)"))
            }
        }
    }
    private var reason: String { let t = s.note ?? store.L("Was not read.", "Nije pročitano."); return t.prefix(1).uppercased() + t.dropFirst() }
}

/// What stands behind the open proposal: a picture, what was done, and the proof.
struct ProposalSide: View {
    var p: Proposal
    @Environment(Store.self) private var store
    var body: some View {
        let done = p.results ?? [], proof = p.evidence ?? [], pictures = Array((p.visuals ?? []).prefix(2)), last = p.verified == nil || !pictures.isEmpty
        ForEach(Array((store.openWidget == nil ? pictures : []).enumerated()), id: \.offset) { i, v in
            VStack(alignment: .leading, spacing: 4) {
            Button { withAnimation(.smooth(duration: 0.14)) { store.picture = (p.visuals ?? [], i) } } label: {
                Group {
                    if Picture.image(v.img) != nil { Color.clear.aspectRatio(16 / 9, contentMode: .fit).overlay { Thumb(v: v) }.clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous)) }
                    else { Text(v.label).font(F.text(14)).foregroundStyle(C.mist).multilineTextAlignment(.leading).padding(.horizontal, 18) }
                }
            }.buttonStyle(Bare()).help(v.label).disabled(Picture.image(v.img) == nil)
            VisualLinks(v: v).padding(.horizontal, 18).padding(.bottom, 4)
            }.frame(maxWidth: .infinity, alignment: .leading).padding(14).glass(32, .soft).appear(.grow, 0.15).accessibilityLabel(store.L("Enlarge ", "Uvećaj ") + v.label)
        }
        if !done.isEmpty || !proof.isEmpty {
            let made = store.L("Done by you", "Ti si uradio"), shown = store.L("Evidence", "Dokazi")
            Panel(title: done.isEmpty ? shown : made, grow: last) {
                if !done.isEmpty { SourceList(rows: done.map { .init(label: $0.label, url: $0.url, when: $0.when, note: $0.note) }) }
                if !done.isEmpty, !proof.isEmpty { Text(shown).font(F.head(20)).accessibilityAddTraits(.isHeader).padding(.top, 20) }
                if !proof.isEmpty { SourceList(rows: proof.map { .init(label: $0.label, url: $0.url) }) }
            }
        }
        if !last, let v = p.verified { Panel(title: store.L("How it was checked", "Kako je provereno"), delay: 0.3, grow: true) { Text(Rich.links(v)).font(F.text(15)).foregroundStyle(C.mist).textSelection(.enabled).fixedSize(horizontal: false, vertical: true) } }
    }
}

/// A list of things with a fine line between them. One look for all: the text is easy to read, the date stands under it, and a blue arrow says that it opens.
struct SourceList: View {
    struct Row { var label: String, url: String?, when: String? = nil, note: String? = nil }
    var rows: [Row]
    @Environment(Store.self) private var store
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.offset) { i, r in
                if i > 0 { Rectangle().fill(C.line.opacity(0.14)).frame(height: 1).accessibilityHidden(true) }
                Group {
                    if r.url != nil { Button { store.open(r.url) } label: { Hover { over in line(r, over) } }.buttonStyle(Bare()) } else { line(r, false) }
                }
                .help([Place(url: r.url, note: r.note).name, r.note].compactMap { $0 }.joined(separator: ", "))
            }
        }
        .padding(.vertical, -14) // the first and the last row need no air of their own
    }
    private func line(_ r: Row, _ over: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(Self.whole(r.label)).font(F.text(15)).foregroundStyle(C.ink).underline(over).accessibilityLabel(r.label)
                if let w = r.when { Text(w).font(F.text(13)).foregroundStyle(C.mist) }
            }
            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            if r.url != nil { Image(systemName: "arrow.up.right").font(.system(size: 11, weight: .bold)).foregroundStyle(over ? .white : C.link).accessibilityHidden(true) }
        }
        .padding(.vertical, 14).contentShape(Rectangle())
    }
    /// The name of a channel stays on one line: no break after its "#" or inside it.
    static func whole(_ t: String) -> String {
        t.split(separator: " ", omittingEmptySubsequences: false).map { $0.hasPrefix("#") ? $0.replacingOccurrences(of: "#", with: "#\u{2060}").replacingOccurrences(of: "-", with: "\u{2060}-\u{2060}") : String($0) }.joined(separator: " ")
    }
}

struct MeetingsPanel: View {
    @Environment(Store.self) private var store
    var body: some View {
        Panel(title: store.L("Meetings", "Sastanci"), delay: 0.4) {
            // What is still coming stands first. What is over goes to the end.
            let all = store.brief?.meetings?.items ?? [], list = all.filter { !past($0) } + all.filter(past), next = list.firstIndex { !past($0) }
            VStack(alignment: .leading, spacing: 16) {
                ForEach(Array(list.enumerated()), id: \.offset) { i, m in
                    HStack(alignment: .firstTextBaseline, spacing: 16) {
                        Text(m.time + (m.end.map { "–" + $0 } ?? "")).font(F.text(14)).monospacedDigit().foregroundStyle(i == next ? C.sky : C.mist).frame(width: 92, alignment: .leading)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(m.title).font(F.head(16)).foregroundStyle(C.ink)
                            if m.noReply?.isEmpty != false, !past(m), let n = m.note { Text(n).font(F.text(14)).foregroundStyle(C.mist) }
                        }.fixedSize(horizontal: false, vertical: true)
                    }
                    .opacity(past(m) ? 0.6 : 1).modifier(ShowsGuests(m: m)).accessibilityElement(children: .combine).appear(.row, 0.5 + Double(i) * 0.08)
                }
            }
            if list.isEmpty { Text(store.L("No meetings", "Nema sastanaka")).font(F.text(15)).foregroundStyle(C.mist) }
        }
    }
    private func past(_ m: Meeting) -> Bool { guard !store.isOld, let e = m.end else { return store.isOld }; let f = DateFormatter(); f.dateFormat = "HH:mm"; return e < f.string(from: Date()) }
}

/// Who comes to a meeting, one under the other. It shows while the pointer is over the meeting. A click does the same.
struct GuestTip: Equatable { var meeting: Meeting, place: CGRect }

struct ShowsGuests: ViewModifier {
    var m: Meeting
    @Environment(Store.self) private var store
    @State private var place = CGRect.zero
    func body(content: Content) -> some View {
        if let g = m.guests, !g.isEmpty {
            content.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { place = $0 }
                .onHover { over in withAnimation(.smooth(duration: 0.112)) { if over { store.tip = .init(meeting: m, place: place) } else if store.tip?.meeting == m { store.tip = nil } } }
                .onTapGesture { withAnimation(.smooth(duration: 0.112)) { store.tip = store.tip?.meeting == m ? nil : .init(meeting: m, place: place) } }
                .onDisappear { if store.tip?.meeting == m { store.tip = nil } }
                .accessibilityHint(GuestList.groups(g, store).map { $0.title + ": " + $0.names.joined(separator: ", ") }.joined(separator: ". "))
        } else { content }
    }
}

struct GuestList: View {
    var tip: GuestTip
    @Environment(Store.self) private var store
    static func groups(_ g: [Meeting.Guest], _ s: Store) -> [(title: String, names: [String], on: Bool)] {
        // Somebody who accepted long ago can be away today. The away list knows it better than the calendar answer.
        let away = Set(s.awayToday.map(\.who)), g = g.map { x in away.contains(x.who) && x.status != "no" ? Meeting.Guest(who: x.who, status: "away") : x }
        let all: [(String, String, Bool)] = [("yes", s.L("Coming", "Dolaze"), true), ("maybe", s.L("Maybe", "Možda"), true), ("none", s.L("No answer yet", "Još bez odgovora"), true), ("no", s.L("Not coming", "Ne dolaze"), false), ("away", s.L("Away today", "Danas odsutni"), false)]
        return all.map { k, t, on in (t, g.filter { ($0.status ?? "none") == k }.map(\.who), on) }.filter { !$0.1.isEmpty }.map { (title: $0.0, names: $0.1, on: $0.2) }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(tip.meeting.title).font(F.head(16, .semibold)).foregroundStyle(C.ink).fixedSize(horizontal: false, vertical: true)
            ForEach(Self.groups(tip.meeting.guests ?? [], store), id: \.title) { g in
                VStack(alignment: .leading, spacing: 7) {
                    Text("\(g.title) (\(g.names.count))").font(F.text(13)).foregroundStyle(C.mist)
                    ForEach(g.names, id: \.self) { Person(name: $0).opacity(g.on ? 1 : 0.55) }
                }
            }
        }
        .padding(.horizontal, 22).padding(.vertical, 18).frame(width: 250, alignment: .leading).glass(24, .float)
    }
}

/// Everything that one person owes you, together.
struct WaitingFor { var who: String, since: String?, what: [String], explain: [String] }

struct WaitRow: View {
    var w: WaitingFor
    @State private var more = false
    var body: some View {
        Button { withAnimation(.morph) { more.toggle() } } label: {
            HStack(alignment: .top, spacing: 14) {
                Circle().fill(C.person(w.who)).frame(width: 11, height: 11).padding(.top, 5)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 12) { Text(w.who).font(F.head(16)); Spacer(minLength: 0); if let s = w.since { Text(s).font(F.text(13)).foregroundStyle(C.mist).fixedSize() } }
                    ForEach(w.what, id: \.self) { Text(Rich.links($0)).font(F.text(14)).foregroundStyle(C.mist) }
                    if more { ForEach(w.explain, id: \.self) { Text($0).font(F.text(14)).foregroundStyle(C.ink).padding(.top, 4).transition(.opacity) } }
                }.multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            }.contentShape(Rectangle())
        }.buttonStyle(Bare()).disabled(w.explain.isEmpty)
    }
}

extension Store {
    var waitingByPerson: [WaitingFor] {
        (brief?.waiting?.items ?? []).filter { inView(text: $0.what) }.reduce(into: []) { all, w in
            if let i = all.firstIndex(where: { $0.who == w.who }) { all[i].what.append(w.what); if let e = w.explain { all[i].explain.append(e) } }
            else { all.append(.init(who: w.who, since: w.since, what: [w.what], explain: w.explain.map { [$0] } ?? [])) }
        }
    }
    /// The card, the proposal or the note that stands open now.
    var shownCard: Card? { let l = openCards(week: week); return l.first { $0.id == openCard } ?? l.first }
    func proposal(in v: ProposalView) -> Proposal? { let l = proposals(v); return l.first { $0.id == openProposal } ?? l.first }
    func note(in t: NoteTab) -> Note? { let l = notes(t).filter { !isFinished($0.id) }; return l.first { $0.id == openNote } ?? l.first }
}
