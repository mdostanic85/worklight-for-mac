import SwiftUI

/// The Discord channels and people that Claude may read. The app suggests, the person decides.
/// It takes all the height there is and shows the chats in columns, by category, so a whole server fits with little scrolling.
struct ChatPicker: View {
    @Environment(Store.self) private var store
    @State private var list: [Profile.Chat] = []
    @State private var kind = Profile.Chat.Kind.channel
    @State private var search = ""
    @State private var link = ""
    @State private var adding = false
    @State private var wrong = false
    private var discord: DiscordSetup { .shared }

    struct Part: Identifiable { var title: String, chats: [Profile.Chat], tall = false; var id: String { title } }

    /// The chats of this tab: of the chosen server, and the ones from another server that are ticked or added.
    static func shown(_ list: [Profile.Chat], _ kind: Profile.Chat.Kind, server: String?, search: String) -> [Profile.Chat] {
        let word = Suggest.plain(search)
        return list.filter { c in c.kind == kind && (kind == .person || server == nil || c.server == nil || c.server == server || c.on) && (word.isEmpty || Suggest.plain(c.name).contains(word) || Suggest.plain(c.group ?? "").contains(word)) }
    }
    /// First what the app suggests or the person added, then the categories in the order of Discord.
    static func parts(_ l: [Profile.Chat], server: String?) -> [Part] {
        let first = l.filter { $0.why != nil || $0.added == true }, rest = l.filter { $0.why == nil && $0.added != true }
        var out = first.isEmpty ? [] : [Part(title: "Suggested for you", chats: first, tall: true)], order: [String] = []
        let name = { (c: Profile.Chat) in c.kind == .person ? "Everybody else" : c.server != nil && c.server != server && server != nil ? "From \(c.server!)" : c.group ?? "Other channels" }
        for c in rest where !order.contains(name(c)) { order.append(name(c)) }
        out += order.map { n in Part(title: n, chats: rest.filter { name($0) == n }) }
        return out
    }

