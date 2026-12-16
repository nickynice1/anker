import Foundation
import Observation

/// Hält die Host-Liste im Speicher und auf der Platte (als JSON, ohne
/// Geheimnisse) und reicht Passwort/Schlüssel getrennt an den Schlüsselbund
/// weiter. `@Observable` statt `ObservableObject`, damit SwiftUI nur die
/// Ansichten neu zeichnet, die wirklich ein geändertes Feld lesen.
@Observable
final class HostsStore {
    private(set) var hosts: [Host] = []

    private let dateiPfad: URL = {
        let ordner = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
        return ordner.appendingPathComponent("hosts.json")
    }()

    init() {
        laden()
        vorbelegungErgänzen()
    }

    /// Bringt neue Vorbelegungen auch in eine schon eingerichtete App, ohne
    /// etwas an vorhandenen Einträgen zu ändern. Jede Vorbelegung hat eine
    /// feste ID und wird genau einmal angeboten: Was du danach löschst, kommt
    /// nicht wieder. Gibt es schon einen Eintrag mit derselben Adresse und
    /// demselben Startbefehl, wird keine Dublette angelegt.
    private func vorbelegungErgänzen() {
        let merkKey = "vorbelegteHostIDs"
        var erledigt = Set(UserDefaults.standard.stringArray(forKey: merkKey) ?? [])
        var geändert = false
        for var vorlage in Self.vorbelegung() where !erledigt.contains(vorlage.id.uuidString) {
            erledigt.insert(vorlage.id.uuidString)
            let schonDa = hosts.contains {
                $0.id == vorlage.id
                    || ($0.adresse == vorlage.adresse && $0.startBefehl == vorlage.startBefehl)
            }
            if schonDa { continue }
            vorlage.reihenfolge = (hosts.map(\.reihenfolge).max() ?? -1) + 1
            hosts.append(vorlage)
            geändert = true
        }
        UserDefaults.standard.set(Array(erledigt), forKey: merkKey)
        if geändert { speichern() }
    }

    // MARK: Lesen/Schreiben

    private func laden() {
        guard let daten = try? Data(contentsOf: dateiPfad) else { return }
        hosts = (try? JSONDecoder().decode([Host].self, from: daten)) ?? []
    }

    private func speichern() {
        guard let daten = try? JSONEncoder().encode(hosts) else { return }
        try? daten.write(to: dateiPfad, options: .atomic)
    }

    // MARK: Pflegen

    func hinzufügen(_ host: Host, geheimnis: String) {
        var host = host
        host.reihenfolge = (hosts.map(\.reihenfolge).max() ?? -1) + 1
        hosts.append(host)
        speichern()
        if host.authArt != .geraet {
            try? KeychainStore.speichern(geheimnis, für: host.id.uuidString)
        }
    }

    func aktualisieren(_ host: Host, geheimnis: String?) {
        guard let index = hosts.firstIndex(where: { $0.id == host.id }) else { return }
        hosts[index] = host
        speichern()
        if let geheimnis, !geheimnis.isEmpty {
            try? KeychainStore.speichern(geheimnis, für: host.id.uuidString)
        }
    }

    func entfernen(_ host: Host) {
        hosts.removeAll { $0.id == host.id }
        speichern()
        KeychainStore.löschen(host.id.uuidString)
    }

    func geheimnis(für host: Host) -> String {
        (try? KeychainStore.lesen(host.id.uuidString)) ?? nil ?? ""
    }

    func verschieben(von quellen: IndexSet, nach ziel: Int) {
        hosts.move(fromOffsets: quellen, toOffset: ziel)
        for (i, _) in hosts.enumerated() { hosts[i].reihenfolge = i }
        speichern()
    }

    /// Die Server, die von Anfang an da sein sollen, alle mit dem
    /// Handy-Schlüssel. Auf dem Nova-Server ein Eintrag je tmux-Sitzung, damit
    /// jede Sitzung ihren eigenen Tab hat. Die IDs sind fest und dürfen sich
    /// nie ändern (sonst käme ein gelöschter Eintrag zurück).
    private static func vorbelegung() -> [Host] {
        let nova = "51.83.66.212"
        func eintrag(_ id: String, _ name: String, _ adresse: String, _ befehl: String) -> Host {
            Host(
                id: UUID(uuidString: id)!,
                name: name,
                adresse: adresse,
                benutzer: "root",
                authArt: .geraet,
                startBefehl: befehl
            )
        }
        return [
            eintrag("A11CE000-0000-4000-8000-000000000001", "Nova · nova", nova, Host.tmuxBefehl("nova")),
            eintrag("A11CE000-0000-4000-8000-000000000002", "Nova · folia", nova, Host.tmuxBefehl("folia")),
            eintrag("A11CE000-0000-4000-8000-000000000003", "Nova · casino", nova, Host.tmuxBefehl("casino")),
            eintrag("A11CE000-0000-4000-8000-000000000004", "Nova · afvd+", nova, Host.tmuxBefehl("afvd+")),
            eintrag("A11CE000-0000-4000-8000-000000000005", "Nova · afcv", nova, Host.tmuxBefehl("afcv")),
            eintrag("A11CE000-0000-4000-8000-000000000006", "Nova · afcv+", nova, Host.tmuxBefehl("afcv+")),
            eintrag("A11CE000-0000-4000-8000-000000000008", "Nova · earth300", nova,
                    Host.tmuxBefehl("earth300") + " -c /root/earth300"),
            eintrag("A11CE000-0000-4000-8000-000000000009", "Nova · playbook", nova,
                    Host.tmuxBefehl("playbook") + " -c /root/playbook"),
            eintrag("A11CE000-0000-4000-8000-00000000000A", "Nova · bms", nova, Host.tmuxBefehl("bms")),
            eintrag("A11CE000-0000-4000-8000-00000000000B", "Nova · ticker", nova, Host.tmuxBefehl("ticker")),
            eintrag("A11CE000-0000-4000-8000-000000000007", "Nova · Shell", nova, ""),
            eintrag("A11CE000-0000-4000-8000-000000000010", "earth", "145.239.232.109", Host.tmuxStandardBefehl),
            eintrag("A11CE000-0000-4000-8000-000000000020", "CX33", "178.104.241.55", ""),
        ]
    }
}
