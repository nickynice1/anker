import Foundation
import Citadel
import NIO
import NIOSSH

/// Eine tmux-Sitzung, wie sie `tmux-uebersicht` auf Nova meldet (dieselbe
/// Quelle wie die Serverwahl auf dem NovaBook). Ältere oder neuere Fassungen
/// des Befehls dürfen Felder weglassen oder als Zahl statt Wahrheitswert
/// schicken, deshalb wird jedes Feld nachsichtig gelesen.
struct TmuxSitzung: Codable, Identifiable, Equatable, Hashable {
    var name: String
    var titel: String
    var fenster: Int
    /// Anderswo angehängt (z. B. NovaBook oder ein anderer Tab).
    var offen: Bool
    /// Letzte Aktivität als Unix-Zeit (Uhr des Servers).
    var aktiv: Double
    var arbeitet: Bool
    /// Claude Code wartet auf eine Freigabe.
    var wartet: Bool
    var vorschau: [String]

    var id: String { name }

    enum CodingKeys: String, CodingKey {
        case name, titel, fenster, offen, aktiv, arbeitet, wartet, vorschau
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        titel = (try? c.decode(String.self, forKey: .titel)) ?? name
        if titel.isEmpty { titel = name }
        fenster = (try? c.decode(Int.self, forKey: .fenster)) ?? 1
        offen = Self.wahr(c, .offen)
        aktiv = (try? c.decode(Double.self, forKey: .aktiv)) ?? 0
        arbeitet = Self.wahr(c, .arbeitet)
        wartet = Self.wahr(c, .wartet)
        vorschau = (try? c.decode([String].self, forKey: .vorschau)) ?? []
    }

    private static func wahr(_ c: KeyedDecodingContainer<CodingKeys>, _ k: CodingKeys) -> Bool {
        if let b = try? c.decode(Bool.self, forKey: k) { return b }
        if let i = try? c.decode(Int.self, forKey: k) { return i != 0 }
        return false
    }
}

/// Die ganze Antwort von `tmux-uebersicht`, plus wann sie auf dem Handy
/// angekommen ist -- daraus wird der Uhrversatz zwischen Server und Handy
/// berechnet, damit „vor X Min aktiv“ auch bei falsch gehender Handyuhr stimmt.
struct TmuxUebersicht: Codable, Equatable {
    var zeit: Double
    var sitzungen: [TmuxSitzung]
    var empfangen: Date = Date()

    enum CodingKeys: String, CodingKey { case zeit, sitzungen, empfangen }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        zeit = (try? c.decode(Double.self, forKey: .zeit)) ?? Date().timeIntervalSince1970
        sitzungen = try c.decode([TmuxSitzung].self, forKey: .sitzungen)
        empfangen = (try? c.decode(Date.self, forKey: .empfangen)) ?? Date()
    }

    /// Sekunden seit der letzten Aktivität, in Serverzeit gerechnet.
    func alter(_ s: TmuxSitzung, jetzt: Date = Date()) -> Double {
        let serverJetzt = zeit + jetzt.timeIntervalSince(empfangen)
        return max(0, serverJetzt - s.aktiv)
    }

    // MARK: Zwischenspeicher

    /// Die zuletzt geladene Liste je Server, damit die Übersicht beim Öffnen
    /// sofort etwas zeigt (das Netz im Zug ist langsam) und erst danach frisch
    /// lädt. Nur Namen, Titel und Vorschauzeilen -- nichts Geheimes.
    private static func pfad(für adresse: String) -> URL {
        let ordner = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let sicher = adresse.replacingOccurrences(of: "[^A-Za-z0-9.-]", with: "_", options: .regularExpression)
        return ordner.appendingPathComponent("tmux-uebersicht-\(sicher).json")
    }

    static func ausCache(adresse: String) -> TmuxUebersicht? {
        guard let daten = try? Data(contentsOf: pfad(für: adresse)) else { return nil }
        return try? JSONDecoder().decode(TmuxUebersicht.self, from: daten)
    }

    func inCache(adresse: String) {
        guard let daten = try? JSONEncoder().encode(self) else { return }
        try? daten.write(to: Self.pfad(für: adresse), options: .atomic)
    }
}

/// Holt die Übersicht per SSH-Exec-Kanal, ohne PTY und ohne Terminal. Die
/// Verbindung bleibt offen, solange die Übersicht sichtbar ist, und jede
/// Aktualisierung öffnet darin nur einen neuen Kanal -- das ist viel billiger
/// als jedes Mal eine neue Anmeldung (und schont fail2ban auf dem Server).
actor NovaUebersichtLader {
    static let befehl = "PATH=\"$PATH:/usr/local/bin\" tmux-uebersicht --zeilen 3"

    private let host: Host
    private let geheimnisQuelle: () -> String
    private var client: SSHClient?

    init(host: Host, geheimnisQuelle: @escaping () -> String) {
        self.host = host
        self.geheimnisQuelle = geheimnisQuelle
    }

    func laden() async throws -> TmuxUebersicht {
        if let vorhanden = client, vorhanden.isConnected {
            do {
                return try await abfragen(vorhanden)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                // Verbindung vermutlich still abgerissen (Funkloch, Standby):
                // genau EIN neuer Versuch mit frischer Anmeldung, unten.
                try? await vorhanden.close()
                client = nil
            }
        }
        let neu = try await verbinden()
        client = neu
        return try await abfragen(neu)
    }

    func trennen() async {
        try? await client?.close()
        client = nil
    }

    private func verbinden() async throws -> SSHClient {
        let auth = try SSHConnection.authentifizierung(host: host, geheimnis: geheimnisQuelle())
        var einstellungen = SSHClientSettings(
            host: host.adresse,
            port: host.port,
            authenticationMethod: auth,
            // Wie in SSHConnection: Niklas' eigener Server, ohne Fingerabdruck-Prüfung.
            hostKeyValidator: .acceptAnything()
        )
        einstellungen.connectTimeout = .seconds(20)
        return try await SSHClient.connect(to: einstellungen)
    }

    private func abfragen(_ client: SSHClient) async throws -> TmuxUebersicht {
        let puffer = try await mitZeitlimit(sekunden: 25) {
            try await client.executeCommand(Self.befehl, maxResponseSize: 2_000_000)
        }
        let daten = Data(puffer.readableBytesView)
        do {
            var übersicht = try JSONDecoder().decode(TmuxUebersicht.self, from: daten)
            übersicht.empfangen = Date()
            return übersicht
        } catch {
            throw UebersichtFehler.unlesbar
        }
    }

    private func mitZeitlimit<T: Sendable>(sekunden: Double,
                                           _ arbeit: @escaping @Sendable () async throws -> T) async throws -> T {
        try await withThrowingTaskGroup(of: T.self) { gruppe in
            gruppe.addTask { try await arbeit() }
            gruppe.addTask {
                try await Task.sleep(nanoseconds: UInt64(sekunden * 1_000_000_000))
                throw UebersichtFehler.zeitüberschreitung
            }
            defer { gruppe.cancelAll() }
            guard let ergebnis = try await gruppe.next() else { throw UebersichtFehler.zeitüberschreitung }
            return ergebnis
        }
    }
}

enum UebersichtFehler: LocalizedError {
    case unlesbar
    case zeitüberschreitung

    var errorDescription: String? {
        switch self {
        case .unlesbar: "Antwort von tmux-uebersicht nicht lesbar"
        case .zeitüberschreitung: "Zeitüberschreitung"
        }
    }
}
