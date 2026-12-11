import SwiftUI

/// One-line text that slides sideways to reveal the rest of a name that doesn't fit
/// (like the APK's marquee rows). Short names just sit still.
struct MarqueeText: View {
    let text: String
    var font: Font = .system(size: 14)
    var color: Color = .white
    /// Points per second.
    var speed: CGFloat = 32

    @State private var textWidth: CGFloat = 0
    @State private var boxWidth: CGFloat = 0
    @State private var offset: CGFloat = 0

    private var overflow: CGFloat { max(textWidth - boxWidth, 0) }
    private let gap: CGFloat = 36

    private var label: some View {
        Text(text).font(font).foregroundStyle(color).lineLimit(1).fixedSize(horizontal: true, vertical: false)
    }

    var body: some View {
        // A hidden one-line base sets the row height and takes exactly the width
        // offered; the real (unwrapped) text rides in an overlay, so a long name can
        // never push the row wider than its column.
        Text(" ").font(font).lineLimit(1).hidden()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(GeometryReader { g in
                Color.clear
                    .onAppear { boxWidth = g.size.width }
                    .onChange(of: g.size.width) { boxWidth = $0 }
            })
            .overlay(alignment: .leading) {
                // Two copies with a gap: sliding by one copy's width loops seamlessly,
                // always right → left (never back and forth).
                HStack(spacing: gap) {
                    label
                        .background(GeometryReader { g in
                            Color.clear
                                .onAppear { textWidth = g.size.width }
                                .onChange(of: g.size.width) { textWidth = $0 }
                        })
                    if overflow > 4 { label }
                }
                .fixedSize()
                .offset(x: offset)
            }
            .clipped()
            .task(id: "\(text)|\(Int(textWidth))|\(Int(boxWidth))") { await run() }
    }

    private func run() async {
        var t = Transaction(); t.disablesAnimations = true
        withTransaction(t) { offset = 0 }
        guard overflow > 4 else { return }
        try? await Task.sleep(nanoseconds: 1_200_000_000)
        if Task.isCancelled { return }
        let distance = textWidth + gap
        withAnimation(.linear(duration: Double(distance / speed)).repeatForever(autoreverses: false)) {
            offset = -distance
        }
    }
}
