import SwiftUI

struct MenuBarIcon: View {
    @Environment(Store.self) private var store
    static let image: NSImage = {
        let i = NSImage(size: .init(width: 18, height: 14), flipped: true) { _ in
            let p = NSBezierPath(); p.move(to: .init(x: 1.8, y: 2.5)); p.line(to: .init(x: 5.6, y: 11.8)); p.line(to: .init(x: 9, y: 4.6)); p.line(to: .init(x: 12.4, y: 11.8)); p.line(to: .init(x: 16.2, y: 2.5))
            p.lineWidth = 2; p.lineCapStyle = .round; p.lineJoinStyle = .round; NSColor.black.setStroke(); p.stroke(); return true
        }
        i.isTemplate = true; return i
    }()
    var body: some View { HStack(spacing: 4) { Image(nsImage: Self.image); if !store.questions.isEmpty { Text("\(store.questions.count)") } }.accessibilityLabel("Worklight") }
}

struct MenuBarPanel: View {
    @Environment(Store.self) private var store
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 4) { Text(store.brief?.dateLabel ?? "Worklight").font(F.head(18)); Text(status).font(F.text(13)).foregroundStyle(C.mist) }
                Spacer()
                if let j = store.reader { Button(store.L("Stop", "Zaustavi")) { store.stopSync(j) }.buttonStyle(.frost) } else { Button { store.sync() } label: { Label("Sync", systemImage: "arrow.clockwise") }.buttonStyle(.frost) }
            }.padding(.bottom, 12)
            ForEach(store.jobs) { j in
                line
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 12) {
                        if j.ask != nil { Image(systemName: "questionmark.circle").font(.system(size: 19)).foregroundStyle(C.amber) } else { Spinner(size: 20) }
                        VStack(alignment: .leading, spacing: 4) { Text(j.task?.title ?? j.card.flatMap(store.title(of:)) ?? (j.kind == .send ? store.L("Sending your message", "Šaljem tvoju poruku") : j.kind == .projects ? store.L("Looking for your projects", "Tražim tvoje projekte") : j.kind == .build ? store.L("Making today's brief", "Pravim brief") : store.L("Syncing your sources", "Čitam izvore"))).font(F.head(15)).lineLimit(1); Text(j.ask != nil ? store.L("Needs your answer", "Čeka tvoj odgovor") : (j.task.map { $0.act.map { store.sr ? $0.sr : $0.en } ?? store.L("Claude is thinking", "Claude razmišlja") } ?? j.now.map { store.sr ? $0.titleSr : $0.title } ?? "")).lineLimit(1).font(F.text(13)).foregroundStyle(j.ask != nil ? C.amber : C.mist) }
                        Spacer(minLength: 6)
                        if j.ask != nil { Button(store.L("Answer", "Odgovori")) { show(j) }.buttonStyle(.ice) } else if j.task != nil { Button(store.L("Open", "Otvori")) { show(j) }.buttonStyle(.quiet) }
                    }
                    if j.ask == nil, j.task == nil { WorkBar(value: j.progress, height: 6) }
                }.padding(.vertical, 12)
            }
            if let c = store.openCards(week: false, all: true).first { line; Button { store.openCard = c.id; show(nil) } label: { row("star", c.title, store.L("Main task", "Glavni zadatak")) }.buttonStyle(Bare()) }
            if let m = next { line; row("calendar", m.title, store.L("Next meeting, \(m.time)", "Sledeći sastanak, \(m.time)")) }
            line
            HStack(spacing: 2) {
                Button(store.L("Open Worklight", "Otvori Worklight")) { show(nil) }.buttonStyle(.quiet)
                Spacer()
                Button(store.L("Settings", "Podešavanja")) { show(nil); store.showSettings(true) }.buttonStyle(.quiet)
                Button(store.L("Quit", "Zatvori")) { NSApp.terminate(nil) }.buttonStyle(.quiet)
            }.padding(.horizontal, -10).padding(.top, 8)
        }
        .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 10).frame(width: 390).background(C.graphite.opacity(0.92)).foregroundStyle(C.ink).preferredColorScheme(.dark)
    }

    private var line: some View { Rectangle().fill(C.line.opacity(0.14)).frame(height: 1) }
    private var status: String { let all = store.cards(week: false, all: true).count, done = store.finishedCards(week: false, all: true).count; return store.L("\(done) of \(all) done", "\(done) od \(all) gotovo") }
    private var next: Meeting? { guard !store.isOld else { return nil }; let f = DateFormatter(); f.dateFormat = "HH:mm"; let now = f.string(from: Date()); return store.brief?.meetings?.items.first { $0.time > now } }
    private func row(_ icon: String, _ t: String, _ s: String) -> some View { HStack(spacing: 12) { Image(systemName: icon).font(.system(size: 17)).foregroundStyle(C.lilac).frame(width: 20); VStack(alignment: .leading, spacing: 4) { Text(t).font(F.head(15)).lineLimit(1); Text(s).font(F.text(13)).foregroundStyle(C.mist) }; Spacer(minLength: 0) }.padding(.vertical, 11) }
    private func show(_ j: Job?) {
        if j?.task != nil { store.showWork(j) } else if let id = j?.card { store.page = .today; store.week = store.brief?.top?.items.contains { $0.id == id } != true; store.openCard = id }
        openWindow(id: "main"); NSApp.activate()
    }
}
