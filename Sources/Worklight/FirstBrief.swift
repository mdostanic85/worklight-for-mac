import SwiftUI

/// The page before there is any brief. The card under the ring shows what is read now, so here stands only what the person needs to know.
struct FirstBrief: View {
    var working: Bool
    @Environment(Store.self) private var store
    @Environment(\.measures) private var m
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 8) {
                Text(working ? "Making your first brief" : "Your first brief").font(F.head(32)).kerning(-0.4)
                Text(working ? "Worklight reads everything for the first time, so this one takes the longest. You can close the window or do something else. Worklight tells you when it is ready." : "Worklight reads your sources and puts your day in order. Nothing is changed in them.").font(F.text(17)).foregroundStyle(C.mist).fixedSize(horizontal: false, vertical: true)
            }
            if !working { Button("Make my first brief") { store.read(.build) }.buttonStyle(GlassButton(look: .ice, height: 52, side: 28)) }
        }
        .padding(m.pad).padding(.top, working ? 60 : 0).frame(maxWidth: .infinity, alignment: .leading).glass(36).appear(.grow)
    }
}
