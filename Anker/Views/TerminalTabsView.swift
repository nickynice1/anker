import SwiftUI

/// Die Leiste oben: links die Startseite („Sitzungen“), dann eine Kachel je
/// offener Verbindung, rechts der Knopf zur Serververwaltung. Darunter
/// wechselt der sichtbare Bereich zur ausgewählten Sitzung -- alle anderen
/// bleiben im Speicher und damit verbunden, nicht neu aufgebaut.
///
/// Startseite ist die Sitzungsübersicht von Nova (wie die Serverwahl auf dem
/// NovaBook), ohne Umweg über eine Serverliste. Nur wenn es keinen Server mit
/// festen tmux-Einträgen gibt (Erststart), steht dort die Serverliste.
struct TerminalTabsView: View {
    @Bindable var sitzungen: SessionsManager
    @Bindable var hosts: HostsStore
    @State private var hostListeZeigen = false
    @State private var bearbeiteterHost: Host?

    /// Startseite sichtbar: kein Tab offen oder bewusst „Sitzungen“ gewählt.
    private var startseiteAktiv: Bool {
        guard let id = sitzungen.ausgewählteID else { return true }
        return !sitzungen.offeneVerbindungen.contains { $0.host.id == id }
    }

    var body: some View {
        VStack(spacing: 0) {
            tabLeiste

            ZStack {
                // ALLE offenen Tabs bleiben dauerhaft aufgebaut, nicht nur der
                // sichtbare -- vorher riss ein Tab-Wechsel die Terminal-Ansicht
                // jedes Mal ab und neu auf (`.id` auf nur EINER Ansicht), was
                // den schon gezeichneten Bildschirminhalt wegwarf. Das sah wie
                // ein Verbindungsabbruch aus, obwohl die SSH-Sitzung im
                // Hintergrund die ganze Zeit weiterlief.
                ForEach(sitzungen.offeneVerbindungen, id: \.host.id) { verbindung in
                    let istAktiv = sitzungen.ausgewählteID == verbindung.host.id
                    TerminalSessionView(verbindung: verbindung, istAktiv: istAktiv)
                        .opacity(istAktiv ? 1 : 0)
                        .allowsHitTesting(istAktiv)
                }
                if startseiteAktiv {
                    startseite
                }
            }
        }
        .background(Theme.terminalBackground)
        .sheet(isPresented: $hostListeZeigen) {
            HostListView(hosts: hosts) { host, geheimnisVon in
                sitzungen.öffnen(host, hosts: hosts, geheimnisVon: geheimnisVon)
                hostListeZeigen = false
            }
        }
        .sheet(item: $bearbeiteterHost) { host in
            HostEditView(hosts: hosts, host: host)
        }
    }

    private var tabLeiste: some View {
        HStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    if !sitzungen.offeneVerbindungen.isEmpty {
                        StartKachel(istAktiv: startseiteAktiv) {
                            sitzungen.ausgewählteID = nil
                        }
                    }
                    ForEach(sitzungen.offeneVerbindungen, id: \.host.id) { verbindung in
                        TabKachel(
                            verbindung: verbindung,
                            istAktiv: sitzungen.ausgewählteID == verbindung.host.id
                        ) {
                            sitzungen.ausgewählteID = verbindung.host.id
                        } schließen: {
                            sitzungen.schließen(verbindung)
                        }
                    }
                }
                .padding(.leading, Theme.cardPadding)
            }

            // Übrige Server (earth, CX33 …) und die Verwaltung: unauffällig rechts.
            Button { hostListeZeigen = true } label: {
                Image(systemName: "server.rack")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 34, height: 34)
                    .background(Theme.surfaceRaised, in: Circle())
            }
            .accessibilityLabel("Server")
            .padding(.trailing, Theme.cardPadding)
        }
        .padding(.vertical, 8)
        .background(Theme.surface)
    }

    /// Die Startseite: auf Nova direkt die Sitzungsübersicht. Antippen einer
    /// Sitzung öffnet einen Tab; über „Sitzungen“ oben geht es zurück.
    @ViewBuilder private var startseite: some View {
        if let adresse = hosts.tmuxServer.first {
            NavigationStack {
                NovaUebersichtView(hosts: hosts, adresse: adresse) { host, geheimnisVon in
                    sitzungen.öffnen(host, hosts: hosts, geheimnisVon: geheimnisVon)
                }
            }
            .background(Theme.background)
        } else if hosts.hosts.isEmpty {
            leerAnsicht
                .background(Theme.terminalBackground)
        } else {
            List {
                ForEach(hosts.sortiert) { host in
                    HostZeile(host: host) {
                        sitzungen.öffnen(host, hosts: hosts)
                    } bearbeiten: {
                        bearbeiteterHost = host
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Theme.terminalBackground)
        }
    }

    private var leerAnsicht: some View {
        VStack(spacing: Theme.spacing) {
            Image(systemName: "terminal")
                .font(.system(size: 40))
                .foregroundStyle(Theme.textSecondary)
            Text("Noch kein Server angelegt")
                .font(Theme.headlineFont)
                .foregroundStyle(Theme.textPrimary)
            Button("Server anlegen") { hostListeZeigen = true }
                .buttonStyle(.borderedProminent)
                .tint(Theme.accent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Die erste Kachel der Leiste: zurück zur Sitzungsübersicht.
private struct StartKachel: View {
    let istAktiv: Bool
    let auswählen: () -> Void

    var body: some View {
        Button(action: auswählen) {
            Image(systemName: "square.grid.2x2")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(istAktiv ? Theme.gold : Theme.textSecondary)
                .frame(width: 34, height: 34)
                .background(
                    RoundedRectangle(cornerRadius: 10)
                        .fill(istAktiv ? Theme.surfaceRaised : Color.clear)
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Sitzungen")
    }
}

private struct TabKachel: View {
    let verbindung: SSHConnection
    let istAktiv: Bool
    let auswählen: () -> Void
    let schließen: () -> Void

    /// Direkt gelesen, nicht mehr über einen eigenen `AsyncStream`-Leser --
    /// der lief gleichzeitig mit dem in `TerminalSessionView` um dieselben
    /// Meldungen, und ein `AsyncStream` liefert jedes Element an nur EINEN
    /// Leser. Siehe `VerbindungsZustand` in SSHConnection.swift.
    private var zustand: ConnectionState { verbindung.beobachtbar.wert }

    /// „Nova · afcv“ -> „afcv“: Der Server steht ohnehin fest, nur die
    /// Sitzung zählt.
    private var kurzname: String {
        let name = verbindung.host.name
        guard let trenner = name.range(of: " · ") else { return name }
        return String(name[trenner.upperBound...])
    }

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(zustand.farbe).frame(width: 7, height: 7)
            if let sitzung = verbindung.host.tmuxSitzung {
                SitzungsLogo(name: sitzung, größe: 18)
            }
            Text(kurzname)
                .font(Theme.bodyFont.weight(istAktiv ? .semibold : .regular))
                .lineLimit(1)
            Button(action: schließen) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .foregroundStyle(istAktiv ? Theme.textPrimary : Theme.textSecondary)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(istAktiv ? Theme.surfaceRaised : Color.clear)
        )
        .onTapGesture(perform: auswählen)
    }
}
