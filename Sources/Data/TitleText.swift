import SwiftUI

/// Display helper for provider titles / category names — a port of the APK's
/// `TitleText.kt`. Providers prefix names with a language tag ("EN - Dune",
/// "|FR| Lupin", "MULTI - NETFLIX SERIES"); for DISPLAY ONLY that becomes a small
/// badge ("EN") plus the clean title. Only known UPPERCASE codes followed by a
/// separator count, so real titles ("UFC: Fight Night", "AIR") are never altered.
struct DisplayTitle {
    let tag: String?
    let title: String

    private static let codes: Set<String> = [
        "AR", "EN", "FR", "DE", "ES", "IT", "TR", "NL", "PT", "RU", "PL", "SE", "NO", "DK",
        "FI", "GR", "AL", "RO", "BG", "HU", "CZ", "SK", "HR", "RS", "BA", "MK", "SI", "UA",
        "IN", "PK", "AF", "IR", "FA", "KU", "KR", "JP", "CN", "TH", "VN", "PH", "ID", "MY",
        "UK", "US", "CA", "AU", "BR", "MX", "LAT", "LA", "MA", "DZ", "TN", "LY", "EG", "SA",
        "AE", "QA", "KW", "IQ", "SY", "LB", "JO", "PS", "SO", "ET", "NG", "ZA", "EX", "EXYU",
        "AM", "AZ", "GE", "HE", "IL", "BD", "LK", "NP", "KZ", "UZ", "CH", "AT", "BE", "IE",
        "VOSTFR", "MULTI", "ENG", "ARA", "FRE", "GER", "SPA", "ITA", "TUR", "HIN",
    ]

    private static let regex = try? NSRegularExpression(
        pattern: #"^\s*[\[(|]?\s*([A-Za-z]{2,6})((?:[-\s][A-Za-z0-9+]{1,4})?)\s*([\])|])?\s*([-|:•–]\s*)?(.+)$"#)

    static func of(_ raw: String) -> DisplayTitle {
        let plain = DisplayTitle(tag: nil, title: raw.trimmingCharacters(in: .whitespaces))
        let ns = raw as NSString
        guard let re = regex,
              let m = re.firstMatch(in: raw, range: NSRange(location: 0, length: ns.length)) else { return plain }
        func group(_ i: Int) -> String {
            let r = m.range(at: i)
            return r.location == NSNotFound ? "" : ns.substring(with: r)
        }
        let rawCode = group(1)
        let code = rawCode.uppercased()
        let closer = group(3), sep = group(4)
        let rest = group(5).trimmingCharacters(in: .whitespaces)
        if rawCode != code || !codes.contains(code) || (closer.isEmpty && sep.isEmpty) || rest.isEmpty { return plain }
        return DisplayTitle(tag: code, title: rest)
    }
}

/// "Movies;Religious" → "Movies · Religious", doubled spaces removed (display only).
func prettyCategory(_ raw: String) -> String {
    var t = raw.replacingOccurrences(of: #"\s*;+\s*"#, with: " · ", options: .regularExpression)
    t = t.replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
    t = t.trimmingCharacters(in: CharacterSet(charactersIn: "· ;,").union(.whitespaces))
    return t.isEmpty ? raw.trimmingCharacters(in: .whitespaces) : t
}

/// Sports / fight-night content (kept out of Home's hero and "Latest added").
enum SportsFilter {
    private static let categoryWords = ["SPORT", "SPT", "UFC", "WWE", "AEW", "BOXING", "BOXE", "PPV", "FIGHT",
                                        "MMA", "WRESTL", "FOOTBALL", "SOCCER", "NBA", "NFL", "NHL", "MLB",
                                        "FORMULA", "F1", "MOTOGP", "RACING", "CRICKET", "TENNIS", "GOLF",
                                        "DAZN", "RUGBY", "EVENT"]
    private static let titleWords = ["UFC", "WWE", "AEW", "FIGHT NIGHT", "PPV", " VS ", " VS. ", "BOXING",
                                     "WRESTLEMANIA", "SMACKDOWN", "MONDAY NIGHT RAW", "GRAND PRIX"]

    static func isSportsCategory(_ name: String) -> Bool {
        let u = " " + name.uppercased() + " "
        return categoryWords.contains { w in
            w.count <= 3 ? u.range(of: "[^A-Z]\(w)[^A-Z]", options: .regularExpression) != nil : u.contains(w)
        }
    }

    static func isSportsTitle(_ name: String) -> Bool {
        let u = " " + name.uppercased() + " "
        return titleWords.contains { u.contains($0) }
    }
}

/// Small crimson language badge ("EN", "MULTI") shown before a title.
struct LangTagChip: View {
    let tag: String
    var size: CGFloat = 11
    var body: some View {
        Text(tag).font(.system(size: size, weight: .bold)).foregroundStyle(.white)
            .padding(.horizontal, 5).padding(.vertical, 1)
            .background(Color.hotRed.opacity(0.85), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
    }
}