    var body: some View {
        let mine = Self.shown(list, kind, server: discord.server, search: search), parts = Self.parts(mine, server: discord.server), on = mine.filter(\.on).count
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Segments(items: [(.channel, "Channels", count(.channel)), (.person, "One to one", count(.person))], selection: $kind)
                if kind == .channel, discord.servers.count > 1 { Dropdown(title: "Server", items: discord.servers.map { .init(id: $0, label: $0) }, chosen: discord.server ?? "", label: "Choose a server", look: .framed, most: 20) { discord.look(at: $0) } }
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").foregroundStyle(C.mist).accessibilityHidden(true)
                    TextField(kind == .channel ? "Find a channel" : "Find a person", text: $search).textFieldStyle(.plain).font(F.text(15))
                    if !search.isEmpty { Button { search = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(C.mist) }.buttonStyle(Bare()).accessibilityLabel("Clear the search") }
                }.padding(.horizontal, 16).frame(height: 44).background(Capsule().fill(.white.opacity(0.06)))
            }
            HStack(spacing: 14) {
                Text(mine.isEmpty ? " " : "\(on) of \(mine.count) ticked").font(F.text(15)).foregroundStyle(C.mist).monospacedDigit()
                if discord.step == .listing || discord.step == .opening { HStack(spacing: 8) { Spinner(size: 16); Text("Reading the list from Discord").font(F.text(15)).foregroundStyle(C.mist) } }
                else if discord.deeper { HStack(spacing: 8) { Spinner(size: 16); Text("Looking for more").font(F.text(15)).foregroundStyle(C.mist) } }
                Spacer(minLength: 0)
                if on > 0 { Button("Clear all") { set(mine, false) }.buttonStyle(.link2) }
                if on < mine.count { Button(search.isEmpty ? "Select all \(mine.count)" : "Select these \(mine.count)") { set(mine, true) }.buttonStyle(.frost) }
            }.frame(minHeight: 44)
            if mine.isEmpty { status.frame(maxWidth: .infinity, maxHeight: .infinity) } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 22) {
                        ForEach(parts) { p in
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(spacing: 12) {
                                    Text(p.title).font(F.head(15, .semibold)).foregroundStyle(C.lilac).accessibilityAddTraits(.isHeader)
                                    if p.chats.count > 1, parts.count > 1 { let all = p.chats.allSatisfy(\.on); Button(all ? "Clear" : "Select \(p.chats.count)") { set(p.chats, !all) }.buttonStyle(.link2) }
                                }
                                LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 10)], alignment: .leading, spacing: 8) { ForEach(p.chats) { cell($0, tall: p.tall) } }
                            }
                        }
                    }.padding(.bottom, 20)
                }.scrollBounceBehavior(.basedOnSize).scrollIndicators(.never)
            }
            HStack(spacing: 12) {
                if adding {
                    TextField("Paste a Discord link", text: $link).textFieldStyle(.plain).font(F.text(15)).padding(.horizontal, 18).frame(height: 44).frame(maxWidth: 420).background(Capsule().fill(.white.opacity(0.06))).onSubmit(add)
                    Button("Add", action: add).buttonStyle(.frost).disabled(link.isEmpty)
                    if wrong { Text("In Discord, right-click the chat and choose Copy Link.").font(F.text(14)).foregroundStyle(C.amber) }
                } else { Button("Add a chat by link") { withAnimation(.morph) { adding = true } }.buttonStyle(.link2) }
                Spacer(minLength: 0)
                let n = list.filter(\.on).count
                if n > 15 { Text("\(n) chats make every brief slower, because Claude opens each one.").font(F.text(14)).foregroundStyle(C.amber) }
            }.frame(minHeight: 44)
        }
        .onAppear(perform: load).onChange(of: discord.found) { load() }
        .task(id: "\(discord.step == .done && !discord.deeper) \(unnamed.count)") { await names() }
    }

    /// Why there is nothing to tick, and what to do about it.
    @ViewBuilder private var status: some View {
        VStack(spacing: 14) {
            switch discord.step {
            case .opening, .listing, .installing: Spinner(size: 26)
            case .signIn: Text("Sign in to Discord in Chrome. The list comes by itself.").font(F.text(16)).foregroundStyle(C.mist); Button("Show Chrome") { Browser.show() }.buttonStyle(.frost)
            case .extensionNeeded: Text("Chrome needs the Claude extension.").font(F.text(16)).foregroundStyle(C.mist); Button("Open the extension page") { discord.openStore() }.buttonStyle(.frost)
            case .noChrome: Text("Discord is read in Google Chrome, and it is not on this Mac.").font(F.text(16)).foregroundStyle(C.mist); Button("Install Chrome") { discord.installChrome(company: Self.company) }.buttonStyle(.frost)
            case .failed(let why): Text(why).font(F.text(16)).foregroundStyle(C.mist); Button("Try again") { discord.start(company: Self.company) }.buttonStyle(.frost)
            default:
                Text(!search.isEmpty ? "Nothing has this name." : kind == .channel && discord.server == nil && discord.servers.count > 1 ? "Choose the server you work on." : "Nothing here yet.").font(F.text(16)).foregroundStyle(C.mist)
                if search.isEmpty, discord.step == .idle || (discord.step == .done && !discord.deeper && (kind == .person || discord.server != nil || discord.servers.count < 2)) { Button(discord.step == .idle ? "Read the list from Discord" : "Read the list again") { discord.start(company: Self.company) }.buttonStyle(.frost) }
            }
        }
    }
    static var company: String? { Config.own ? Profile.current.company : Config.companyName }

    private func count(_ k: Profile.Chat.Kind) -> String? { let n = list.filter { $0.kind == k && $0.on }.count; return n > 0 ? "\(n)" : nil }
    private func cell(_ c: Profile.Chat, tall: Bool) -> some View {
        let why = c.why ?? (c.added == true ? "Added by you" : nil)
        return Button { set([c], !c.on) } label: {
            HStack(spacing: 12) {
                Tick(on: c.on, size: 20)
                VStack(alignment: .leading, spacing: 1) {
                    Text((c.kind == .channel ? "#" : "") + c.name).font(F.head(15, .semibold)).foregroundStyle(C.ink).lineLimit(1).truncationMode(.middle)
                    if tall, let why, !why.isEmpty { Text(why).font(F.text(13)).foregroundStyle(C.mist).lineLimit(1) }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12).frame(height: tall ? 54 : 42).background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(0xC8D7FF, c.on ? 0.12 : 0.045))).contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }.buttonStyle(Bare()).help(c.name + (why.map { ". " + $0 } ?? "")).accessibilityAddTraits(c.on ? .isSelected : [])
    }
    private func set(_ l: [Profile.Chat], _ on: Bool) {
        let ids = Set(l.map(\.id))
        withAnimation(l.count == 1 ? .pop : .smooth(duration: 0.15)) { for i in list.indices where ids.contains(list[i].id) { list[i].on = on } }
        keep()
    }
    private func add() {
        guard let m = link.firstMatch(of: #/^\s*https:\/\/(?:ptb\.|canary\.)?discord\.com\/channels\/(@me|\d+)\/(\d+)/#) else { wrong = true; return }
        let url = "https://discord.com/channels/\(m.output.1)/\(m.output.2)", k: Profile.Chat.Kind = m.output.1 == "@me" ? .person : .channel
        wrong = false; link = ""; search = ""
        withAnimation(.morph) { adding = false; kind = k; if let i = list.firstIndex(where: { $0.url == url }) { list[i].on = true } else { list.insert(.init(kind: k, name: Self.noName(url), url: url, on: true, added: true), at: 0) } }
        keep()
    }
    /// Until Discord says the real name, the end of the address keeps two added chats apart.
    static func noName(_ url: String) -> String { "chat \(url.suffix(4))" }
    private var unnamed: [Profile.Chat] { list.filter { c in c.added == true && ["channel", "Chat", Self.noName(c.url)].contains(c.name) } }
    /// A chat that came by link gets its real name from Discord, also one from before this was here.
    private func names() async {
        guard !discord.deeper, [.done, .idle].contains(discord.step) else { return }
        for c in unnamed {
            guard !Task.isCancelled else { return }
            let real = await discord.name(of: c.url) ?? Self.noName(c.url)
            guard !Task.isCancelled, let i = list.firstIndex(where: { $0.url == c.url }), list[i].name != real else { continue }
            withAnimation(.morph) { list[i].name = real }; keep()
        }
    }
    /// The picks stay. What is new in Discord comes with a suggestion from the names alone.
    private func load() {
        let p = Profile.current, old = Dictionary(p.chats.map { ($0.url, $0) }) { a, _ in a }, people = (p.mates ?? []).map { ($0.name, $0.why) }
        let new = discord.found.map { c in
            var c = c; c.why = c.kind == .person ? Suggest.person(c.name, people) : Suggest.channel(c.name, store.projects.mine, p.role)
            c.on = old[c.url]?.on ?? (Config.own && Suggest.sure(c.why, c.kind)); return c
        }
        list = p.chats.filter { c in !new.contains { $0.url == c.url } } + new
        if !discord.found.isEmpty { keep() }
    }
    private func keep() {
        Profile.current.chats = list
        if list.contains(where: \.on) { Profile.current.skipped.removeAll { $0 == "Discord" } }
        Profile.current.save()
    }
}

