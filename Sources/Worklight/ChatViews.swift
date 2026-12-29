import SwiftUI

/// The chat at the end of the right column: a quiet tile, and after a click a large window. One piece of glass that changes its shape.
struct ChatDock: View {
    var room: CGSize, width: CGFloat
    @Environment(Store.self) private var store
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        let chat = store.chat, min = chat.mode == .min
        let size = min ? CGSize(width: width, height: Measures.chat) : CGSize(width: Swift.min(640, room.width - 2 * Measures.edge), height: Swift.min(849, room.height - Measures.top - Measures.bottom))
        let radius: CGFloat = min ? Measures.chat / 2 : 36, fresh = min && chat.unread > 0
        ZStack(alignment: .bottomTrailing) {
            if min { button(chat).transition(.opacity.animation(.easeOut(duration: 0.091))) }
            else { ChatWindow().frame(width: size.width, height: size.height).transition(.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.133).delay(0.056)), removal: .opacity.animation(.easeOut(duration: 0.056)))) }
        }
        .frame(width: size.width, height: size.height, alignment: .bottomTrailing)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .glass(radius, .float)
        .background { if fresh { Halo() } }
        .overlay { if fresh { Capsule().strokeBorder(Halo.colors, lineWidth: 1.5).allowsHitTesting(false).transition(.opacity) } }
        .overlay(WorkLight(shape: .edge(radius), on: min && chat.working && chat.permission == nil, still: still).id(min).allowsHitTesting(false))
        .accessibilityElement(children: .contain).accessibilityLabel(store.L("Chat with Claude", "Razgovor sa Claude"))
    }

    /// Says what Claude does or what came in. With nothing new it invites a question.
    private func button(_ chat: Chat) -> some View {
        let last = chat.messages.last?.text.split(separator: "\n").first.map(String.init) ?? ""
        let text = chat.permission != nil ? store.L("Claude asks for permission", "Claude traži dozvolu") : chat.working ? ChatWindow.doing(chat, store) : chat.unread > 0 || chat.fresh ? last : store.L("Ask Claude about your day", "Pitaj Claude o svom danu")
        return Button { chat.show(.full) } label: {
            Hover { over in
                HStack(spacing: 14) {
                    Image(systemName: "text.bubble").font(.system(size: 19))
                    Text(Rich.chat(text)).font(F.head(16, .semibold)).lineLimit(1).truncationMode(.tail).contentTransition(.opacity).frame(maxWidth: .infinity, alignment: .leading)
                    if chat.permission != nil || chat.unread > 0 { Text(chat.permission != nil ? "?" : "\(chat.unread)").font(F.head(14, .semibold)).foregroundStyle(C.dark).padding(.horizontal, 7).frame(minWidth: 24, minHeight: 24).background(Capsule().fill(chat.permission != nil ? C.amber : C.ice)).transition(.scale(scale: 0.2).combined(with: .opacity)) }
                }
                .foregroundStyle(over || chat.unread > 0 ? .white : Color(0xAEB8CA)).padding(.leading, 30).padding(.trailing, 22).frame(width: width, height: Measures.chat).contentShape(Capsule())
            }
        }
        .buttonStyle(Bare()).accessibilityLabel(store.L("Open the chat", "Otvori razgovor"))
        .accessibilityValue(chat.permission != nil ? store.L("Claude asks for permission", "Claude traži dozvolu") : chat.working ? store.L("Claude is answering", "Claude odgovara") : chat.unread > 0 ? store.L("New messages: \(chat.unread)", "Nove poruke: \(chat.unread)") : "")
    }

    /// One soft glow when an answer arrives, and then it stays quiet.
    struct Halo: View {
        static let colors = AngularGradient(colors: [Color(0xC26BFF), Color(0x7C73FF), Color(0x42B4FF), Color(0x67F0FF), Color(0xC26BFF)], center: .center, angle: .degrees(120))
        @Environment(\.accessibilityReduceMotion) private var still
        @State private var k = 0
        var body: some View {
            Capsule().fill(Self.colors).padding(-5).blur(radius: 15).opacity([0, 0.85, 0.3][k]).scaleEffect([0.8, 1.04, 1][k]).allowsHitTesting(false)
                .task { if still { k = 2; return }; withAnimation(.easeOut(duration: 0.42)) { k = 1 }; try? await Task.sleep(for: .seconds(0.42)); withAnimation(.easeInOut(duration: 0.84)) { k = 2 } }
        }
    }
}

