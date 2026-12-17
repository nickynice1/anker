import Foundation
import Observation

/// Hält die gerade offenen Tabs auseinander von der gespeicherten Host-
/// Liste. Ein Host kann null, eine oder (theoretisch) mehrere offene
/// Verbindungen haben — in der Praxis meist eine.
@Observable
@MainActor
final class SessionsManager {
    private(set) var offeneVerbindungen: [SSHConnection] = []
    var ausgewählteID: UUID?

    /// `hosts` wird gebraucht, um das Geheimnis bei JEDEM Verbindungsversuch
    /// frisch aus dem Schlüsselbund zu lesen (siehe `SSHConnection`s eigene
    /// Erklärung dazu), nicht nur einmal beim ersten Öffnen des Tabs.
    ///
    /// `geheimnisVon`: Für vorübergehende Einträge aus der Sitzungsübersicht,
    /// die selbst nichts im Schlüsselbund haben -- dann gilt das Geheimnis
    /// des Eintrags, von dem sie abgeleitet sind.
    func öffnen(_ host: Host, hosts: HostsStore, geheimnisVon: Host? = nil) {
        if let bestehende = offeneVerbindungen.first(where: { $0.host.id == host.id }) {
            ausgewählteID = bestehende.host.id
            return
        }
        let verbindung = SSHConnection(host: host, geheimnisQuelle: { [weak hosts] in
            hosts?.geheimnis(für: geheimnisVon ?? host) ?? ""
        })
        offeneVerbindungen.append(verbindung)
        ausgewählteID = host.id
    }

    func schließen(_ verbindung: SSHConnection) {
        Task { await verbindung.trennen() }
        offeneVerbindungen.removeAll { $0.host.id == verbindung.host.id }
        if ausgewählteID == verbindung.host.id {
            ausgewählteID = offeneVerbindungen.last?.host.id
        }
    }
}
