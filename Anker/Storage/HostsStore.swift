import Foundation
import Observation
import CryptoKit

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

    /// Wie `verschieben(von:nach:)`, aber für eine gefilterte Liste (die
    /// Startseite blendet die einzelnen tmux-Einträge aus). Die ausgeblendeten
    /// Einträge rücken nach vorn -- sie stecken in der Übersichtszeile, die
    /// ohnehin oben steht.
    func verschieben(sichtbar: [Host], von quellen: IndexSet, nach ziel: Int) {
        var neu = sichtbar
        neu.move(fromOffsets: quellen, toOffset: ziel)
        let sichtbarIDs = Set(sichtbar.map(\.id))
        let rest = hosts.filter { !sichtbarIDs.contains($0.id) }.sorted { $0.reihenfolge < $1.reihenfolge }
        var rang: [UUID: Int] = [:]
        for (i, host) in (rest + neu).enumerated() { rang[host.id] = i }
        for i in hosts.indices { hosts[i].reihenfolge = rang[hosts[i].id] ?? i }
        speichern()
    }

    // MARK: Sitzungsübersicht

    var sortiert: [Host] { hosts.sorted { $0.reihenfolge < $1.reihenfolge } }

    /// Server mit festen tmux-Einträgen (`tmux attach -t '=…'`), also Nova.
    /// Für jeden davon gibt es oben eine Zeile, die zur Sitzungsübersicht führt.
    var tmuxServer: [String] {
        var gesehen = Set<String>()
        return sortiert.compactMap { host in
            guard host.tmuxSitzung != nil, gesehen.insert(host.adresse).inserted else { return nil }
            return host.adresse
        }
    }

    /// In der Liste ausgeblendet, weil die Übersicht ihn ersetzt: feste
    /// Sitzungseinträge und die leere Shell auf einem tmux-Server. Gelöscht
    /// wird nichts (siehe UUID-Regel bei `vorbelegung()`).
    func vonÜbersichtErsetzt(_ host: Host) -> Bool {
        tmuxServer.contains(host.adresse) && (host.tmuxSitzung != nil || host.startBefehl.isEmpty)
    }

    /// Von diesem Eintrag übernimmt die Übersicht Benutzer, Port und
    /// Anmeldung: am liebsten die leere Shell, sonst irgendein Eintrag dort.
    func basisHost(für adresse: String) -> Host? {
        let dort = sortiert.filter { $0.adresse == adresse }
        return dort.first { $0.startBefehl.isEmpty } ?? dort.first
    }

    /// Kurzname des Servers für Überschriften: „Nova · Shell“ -> „Nova“.
    func anzeigename(für adresse: String) -> String {
        guard let basis = basisHost(für: adresse) else { return adresse }
        if let ende = basis.name.range(of: " · ") {
            return String(basis.name[..<ende.lowerBound])
        }
        return basis.name.isEmpty ? adresse : basis.name
    }

    /// Ein Tab-Eintrag für eine tmux-Sitzung. Gibt es schon einen festen
    /// Eintrag dafür, wird der genommen (gleicher Tab wie bisher). Sonst ein
    /// vorübergehender, nicht gespeicherter Eintrag mit einer aus dem Namen
    /// berechneten ID -- so springt ein zweites Antippen in den offenen Tab.
    func sitzungsHost(adresse: String, sitzung: String?, befehl: String) -> Host? {
        if let sitzung,
           let fest = sortiert.first(where: { $0.adresse == adresse && $0.tmuxSitzung == sitzung }) {
            return fest
        }
        if sitzung == nil, let shell = sortiert.first(where: { $0.adresse == adresse && $0.startBefehl.isEmpty }) {
            return shell
        }
        guard var host = basisHost(für: adresse) else { return nil }
        let schlüssel = "\(adresse)|\(sitzung ?? "")"
        host.id = Self.stabileID(schlüssel)
        host.name = "\(anzeigename(für: adresse)) · \(sitzung ?? "Shell")"
        host.startBefehl = befehl
        return host
    }

    private static func stabileID(_ text: String) -> UUID {
        var b = Array(SHA256.hash(data: Data(("anker-sitzung|" + text).utf8)).prefix(16))
        b[6] = (b[6] & 0x0F) | 0x50  // Version 5 (namensbasiert)
        b[8] = (b[8] & 0x3F) | 0x80
        return UUID(uuid: (b[0], b[1], b[2], b[3], b[4], b[5], b[6], b[7],
                           b[8], b[9], b[10], b[11], b[12], b[13], b[14], b[15]))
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