struct ChatWindow: View {
    @Environment(Store.self) private var store
    @Environment(\.accessibilityReduceMotion) private var still
    @FocusState private var typing: Bool
    /// The person scrolls, so the page stays where it is.
    @State private var held = false

    /// Puts the suggested question into the empty field, with the cursor at its end.
    private func take() -> Bool {
        let chat = store.chat
        guard chat.draft.isEmpty, let q = chat.suggestion else { return false }
        chat.draft = q; toEnd()
        return true
    }

    /// Back to the field, with the cursor after the last letter.
    private func toEnd() {
        typing = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { if let t = (NSApp.keyWindow ?? NSApp.windows.first { $0.title == "Worklight" })?.firstResponder as? NSTextView { t.setSelectedRange(NSRange(location: (t.string as NSString).length, length: 0)) } }
    }

    static func doing(_ chat: Chat, _ store: Store) -> String {
        if let s = chat.looking { return store.L("Looking in \(s.rawValue)", "Gledam \(s.rawValue)") }
        if chat.makes { return store.L("Making it", "Pravim") }
        return chat.readsBrief ? store.L("Reading your brief", "Čitam tvoj brief") : store.L("Thinking", "Razmišljam")
    }

    var body: some View {
        @Bindable var chat = store.chat
        let side: CGFloat = 32
        VStack(spacing: 0) {
            HStack(spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("Worklight Chat").font(F.head(17, .semibold)).foregroundStyle(C.ink).accessibilityAddTraits(.isHeader)
                    if chat.permission != nil { Text(store.L("Needs your permission", "Treba mu dozvola")).font(F.text(13)).foregroundStyle(C.amber).transition(.opacity) }
                    else if chat.working { Text(store.L("Answering", "Odgovara")).font(F.text(13)).foregroundStyle(Color(0x8FD6FF)).transition(.opacity) }
                }
                Spacer(minLength: 8)
                if !chat.messages.isEmpty { icon("trash", store.L("Clear chat", "Obriši razgovor")) { chat.reset(); typing = true }.transition(.scale(scale: 0.5).combined(with: .opacity)) }
                icon("minus", store.L("Minimize", "Spusti")) { chat.show(.min) }
            }
            .padding(.leading, side).padding(.trailing, side - 11).padding(.top, 16).padding(.bottom, 10)
            ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    if chat.messages.isEmpty, !chat.working { Text(store.L("Ask me about your day. I know today's brief, and I can look in Jira, Discord and your other sources.", "Pitaj me o svom danu. Znam današnji brief, a mogu da pogledam i Jiru, Discord i ostale izvore.")).font(F.text(16)).foregroundStyle(C.ink).fixedSize(horizontal: false, vertical: true) }
                    if chat.messages.isEmpty, chat.cleared != nil {
                        HStack(spacing: 12) { Text(store.L("Chat cleared", "Razgovor je obrisan")).font(F.text(14)).foregroundStyle(C.mist); Button(store.L("Undo", "Vrati")) { chat.restore(); typing = true }.buttonStyle(.link2) }.transition(.opacity)
                    }
                    ForEach(chat.messages) { m in
                        if m.id == chat.newFrom { NewLine().id("new") }
                        Group { if m.me { Mine(text: m.text) } else { Answer(m: m) } }.id(m.id)
                    }
                    if chat.working {
                        if let p = chat.permission { Allow(p: p) }
                        else {
                            let text = Chat.read(chat.live).text
                            if text.isEmpty { HStack(spacing: 10) { Spinner(size: 18); Text(Self.doing(chat, store)).font(F.head(15)).foregroundStyle(Color(0x8FD6FF)).contentTransition(.opacity) }.transition(.opacity) }
                            else { Text(Rich.chat(text)).font(F.text(16)).foregroundStyle(C.ink).fixedSize(horizontal: false, vertical: true) }
                        }
                    }
                    if !chat.ideas.isEmpty { WordFlow(space: 8, leading: 8) { ForEach(chat.ideas, id: \.self) { q in Button(q) { chat.ask(q) }.buttonStyle(Chip()) } }.transition(.opacity) }
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, side).padding(.top, 18).padding(.bottom, 24)
            }
            .scrollIndicators(.never)
            .defaultScrollAnchor(.bottom, for: .initialOffset).defaultScrollAnchor(.top, for: .alignment)
            .onScrollPhaseChange { _, p in if p == .interacting || p == .tracking { held = true } }
            .mask { VStack(spacing: 0) { LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 16); Color.black; LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 16) } }
            // The last question stays in view: the page follows the answer until the question is at the top.
            .onChange(of: chat.messages.last?.id) { if chat.messages.last?.me == true { held = false }; start(reader, chat) }
            .onChange(of: chat.live) { if !held, let q = question(chat) { reader.scrollTo(q, anchor: .top) } }
            .onChange(of: chat.permission?.request) { start(reader, chat) }
            .onAppear { start(reader, chat) }
            .onChange(of: chat.mode) { held = false; start(reader, chat) }
            }
            if !chat.followUps.isEmpty { VStack(spacing: 6) { ForEach(chat.followUps) { Later(f: $0) } }.padding(.horizontal, 20).padding(.bottom, 8).transition(.opacity) }
            if let p = chat.voice.problem { VoiceProblem(problem: p).padding(.horizontal, 20).padding(.bottom, 8).transition(.opacity) }
            Group { if chat.voice.busy { VoiceRow().padding(.leading, -13) } else { HStack(alignment: .bottom, spacing: 8) {
                ZStack(alignment: .topLeading) {
                // A text of its own and not a prompt: macOS draws a prompt in its own grey.
                if chat.draft.isEmpty { Text(chat.suggestion ?? (chat.working ? store.L("Add a follow-up", "Dodaj još nešto") : chat.messages.last?.change != nil ? store.L("Write what to change", "Napiši šta da se izmeni") : store.L("Ask about your day", "Pitaj o svom danu"))).font(F.text(16)).foregroundStyle(Color(0xAEB8CA)).lineLimit(5).fixedSize(horizontal: false, vertical: true).allowsHitTesting(false).accessibilityHidden(true) }
                TextField("", text: $chat.draft, axis: .vertical).textFieldStyle(.plain).font(F.text(16)).lineLimit(1...5).focused($typing).onSubmit { chat.ask(chat.draft); typing = true }
                    .accessibilityLabel(store.L("Your question", "Tvoje pitanje")).accessibilityHint(chat.suggestion ?? "")
                    // Tab, or Space in the empty field, takes the suggested question, ready to be edited.
                    .onKeyPress(keys: [.tab, .space]) { _ in take() ? .handled : .ignored }
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 19)
                if chat.draft.isEmpty, chat.suggestion != nil {
                    Button { _ = take() } label: { Text("Tab").font(F.text(12)).foregroundStyle(C.mist).padding(.horizontal, 9).frame(height: 24).background(Capsule().fill(Color(0xC8D7FF, 0.1))).frame(height: 40).contentShape(Rectangle()) }
                        .buttonStyle(Bare()).padding(.bottom, 9).help(store.L("Use the suggested question", "Uzmi predloženo pitanje")).accessibilityLabel(store.L("Use the suggested question", "Uzmi predloženo pitanje")).transition(.opacity)
                }
                MicButton().padding(.bottom, 9).padding(.trailing, -4)
                // With text in the field it sends, also while Claude works. With an empty field it stops the answer.
                let empty = chat.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, stops = chat.working && empty
                Button { if stops { chat.stop() } else { chat.ask(chat.draft); typing = true } } label: {
                    let ready = stops || !empty
                    Image(systemName: stops ? "stop.fill" : "arrow.up").font(.system(size: stops ? 13 : 16, weight: .semibold)).foregroundStyle(ready ? C.dark : Color(0xAEB8CA)).contentTransition(.symbolEffect(.replace)).frame(width: 40, height: 40).background(Circle().fill(ready ? C.ice : Color(0xC8D7FF, 0.1))).contentShape(Circle())
                }
                .buttonStyle(Bare()).padding(.bottom, 9).disabled(!chat.working && empty)
                .accessibilityLabel(stops ? store.L("Stop the answer", "Zaustavi odgovor") : store.L("Send", "Pošalji"))
            } } }
            .padding(.leading, 22).padding(.trailing, 9).glass(29, .control)
            .overlay(RoundedRectangle(cornerRadius: 29, style: .continuous).strokeBorder(typing && !chat.working ? C.sky.opacity(0.75) : C.line.opacity(0.2), lineWidth: 1).allowsHitTesting(false))
            .overlay(WorkLight(shape: .edge(29), on: chat.working && chat.permission == nil, still: still).allowsHitTesting(false))
            .padding(.horizontal, 20).padding(.bottom, 20)
        }
        .background { if store.picture == nil, store.explain == nil, !store.showAway, store.openWork == nil { Button("") { if chat.voice.busy { chat.voice.cancel() } else { chat.show(.min) } }.keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true) } }
        .onChange(of: chat.voice.busy) { if !chat.voice.busy { toEnd() } }
        .task { try? await Task.sleep(for: .seconds(0.3)); typing = true }
    }

    private func start(_ reader: ScrollViewProxy, _ chat: Chat) {
        guard !held, let q = question(chat) else { return }
        Task { // again while the window still grows, and once more when everything has its size
            for wait in [0.03, 0.15, 0.25, 0.35] { try? await Task.sleep(for: .seconds(wait)); if held { return }; withAnimation(.smooth(duration: 0.119)) { reader.scrollTo(q, anchor: .top) } }
        }
    }
    private func question(_ chat: Chat) -> UUID? { chat.messages.last { $0.me || $0.change != nil }?.id }

    private func icon(_ name: String, _ label: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Hover { over in Image(systemName: name).font(.system(size: 14, weight: .medium)).foregroundStyle(over ? .white : C.mist).frame(width: 36, height: 36).background(Circle().fill(Color(0xC8D7FF, over ? 0.09 : 0))).contentShape(Circle()) } }.buttonStyle(Bare()).help(label).accessibilityLabel(label)
    }

    struct Chip: ButtonStyle {
        func makeBody(configuration c: Configuration) -> some View { Hover { over in c.label.font(F.head(14, .semibold)).foregroundStyle(C.ink).lineLimit(1).fixedSize().padding(.horizontal, 16).frame(height: 40).glass(20, .control, bright: over).contentShape(Capsule()).scaleEffect(c.isPressed ? 0.95 : 1) } }
    }

    struct Mine: View {
        var text: String
        var body: some View { Text(text).font(F.text(16)).foregroundStyle(C.ink).textSelection(.enabled).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 16).padding(.vertical, 10).background(UnevenRoundedRectangle(topLeadingRadius: 22, bottomLeadingRadius: 22, bottomTrailingRadius: 8, topTrailingRadius: 22, style: .continuous).fill(Color(0xC8D7FF, 0.13))).padding(.leading, 90).frame(maxWidth: .infinity, alignment: .trailing) }
    }

    /// A follow-up that waits for the end of this answer. The cross takes it back.
    struct Later: View {
        var f: Chat.FollowUp
        @Environment(Store.self) private var store
        var body: some View {
            HStack(spacing: 10) {
                Text(store.L("Next", "Sledeće")).font(F.text(13)).foregroundStyle(C.mist)
                Text(f.text).font(F.text(15)).foregroundStyle(C.ink).lineLimit(1).truncationMode(.tail).frame(maxWidth: .infinity, alignment: .leading).help(f.text)
                Button { store.chat.drop(f) } label: { Image(systemName: "xmark").font(.system(size: 11, weight: .semibold)).foregroundStyle(C.mist).frame(width: 32, height: 40).contentShape(Rectangle()) }.buttonStyle(Bare()).help(store.L("Do not send it", "Nemoj da pošalješ")).accessibilityLabel(store.L("Do not send it: ", "Nemoj da pošalješ: ") + f.text)
            }
            .padding(.leading, 22).padding(.trailing, 13).frame(height: 40).glass(20, .control)
        }
    }

    struct NewLine: View {
        @Environment(Store.self) private var store
        var body: some View { HStack(spacing: 12) { line; Text(store.L("New", "Novo")).font(F.head(13, .semibold)).foregroundStyle(C.lilac); line } }
        private var line: some View { Rectangle().fill(C.lilac.opacity(0.34)).frame(height: 1) }
    }

    struct Answer: View {
        var m: Chat.Message
        @Environment(Store.self) private var store
        var body: some View {
            VStack(alignment: .leading, spacing: 12) {
                Text(Rich.chat(m.text)).font(F.text(16)).foregroundStyle(m.failed ? C.coral : C.ink).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                if let t = m.task { TaskDraft(m: m, json: t) }
                ForEach(m.cards.prefix(3), id: \.self) { id in if let c = store.brief?.card(id) { Ref(card: c) } }
                let done = m.done.filter { store.en?.card($0) != nil && !store.isFinished($0) }, moves = m.moves.filter { store.en?.card($0.card) != nil && store.local.checks[$0.card]?.later != $0.day && !store.isFinished($0.card) }
                let again = m.failed && m.id == store.chat.messages.last?.id && !store.chat.working ? m.next : nil
                if m.copy || !done.isEmpty || !moves.isEmpty || !m.places.isEmpty || m.login == true || again != nil {
                    WordFlow(space: 8, leading: 8) {
                        if let again { Button(store.L("Go on", "Nastavi")) { store.chat.ask(again) }.buttonStyle(Chip()) }
                        if m.login == true, m.id == store.chat.messages.last?.id { Button(store.L("Log in to Discord", "Prijavi se na Discord")) { Chrome.login() }.buttonStyle(Chip()); Button(store.L("Check again", "Proveri ponovo")) { store.chat.again() }.buttonStyle(Chip()) }
                        if m.copy { Button { store.copy(m.text); store.say(store.L("Copied", "Kopirano")) } label: { Label(store.L("Copy", "Kopiraj"), systemImage: "doc.on.doc") }.buttonStyle(Chip()) }
                        ForEach(done, id: \.self) { id in Button(store.L("Mark as done", "Označi kao gotovo")) { store.finish(id) }.buttonStyle(Chip()).help(store.brief?.card(id)?.title ?? "") }
                        ForEach(moves, id: \.self) { x in Button(store.L("Move to \(x.day)", "Pomeri za \(x.day)")) { store.move(x.card, to: x.day) }.buttonStyle(Chip()).help(store.brief?.card(x.card)?.title ?? "") }
                        ForEach(m.places, id: \.self) { p in
                            Button { store.open(p.url) } label: { Hover { over in HStack(spacing: 4) { Text(p.source); if p.url != nil { Image(systemName: "arrow.up.right").font(.system(size: 10, weight: .semibold)) } }.font(F.head(14)).foregroundStyle(over && p.url != nil ? .white : C.mist).padding(.horizontal, 4).frame(height: 40) } }.buttonStyle(Bare()).disabled(p.url == nil).accessibilityLabel(store.L("Source: ", "Izvor: ") + p.source)
                        }
                    }
                }
            }
        }
    }

    /// A card from the brief. A click opens it in the middle of the page.
    struct Ref: View {
        var card: Card
        @Environment(Store.self) private var store
        var body: some View {
            Button { store.openCard(from: card.id) } label: {
                Hover { over in
                    HStack(spacing: 12) {
                        if store.isFinished(card.id) { Mark(mark: .done, size: 16) } else { Circle().fill(card.people?.first.map(C.person) ?? C.lilac).frame(width: 12, height: 12) }
                        VStack(alignment: .leading, spacing: 4) { Text(card.title).font(F.head(15)).foregroundStyle(C.ink).lineLimit(2).multilineTextAlignment(.leading); if let w = card.when { Text(w).font(F.text(13)).foregroundStyle(C.mist).lineLimit(1) } }
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(C.mist)
                    }
                    .padding(.horizontal, 16).padding(.vertical, 9).frame(maxWidth: .infinity, minHeight: 60).glass(24, .control, bright: over).contentShape(RoundedRectangle(cornerRadius: 24))
                }
            }.buttonStyle(Bare())
        }
    }

    /// The permission itself is asked in a window. This line stays in the chat and opens it again.
    struct Allow: View {
        var p: Chat.Permission
        @Environment(Store.self) private var store
        var body: some View { Alert(kind: .warning, title: store.L("Claude waits for your permission", "Claude čeka tvoju dozvolu"), text: p.what) { Button(store.L("Answer", "Odgovori")) { withAnimation(.smooth(duration: 0.119)) { _ = store.putAway.remove(p.request) } }.buttonStyle(.link2) } }
    }
}