/// The same list from the settings, in a window as large as the app allows.
struct ChatsModal: View {
    @Environment(Store.self) private var store
    var body: some View {
        GeometryReader { g in
            Modal(title: "Discord chats that Claude reads", width: min(1180, g.size.width - 120), height: g.size.height - 96, holds: true, close: close) { EmptyView() } content: {
                ChatPicker().padding(.horizontal, 34).frame(maxHeight: .infinity)
            } foot: {
                Button("Read the list again") { DiscordSetup.shared.start(company: ChatPicker.company) }.buttonStyle(.quiet).padding(.leading, -13).disabled([.opening, .listing].contains(DiscordSetup.shared.step) || DiscordSetup.shared.deeper)
                Spacer(minLength: 0)
                Button("Done", action: close).buttonStyle(.ice)
            }
        }
        .onAppear { if DiscordSetup.shared.found.isEmpty { DiscordSetup.shared.start(company: ChatPicker.company) } }
    }
    private func close() { withAnimation(.smooth(duration: 0.15)) { store.showChats = false } }
}

/// The row in the settings.
struct ChatsRow: View {
    @Environment(Store.self) private var store
    var body: some View {
        let l = Profile.current.picked, c = l.filter { $0.kind == .channel }.count, p = l.count - c
        HStack(spacing: 24) {
            VStack(alignment: .leading, spacing: 4) {
                Text(store.L("Discord chats", "Discord razgovori")).font(F.text(16)).foregroundStyle(C.ink)
                Text(l.isEmpty ? store.L(Config.own ? "None yet. Claude opens only the ones you tick." : "Tick the ones that Claude should read besides the usual ones.", "Štikliraj one koje Claude treba da čita pored uobičajenih.") : store.L("\(c) \(c == 1 ? "channel" : "channels") and \(p) \(p == 1 ? "person" : "people")", "Kanala: \(c), ljudi: \(p)")).font(F.text(14)).foregroundStyle(C.mist)
            }.frame(maxWidth: .infinity, alignment: .leading)
            Button(store.L("Choose", "Izaberi")) { withAnimation(.smooth(duration: 0.15)) { store.showChats = true } }.buttonStyle(.frost).fixedSize()
        }.padding(.vertical, 12).frame(minHeight: 60).id(store.showChats)
    }
}
