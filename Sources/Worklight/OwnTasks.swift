import SwiftUI

/// A task that the person made in the chat. The brief is written again every morning, so the app keeps these in its own file and puts them into the brief it shows.
struct OwnTask: Codable, Equatable {
    var id: String, made: String, week: Bool
    /// The card in both languages, as JSON with the same fields as in data.js.
    var en: String, sr: String
    /// Set when this is a card of the brief that the person changed: the card as the brief had it then. The change holds as long as the brief still says the same.
    /// When a sync or the next brief writes the card again, it already has the change in it (`ownForBrief`), so the newer card counts.
    var base: String? = nil

    func card(sr: Bool) -> Card? { try? JSONDecoder().decode(Card.self, from: Data((sr ? self.sr : en).utf8)) }

    /// Reads what Claude wrote in the chat. Nothing comes back when there is no title or the text is broken.
    static func read(_ json: String, made: String) -> OwnTask? {
        guard let o = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any], var en = o["en"] as? [String: Any] ?? o["sr"] as? [String: Any], var sr = o["sr"] as? [String: Any] ?? o["en"] as? [String: Any] else { return nil }
        let title = (en["title"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        var id = (o["id"] as? String ?? title).lowercased().replacing(#/[^a-z0-9]+/#, with: "-"); id = String(id.trimmingCharacters(in: ["-"]).prefix(48))
        guard !title.isEmpty, !id.isEmpty else { return nil }
        en["id"] = id; sr["id"] = id
        func text(_ d: [String: Any]) -> String? { (try? JSONSerialization.data(withJSONObject: d, options: [.sortedKeys, .withoutEscapingSlashes])).map { String(decoding: $0, as: UTF8.self) } }
        guard let a = text(en), let b = text(sr) else { return nil }
        let t = OwnTask(id: id, made: made, week: o["week"] as? Bool ?? false, en: a, sr: b)
        return t.card(sr: false) != nil && t.card(sr: true) != nil ? t : nil
    }
    func with(id new: String) -> OwnTask {
        func swap(_ s: String) -> String { guard var d = (try? JSONSerialization.jsonObject(with: Data(s.utf8))) as? [String: Any] else { return s }; d["id"] = new; return (try? JSONSerialization.data(withJSONObject: d, options: [.sortedKeys, .withoutEscapingSlashes])).map { String(decoding: $0, as: UTF8.self) } ?? s }
        return OwnTask(id: new, made: made, week: week, en: swap(en), sr: swap(sr))
    }

    /// What Claude left out of a changed card, but the chat's own description of a card does not know, like `confirm` or `project`.
    func filled(en rawEn: String?, sr rawSr: String?) -> OwnTask {
        let known: Set<String> = ["id", "title", "tag", "when", "why", "people", "next", "steps", "detail", "deliverable", "basis", "sources", "visuals", "explain"]
        func fill(_ new: String, _ raw: String?) -> String {
            guard let raw, var d = (try? JSONSerialization.jsonObject(with: Data(new.utf8))) as? [String: Any], let old = (try? JSONSerialization.jsonObject(with: Data(raw.utf8))) as? [String: Any] else { return new }
            for (k, v) in old where d[k] == nil && !known.contains(k) { d[k] = v }
            return (try? JSONSerialization.data(withJSONObject: d, options: [.sortedKeys, .withoutEscapingSlashes])).map { String(decoding: $0, as: UTF8.self) } ?? new
        }
        return OwnTask(id: id, made: made, week: week, en: fill(en, rawEn), sr: fill(sr, rawSr), base: rawEn)
    }

    private static var file: URL { Config.support.appendingPathComponent("own-tasks.json") }
    static func load() -> [OwnTask] { (try? JSONDecoder().decode([OwnTask].self, from: Data(contentsOf: file))) ?? [] }
    static func save(_ l: [OwnTask]) -> Bool { (try? JSONEncoder().encode(l).write(to: file, options: .atomic)) != nil }
}

extension Brief {
    /// The brief of `day` with the tasks that were there on that day: made by then, and not finished before it.
    func adding(_ own: [OwnTask], finished: [Finished], day: String, sr: Bool) -> Brief {
        var b = self
        for t in own where t.base != nil {
            let inWeek = b.week?.items.contains { $0.id == t.id } == true
            guard let c = t.card(sr: sr), inWeek || b.top?.items.contains(where: { $0.id == t.id }) == true else { continue }
            func swap(_ l: Lossy<Card>?, here: Bool) -> Lossy<Card> { let all = l?.items ?? []; return Lossy(t.week != here ? all.filter { $0.id != t.id } : all.contains { $0.id == t.id } ? all.map { $0.id == t.id ? c : $0 } : all + [c]) }
            b.top = swap(b.top, here: false); b.week = swap(b.week, here: true)
        }
        for t in own where t.base == nil && t.made <= day && card(t.id) == nil {
            if let r = finished.first(where: { $0.task == t.id }), (History.day(r.at) ?? day) < day { continue }
            guard let c = t.card(sr: sr) else { continue }
            if t.week { b.week = Lossy((b.week?.items ?? []) + [c]) } else { b.top = Lossy((b.top?.items ?? []) + [c]) }
        }
        return b
    }
}

extension Store {
    func isOwn(_ id: String) -> Bool { own.contains { $0.id == id && $0.base == nil } }
    /// A task with this id would change a card that is there, not add a new one.
    func isChange(_ id: String) -> Bool { !isFinished(id) && (isOwn(id) || en?.card(id) != nil) }
    /// The tasks from the chat, and those changed cards that the brief has not written again since.
    func ownNow(_ file: URL) -> [OwnTask] { own.filter { $0.base == nil || $0.base == BriefFile.raw(card: $0.id, file) } }

    /// Adds the task from the chat, or changes the one that has this id. Gives back the id it got.
    @discardableResult func addTask(_ json: String) -> String? {
        guard var t = OwnTask.read(json, made: History.day(Date())) else { return nil }
        let changes = isChange(t.id), file = Config.folder.appendingPathComponent("data.js")
        if changes, let i = own.firstIndex(where: { $0.id == t.id && $0.base == nil }) { t.made = own[i].made; own[i] = t }
        else if changes, let raw = BriefFile.raw(card: t.id, file) {
            let old = Calendar.current.date(byAdding: .day, value: -14, to: Date()).map { History.day($0) } ?? ""
            own.removeAll { $0.id == t.id || $0.base != nil && $0.made < old }
            own.append(t.filled(en: raw, sr: BriefFile.raw(card: t.id, file, sr: true)))
        } else {
            let base = t.id; var n = 2
            while en?.card(t.id) != nil || en?.note(t.id) != nil || isOwn(t.id) || isFinished(t.id) { t = t.with(id: "\(base)-\(n)"); n += 1 }
            own.append(t)
        }
        guard OwnTask.save(own) else { own = OwnTask.load(); say(L("Could not save the task.", "Task nije sačuvan.")); return nil }
        reload(animated: true); light += 1
        say(changes ? L("The task is changed", "Task je izmenjen") : t.week ? L("Added to Week", "Dodato u Nedelju") : L("Added to Today", "Dodato u Danas"))
        return t.id
    }

    func removeTask(_ id: String) {
        own.removeAll { $0.id == id && $0.base == nil }
        _ = OwnTask.save(own); reload(animated: true)
        if openCard == id { openCard = openCards(week: week).first?.id }
        say(L("The task is removed", "Task je uklonjen"))
    }

    /// The card as Claude gets it: the app's own, or the one in the brief of that day.
    func rawCard(_ id: String, _ file: URL, sr: Bool = false) -> String? { ownNow(file).first { $0.id == id }.map { sr ? $0.sr : $0.en } ?? BriefFile.raw(card: id, file, sr: sr) }

    /// For the runs that write the brief, so the same work does not come twice.
    var ownForBrief: String {
        let open = own.filter { $0.base == nil && !isFinished($0.id) }.compactMap { $0.card(sr: false) }
        let changed = ownNow(Config.folder.appendingPathComponent("data.js")).filter { $0.base != nil && !isFinished($0.id) }
        return (changed.isEmpty ? "" : " \(Config.me) changed these cards in the app, and data.js still has the old ones. A quick sync leaves such a card in data.js alone, unless a source shows something new for it. When you write the card, start from this version, keep its id, and keep what \(Config.me) changed, in both languages:\n" + changed.map { "    \($0.id), under \($0.week ? "week" : "top"): \($0.en)\n    in Serbian: \($0.sr)" }.joined(separator: "\n") + "\n   ")
            + (open.isEmpty ? "" : " \(Config.me) made these tasks in the app. The app keeps and shows them by itself, so never write a card for the same work and never use these ids: " + open.map { "\($0.id) (\($0.title))" }.joined(separator: "; ") + ".")
    }
}

/// The task that Claude wrote, whole, before it goes into the list. One click adds it.
struct TaskDraft: View {
    var m: Chat.Message, json: String
    @Environment(Store.self) private var store
    var body: some View {
        if let t = OwnTask.read(json, made: ""), let c = t.card(sr: store.sr) {
            let changes = store.isChange(t.id), added = m.added.flatMap { store.en?.card($0) == nil ? nil : $0 }, due = Due.line(tag: c.tag, when: c.when, sr: store.sr)
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    Text(added != nil ? store.L("In your tasks", "U tvojim zadacima") : changes ? store.L("Changed task", "Izmenjen task") : store.L("New task", "Novi task")).foregroundStyle(added != nil ? C.mint : C.lilac)
                    Text(t.week ? store.L("Week", "Nedelja") : store.L("Today", "Danas")).foregroundStyle(C.mist)
                }.font(F.head(14, .semibold))
                VStack(alignment: .leading, spacing: 4) {
                    Text(c.title).font(F.head(18, .semibold)).foregroundStyle(C.ink)
                    if !due.label.isEmpty || !due.rest.isEmpty { Text(due.text).font(F.text(14)).foregroundStyle(C.mist) }
                }
                if !c.reason.isEmpty { Text(Rich.links(c.reason)).font(F.text(15)).foregroundStyle(C.soft) }
                if !c.list.isEmpty { VStack(alignment: .leading, spacing: 6) { ForEach(Array(c.list.enumerated()), id: \.offset) { i, s in HStack(alignment: .firstTextBaseline, spacing: 10) { Text("\(i + 1).").foregroundStyle(C.mist).monospacedDigit(); Text(s.text).foregroundStyle(C.ink) }.font(F.text(15)) } } }
                if let p = c.people, !p.isEmpty { WordFlow(space: 14, leading: 6) { ForEach(p, id: \.self) { Person(name: $0) } } }
                if let id = added { Button(store.L("Open the task", "Otvori task")) { store.openCard(from: id) }.buttonStyle(.frost) }
                else { Button(changes ? store.L("Save the change", "Sačuvaj izmenu") : store.L("Add to Tasks", "Dodaj u Zadatke")) { store.chat.add(m) }.buttonStyle(.ice) }
            }
            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).padding(20).frame(maxWidth: .infinity, alignment: .leading).glass(24, .control)
        }
    }
}
