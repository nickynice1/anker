import SwiftUI

/// Alle Farben und Schriften der App an einer Stelle, damit nirgendwo eine
/// Literal-Farbe im Code auftaucht. Jede Farbe ist für hell und dunkel
/// getrennt definiert, nicht nur invertiert.
enum Theme {
    // MARK: Farben

    static let accent = Color("AccentAnker")
    static let background = Color("Background")
    static let surface = Color("Surface")
    static let surfaceRaised = Color("SurfaceRaised")
    static let textPrimary = Color("TextPrimary")
    static let textSecondary = Color("TextSecondary")
    static let success = Color("StatusOnline")
    static let warning = Color("StatusConnecting")
    static let danger = Color("StatusOffline")
    static let terminalBackground = Color("TerminalBackground")

    // Sitzungsübersicht (Nova): dieselben Farben wie die Serverwahl auf dem
    // NovaBook. Die App läuft immer dunkel, deshalb nur eine Fassung.
    /// Gold-Akzent, auch Statuspunkt „arbeitet gerade“.
    static let gold = Color(.sRGB, red: 0.945, green: 0.784, blue: 0.478)
    /// Claude wartet auf eine Freigabe -- soll auffallen.
    static let wartet = Color(.sRGB, red: 0.941, green: 0.416, blue: 0.353)
    static let wartetText = Color(.sRGB, red: 0.953, green: 0.627, blue: 0.576)
    /// Woanders angehängt (NovaBook o. Ä.).
    static let offenWoanders = Color(.sRGB, red: 0.498, green: 0.784, blue: 0.663)
    /// Sitzung ruht.
    static let ruht = Color("TextSecondary").opacity(0.55)

    // MARK: Typografie

    static let titleFont = Font.system(.title2, design: .rounded).weight(.semibold)
    static let headlineFont = Font.system(.headline, design: .rounded)
    static let bodyFont = Font.system(.body, design: .default)
    static let monoFont = Font.system(.body, design: .monospaced)
    static let captionFont = Font.system(.caption, design: .default)
    /// Vorschauzeilen der Sitzungsübersicht: klein, gleichbreit.
    static let vorschauFont = Font.system(size: 11, design: .monospaced)

    // MARK: Maße

    static let cornerRadius: CGFloat = 14
    static let cardPadding: CGFloat = 16
    static let spacing: CGFloat = 12
}

/// Status einer Verbindung, mit eigener Farbe und eigenem Symbol — wird an
/// mehreren Stellen gebraucht (Host-Liste, Tab-Leiste, Terminal-Kopfzeile).
enum ConnectionState: Equatable {
    case getrennt
    case verbindet
    case verbunden
    case fehlgeschlagen(String)

    var farbe: Color {
        switch self {
        case .getrennt: Theme.textSecondary
        case .verbindet: Theme.warning
        case .verbunden: Theme.success
        case .fehlgeschlagen: Theme.danger
        }
    }

    var beschriftung: String {
        switch self {
        case .getrennt: "Getrennt"
        case .verbindet: "Verbindet…"
        case .verbunden: "Verbunden"
        case .fehlgeschlagen(let grund): grund
        }
    }
}
