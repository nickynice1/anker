import Foundation

/// Wie sich ein Host anmeldet. Das Geheimnis selbst (Passwort oder privater
/// Schlüssel) steht NIE in dieser Struktur — nur ein Verweis auf den
/// Schlüsselbund-Eintrag. Siehe `KeychainStore`.
enum AuthArt: String, Codable, CaseIterable, Identifiable {
    case passwort
    case schluessel
    /// Der eigene Schlüssel dieses Handys (siehe `GeraeteSchluessel`). Kein
    /// Geheimnis pro Host nötig: Der öffentliche Teil wird einmal auf den
    /// Servern eingetragen, danach melden sich alle Hosts damit an.
    case geraet

    var id: String { rawValue }

    var beschriftung: String {
        switch self {
        case .passwort: "Passwort"
        case .schluessel: "SSH-Schlüssel"
        case .geraet: "Handy-Schlüssel"
        }
    }
}

/// Ein gespeicherter Server. Alles hier ist unkritisch und darf in einer
/// normalen Datei liegen — das Geheimnis liegt getrennt im Schlüsselbund,
/// adressiert über `id`.
struct Host: Identifiable, Codable, Equatable, Hashable {
    var id: UUID = UUID()
    var name: String
    var adresse: String
    var port: Int = 22
    var benutzer: String
    var authArt: AuthArt = .passwort
    /// Wird direkt nach dem Verbinden gesendet, z. B. `tmux attach -t main || tmux new -s main`.
    /// Leer heißt: keiner, man landet direkt in der normalen Shell.
    var startBefehl: String = ""
    /// Reihenfolge in der Liste, frei einstellbar.
    var reihenfolge: Int = 0

    static func leer() -> Host {
        Host(name: "", adresse: "", benutzer: "root")
    }

    /// Fertige Vorlage: Shell direkt in eine tmux-Sitzung attachen, neu
    /// anlegen falls noch keine läuft. Das ist der Normalfall, den Niklas
    /// wollte.
    static let tmuxStandardBefehl = "tmux attach -t main || tmux new -s main"

    /// In eine bestimmte, schon laufende tmux-Sitzung springen. `=` heißt:
    /// nur genau dieser Name -- ohne würde `-t afcv` auch `afcv+` treffen.
    static func tmuxBefehl(_ sitzung: String) -> String {
        let n = shellSicher(sitzung)
        return "tmux attach -t '=\(n)' || tmux new -s '\(n)'"
    }

    /// Neue Sitzung anlegen oder, falls es sie schon gibt, hineinspringen.
    static func tmuxNeuBefehl(_ sitzung: String) -> String {
        "tmux new -A -s '\(shellSicher(sitzung))'"
    }

    /// Für den Einsatz zwischen einfachen Anführungszeichen. Bei normalen
    /// Namen ändert sich nichts -- wichtig, weil `HostsStore` Dubletten über
    /// den genauen Befehlstext erkennt.
    static func shellSicher(_ text: String) -> String {
        text.replacingOccurrences(of: "'", with: "'\\''")
    }

    /// Ob dieser Eintrag in eine bestimmte tmux-Sitzung springt (die festen
    /// Nova-Vorbelegungen) -- und wenn ja, in welche.
    var tmuxSitzung: String? {
        let anfang = "tmux attach -t '="
        guard startBefehl.hasPrefix(anfang) else { return nil }
        let rest = startBefehl.dropFirst(anfang.count)
        guard let ende = rest.firstIndex(of: "'") else { return nil }
        return String(rest[..<ende])
    }
}
