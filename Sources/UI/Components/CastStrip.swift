import SwiftUI

/// Horizontal "Cast" row (actor photo + name + character) shown on movie and
/// series detail screens. Renders nothing when there's no cast data.
struct CastStrip: View {
    let cast: [CastMember]

    var body: some View {
        if !cast.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text(tr("Cast")).font(.headline).foregroundStyle(.white)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 14) {
                        ForEach(cast) { m in
                            VStack(spacing: 6) {
                                RemoteImage(url: m.photo, contentMode: .fill, maxPixel: 110) {
                                    ZStack {
                                        Color.darkSurface2
                                        Image(systemName: "person.fill").foregroundStyle(Color.textSecondary)
                                    }
                                }
                                .frame(width: 72, height: 72).clipShape(Circle())
                                Text(m.name).font(.caption).foregroundStyle(.white)
                                    .lineLimit(1).multilineTextAlignment(.center)
                                if !m.character.isEmpty {
                                    Text(m.character).font(.caption2).foregroundStyle(Color.textSecondary)
                                        .lineLimit(1).multilineTextAlignment(.center)
                                }
                            }
                            .frame(width: 82)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }
}
