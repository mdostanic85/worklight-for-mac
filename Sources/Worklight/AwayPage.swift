import SwiftUI

/// Everybody who is away today: the people of the team, and the rest of the company. The search also finds who is away in the next days.
struct AwayModal: View {
    @Environment(Store.self) private var store
    @State private var typed = ""
    @FocusState private var typing: Bool

    var body: some View {
        let team = store.away(\.away, typed), others = store.away(\.awayCompany, typed), known = store.brief?.awayCompany != nil
        Modal(title: store.L("Everyone who is away today", "Svi koji su danas odsutni"), width: 760, close: close) {
            Text(store.L("\(store.brief?.dateLabel ?? ""). The search also covers the next 10 days.", "\(store.brief?.dateLabel ?? ""). Pretraga gleda i narednih 10 dana.")).font(F.text(14)).foregroundStyle(C.mist).fixedSize(horizontal: false, vertical: true)
        } content: {
            VStack(alignment: .leading, spacing: 24) {
                HStack(spacing: 11) {
                    Image(systemName: "magnifyingglass").font(.system(size: 14, weight: .semibold)).foregroundStyle(C.mist).accessibilityHidden(true)
                    TextField("", text: $typed, prompt: Text(store.L("Search by name", "Pretraži po imenu")).foregroundStyle(C.mist)).textFieldStyle(.plain).font(F.text(16)).focused($typing).accessibilityLabel(store.L("Search by name", "Pretraži po imenu"))
                    if !typed.isEmpty { Button { typed = ""; typing = true } label: { Image(systemName: "xmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(C.mist).frame(width: 28, height: 28).contentShape(Rectangle()) }.buttonStyle(Bare()).accessibilityLabel(store.L("Clear", "Obriši")) }
                }
                .padding(.leading, 20).padding(.trailing, 12).frame(height: 48).background(Capsule().fill(Color(0x050608, 0.4))).overlay(Capsule().strokeBorder(typing ? C.sky : C.line.opacity(0.42)))
                ScrollView {
                    if team.isEmpty, others.isEmpty, !typed.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(store.L("Nobody with this name is on the list", "Na listi nema nikoga sa tim imenom")).font(F.head(16, .semibold)).foregroundStyle(C.ink)
                            Text(store.L("Not everybody writes a day off in the calendar.", "Ne upisuju svi odsustvo u kalendar.")).font(F.text(15)).foregroundStyle(C.mist)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        HStack(alignment: .top, spacing: 40) {
                            group(Config.own ? store.L("In the team", "U timu") : store.L("In the team", "U timu"), team, nil)
                            group(store.L("Others in \(Config.companyName)", "Ostali u firmi"), others, known ? nil : store.L("The next brief brings this list.", "Ovu listu donosi sledeći brief."))
                        }
                    }
                }
                .scrollIndicators(.automatic).scrollBounceBehavior(.basedOnSize).frame(height: 340)
            }
            .padding(.horizontal, 34).padding(.top, 6).padding(.bottom, 20)
        } foot: {
            Spacer(minLength: 0)
            Button(store.L("Open the calendar", "Otvori kalendar")) { store.open(store.calendarDay) }.buttonStyle(.frost)
        }
        .task { try? await Task.sleep(for: .seconds(0.3)); typing = true } // the field takes the focus only after the window stands
    }

    private func group(_ title: String, _ list: [Away], _ note: String?) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) { Text(title).font(F.head(16, .semibold)).foregroundStyle(C.lilac).accessibilityAddTraits(.isHeader); if note == nil { Text("\(list.count)").font(F.text(14)).foregroundStyle(C.mist) } }
            if let note { Text(note).font(F.text(15)).foregroundStyle(C.mist) }
            else if list.isEmpty { Text(typed.isEmpty ? store.L("No one is away", "Niko nije odsutan") : store.L("No one with this name", "Nema nikoga sa tim imenom")).font(F.text(15)).foregroundStyle(C.mist) }
            ForEach(Array(list.enumerated()), id: \.offset) { _, a in
                VStack(alignment: .leading, spacing: 3) { Person(name: a.who); Text(a.when).font(F.text(14)).foregroundStyle(C.mist).padding(.leading, 18).fixedSize(horizontal: false, vertical: true) }.accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
    private func close() { withAnimation(.smooth(duration: 0.119)) { store.showAway = false } }
}

extension Away {
    /// "sverko" finds "Šverko". Every typed word has to start a word of the name.
    func matches(_ typed: String) -> Bool {
        func words(_ t: String) -> [String] { t.replacingOccurrences(of: "đ", with: "dj").replacingOccurrences(of: "Đ", with: "Dj").folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).split { !$0.isLetter && !$0.isNumber }.map(String.init) }
        let name = words(who)
        return words(typed).allSatisfy { w in name.contains { $0.hasPrefix(w) } }
    }
}

extension Store {
    /// Without a search, who is away on the day of the brief. With one, everybody on the list with that name, also later.
    func away(_ list: KeyPath<Brief, Lossy<Away>?>, _ typed: String = "") -> [Away] {
        // The English text decides, because both languages have the same people in the same order.
        let e = en?[keyPath: list]?.items ?? [], shown = brief?[keyPath: list]?.items ?? []
        guard let iso = en?.iso, e.count == shown.count else { return [] }
        let search = !typed.trimmingCharacters(in: .whitespaces).isEmpty
        return zip(e, shown).filter { search ? $0.1.matches(typed) : $0.0.isAway(on: iso) }.map(\.1)
    }
    var awayToday: [Away] { away(\.away) }
    /// The day of the brief in Google Calendar.
    var calendarDay: String { "https://calendar.google.com/calendar/r/day/" + (en?.iso ?? "").split(separator: "-").compactMap { Int($0) }.map(String.init).joined(separator: "/") }
}
