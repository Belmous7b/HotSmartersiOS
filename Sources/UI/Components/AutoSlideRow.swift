import SwiftUI

/// A horizontal row that glides right → left on its own in an endless loop (the list
/// is drawn twice so it wraps seamlessly). Cards stay tappable, and a sideways drag
/// nudges it by hand. If everything already fits on screen it simply stands still.
struct AutoSlideRow<Item: Identifiable, Card: View>: View {
    let items: [Item]
    let itemWidth: CGFloat
    var spacing: CGFloat = 12
    let height: CGFloat
    /// Points per second.
    var speed: CGFloat = 26
    @ViewBuilder let card: (Item) -> Card

    @State private var start = Date()
    @State private var dragBase: CGFloat = 0
    @State private var dragNow: CGFloat = 0

    var body: some View {
        GeometryReader { geo in
            let stride = itemWidth + spacing
            let total = stride * CGFloat(items.count)
            if items.isEmpty || total <= geo.size.width - 32 {
                HStack(spacing: spacing) { ForEach(items) { card($0) } }
                    .padding(.horizontal, 16)
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { ctx in
                    let travelled = CGFloat(ctx.date.timeIntervalSince(start)) * speed - dragBase - dragNow
                    let r = travelled.truncatingRemainder(dividingBy: total)
                    let x = r < 0 ? r + total : r
                    HStack(spacing: spacing) {
                        ForEach(0..<(items.count * 2), id: \.self) { i in card(items[i % items.count]) }
                    }
                    .fixedSize()
                    .offset(x: 16 - x)
                    .frame(width: geo.size.width, alignment: .leading)
                }
                .clipped()
                .contentShape(Rectangle())
                .simultaneousGesture(
                    DragGesture(minimumDistance: 10)
                        .onChanged { dragNow = $0.translation.width }
                        .onEnded { dragBase += $0.translation.width; dragNow = 0 }
                )
            }
        }
        .frame(height: height)
        .onAppear { start = Date() }
    }
}
