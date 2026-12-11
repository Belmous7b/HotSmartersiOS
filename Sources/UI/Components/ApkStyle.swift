import SwiftUI

// Shared building blocks that reproduce the APK's settings/account look:
// a back-arrow top bar, section headers with a dark-red icon tile, rows with a
// soft icon tile, red outlined value pills, and translucent rounded cards.

/// APK page top bar: ← and a bold title.
struct ApkTopBar: View {
    let title: String
    let onBack: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            Button(action: onBack) {
                Image(systemName: "arrow.left").font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(.white).frame(width: 40, height: 40).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Text(title).font(.system(size: 22, weight: .bold)).foregroundStyle(.white).lineLimit(1)
            Spacer()
        }
        .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 6)
    }
}

/// Section header: a dark-red rounded tile holding a white icon, then the title.
struct ApkSectionHeader: View {
    let icon: String
    let title: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 14, weight: .bold)).foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .background(Color(hex: 0x3A0B13), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            Text(title).font(.system(size: 18, weight: .bold)).foregroundStyle(.white)
        }
        .padding(.bottom, 10)
    }
}

/// Soft square tile with an icon, used at the start of a settings row.
struct ApkIconTile: View {
    let icon: String

    var body: some View {
        Image(systemName: icon).font(.system(size: 15, weight: .semibold))
            .foregroundStyle(.white.opacity(0.85))
            .frame(width: 34, height: 34)
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}

/// Current value of a picker row: red outlined pill + chevron.
struct ApkValuePill: View {
    let text: String

    var body: some View {
        HStack(spacing: 10) {
            Text(text).font(.system(size: 14, weight: .bold)).foregroundStyle(.white).lineLimit(1)
                .padding(.horizontal, 12).padding(.vertical, 5)
                .background(Color.hotRed.opacity(0.18), in: Capsule())
                .overlay(Capsule().stroke(Color.hotRed.opacity(0.85), lineWidth: 1))
            Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.textSecondary)
        }
    }
}

/// APK empty state: a dark disc with a crimson rim and glow holding a solid red
/// icon, then a bold title and a softer hint.
struct ApkEmptyState: View {
    let icon: String
    let title: String
    var subtitle: String = ""

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                Circle().fill(RadialGradient(colors: [Color.hotRed.opacity(0.28), .clear], center: .center, startRadius: 30, endRadius: 80))
                    .frame(width: 160, height: 160)
                Circle().fill(Color(hex: 0x1C1A1E))
                    .frame(width: 96, height: 96)
                    .overlay(Circle().stroke(Color.hotRed.opacity(0.45), lineWidth: 1.5))
                Image(systemName: icon).font(.system(size: 34, weight: .bold)).foregroundStyle(Color.hotRed)
            }
            .frame(height: 120)
            Text(title).font(.system(size: 18, weight: .bold)).foregroundStyle(.white).padding(.top, 10)
            if !subtitle.isEmpty {
                Text(subtitle).font(.system(size: 14)).foregroundStyle(Color.textSecondary)
                    .multilineTextAlignment(.center).padding(.horizontal, 32)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension View {
    /// APK card surface: translucent dark fill, large radius, hairline rim.
    func apkCard(cornerRadius: CGFloat = 18) -> some View {
        self
            .background(Color(hex: 0x16161A).opacity(0.78))
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).stroke(Color.white.opacity(0.07), lineWidth: 1))
    }
}
