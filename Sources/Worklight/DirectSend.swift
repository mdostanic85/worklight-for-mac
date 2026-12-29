import AppKit
import Foundation

/// Sends a message in Discord by itself, without a run of Claude in between. It takes a few seconds: open the chat, put the text in, check it, press Return, and see that the box is empty.
/// The person clicked "Send" for exactly this text and this chat, and nothing else can go out here.
@MainActor enum DirectSend {
    enum Outcome: Equatable {
        case sent, failed(String)
        /// Nothing was put into the chat, so the way with Claude can still try.
        case notStarted
        /// Return was pressed, but nobody can say what happened.
        case unclear
    }
    enum Box: Equatable { case missing, empty, holds(String) }

    /// The message box and what stands in it: `textbox "Message @Ana" [ref_9]` and under it one line for each paragraph.
    nonisolated static func box(in page: String) -> (ref: String, state: Box) {
        let lines = page.components(separatedBy: "\n")
        for (i, l) in lines.enumerated() {
            guard let m = l.firstMatch(of: #/^(\s*)textbox "(?:Message |Poruka )[^"]*" \[(ref_\d+)\]/#) else { continue }
            let deep = m.output.1.count
            let inside = lines[(i + 1)...].prefix { n in !n.trimmingCharacters(in: .whitespaces).isEmpty && n.prefix { $0 == " " }.count > deep }
            // Discord shows an emoji as a picture and once more as its name, like ":christmas_tree:". Neither is in the text that was put in.
            let parts = inside.compactMap { $0.firstMatch(of: #/"(.*)" \[ref_\d+\]/#).map { String($0.output.1) } }
            return (String(m.output.2), parts.isEmpty ? .empty : .holds(parts.filter { $0.wholeMatch(of: #/:[\w+-]+:/#) == nil }.joined(separator: " ")))
        }
        return ("", .missing)
    }
    /// Discord turns *marks*, :) and lines into something else, so only the letters and the numbers are compared.
    nonisolated static func plain(_ t: String) -> String { t.lowercased().filter { $0.isLetter || $0.isNumber } }
    nonisolated static func same(_ box: String, _ text: String) -> Bool {
        let a = plain(box), b = plain(text)
        return a == b || (b.count > 40 && a.count > b.count * 9 / 10 && a.count < b.count * 11 / 10 && a.prefix(20) == b.prefix(20) && a.suffix(8) == b.suffix(8))
    }

    static func discord(_ url: String, _ text: String, waits: @escaping (Bool) -> Void = { _ in }) async -> Outcome {
        guard text.count <= 2000 else { return .failed(Store.shared.L("Discord allows 2000 characters in one message. This one has \(text.count).", "Discord dozvoljava 2000 znakova u jednoj poruci. Ova ima \(text.count).")) }
        for round in 0..<3 {
            // Another job opens its chats right now. A tab in between would show Discord's login to both.
            if DiscordGate.shared.opening || round > 0 { waits(true); await free(round > 0 ? 180 : 20); waits(false) }
            guard let c = await ChromeLink.open() else { return .notStarted }
            defer { c.close() }
            guard await c.here(), let tab = await c.newTab(), await c.go(tab, url) else { return .notStarted }
            let r = await send(c, tab, url, text)
            await c.shut(tab)
            if let r { return r }
        }
        return .failed(Store.shared.L("Discord asked for a sign-in in Chrome. Sign in there and send it again.", "Discord je tražio prijavu u Chrome-u. Prijavi se tamo i pošalji ponovo."))
    }
    /// Nothing means that Discord showed its login, so it is worth another try.
    private static func send(_ c: ChromeLink, _ tab: Int, _ url: String, _ text: String) async -> Outcome? {
        let L = Store.shared.L
        func look() async -> (ref: String, state: Box) { box(in: await c.page(tab, all: true)) }
        var b = (ref: "", state: Box.missing)
        for _ in 0..<24 where b.state == .missing { try? await Task.sleep(for: .milliseconds(500)); b = await look() }
        let at = await c.address(tab) ?? ""
        if b.state == .missing { return at.contains("/login") || at.isEmpty ? nil : .failed(L("There is no message box in this chat.", "U ovom chatu nema polja za poruku.")) }
        guard at.hasPrefix(url) else { return .failed(L("Another chat opened, so nothing was sent.", "Otvorio se drugi chat, pa ništa nije poslato.")) }
        // The same text can still stand there from an earlier try. Any other text belongs to the person.
        if case .holds(let t) = b.state, !same(t, text) { return .failed(L("Another text already waits in this chat. Send or delete it first.", "U ovom chatu već stoji drugi tekst. Prvo ga pošalji ili obriši.")) }
        await c.click(tab, b.ref)
        if b.state == .empty {
            let old = NSPasteboard.general.string(forType: .string)
            NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string)
            let mine = NSPasteboard.general.changeCount
            await c.key(tab, "cmd+v")
            for _ in 0..<10 { try? await Task.sleep(for: .milliseconds(250)); b = await look(); if case .holds = b.state { break } }
            if NSPasteboard.general.changeCount == mine, let old { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(old, forType: .string) }
        }
        guard case .holds(let t) = b.state, same(t, text) else { return .failed(L("The text in Discord looked different, so it was not sent.", "Tekst u Discordu je izgledao drugačije, pa nije poslat.")) }
        // A list that Discord opens for an emoji or a name takes the first Return. While the text still stands in the box, it was not sent, so one more is safe.
        for _ in 0..<3 {
            await c.key(tab, "Return")
            for _ in 0..<12 {
                try? await Task.sleep(for: .milliseconds(250)); b = await look()
                if b.state == .empty { return await refused(c, tab) ? .failed(L("Discord did not deliver the message.", "Discord nije isporučio poruku.")) : .sent }
            }
            guard case .holds(let t) = b.state, same(t, text) else { return .unclear }
        }
        return .failed(L("The text is in the chat, but Discord did not take it.", "Tekst je u chatu, ali ga Discord nije primio."))
    }
    private static func refused(_ c: ChromeLink, _ tab: Int) async -> Bool {
        try? await Task.sleep(for: .milliseconds(900))
        return await c.page(tab, all: true).contains("could not be delivered")
    }
    /// Until no other job has a Discord tab open.
    private static func free(_ seconds: Double) async { let end = Date().addingTimeInterval(seconds); while DiscordGate.shared.busy, Date() < end { try? await Task.sleep(for: .seconds(1)) } }
}
