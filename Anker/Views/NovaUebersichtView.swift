import SwiftUI

/// Die Zeile in der Server-Liste, die für einen ganzen tmux-Server steht
/// (Nova) und zur Sitzungsübersicht führt. Ersetzt in der Liste die vielen
/// einzelnen „Nova · …“-Einträge.
struct TmuxServerZeile: View {
    let name: String
    let adresse: String

    var body: some View {
        HStack(spacing: Theme.spacing) {
            SitzungsLogo(name: name.lowercased(), größe: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .font(Theme.headlineFont)
                    .foregroundStyle(Theme.textPrimary)
                Text("Sitzungen mit Vorschau")
                    .font(Theme.captionFont)
                    .foregroundStyle(Theme.gold)
            }
        }
        .padding(.vertical, 4)
    }
}

/// Alle tmux-Sitzungen auf Nova auf einen Blick, wie die Serverwahl auf dem
/// NovaBook: Logo, Titel, Statuspunkt, wann zuletzt aktiv und die letzten
/// Bildschirmzeilen. Antippen öffnet die Sitzung in einem Tab.
struct NovaUebersichtView: View {
    let hosts: HostsStore
    let adresse: String
    /// Host zum Öffnen, dazu der Eintrag, dessen Geheimnis gilt.
    let öffnen: (Host, Host?) -> Void

    @Environment(\.scenePhase) private var scenePhase
    @State private var übersicht: TmuxUebersicht?
    @State private var frisch = false
    @State private var lädt = false
    @State private var fehler: String?
    @State private var lader: NovaUebersichtLader?
    @State private var imVordergrund = true
    @State private var neueSitzungFragen = false
    @State private var neuerName = ""

    /// Alle paar Sekunden neu laden, solange die Übersicht sichtbar ist --
    /// das macht die Vorschau „live“. Über die schon offene Verbindung, also
    /// ohne neue Anmeldung.
    private static let takt: UInt64 = 10

    private var servername: String { hosts.anzeigename(für: adresse) }
    private var basis: Host? { hosts.basisHost(für: adresse) }

    var body: some View {
        List {
            Section {
                HStack(spacing: 10) {
                    aktionsKnopf("Leeres Terminal", symbol: "terminal") { leeresTerminal() }
                    aktionsKnopf("Neue Sitzung", symbol: "plus.rectangle.on.rectangle") {
                        neuerName = ""
                        neueSitzungFragen = true
                    }
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }

            Section {
                if let sitzungen = übersicht?.sitzungen, !sitzungen.isEmpty {
                    ForEach(sitzungen) { sitzung in
                        Button { sitzungÖffnen(sitzung.name, befehl: Host.tmuxBefehl(sitzung.name)) } label: {
                            SitzungsZeile(sitzung: sitzung) { jetzt in
                                übersicht?.alter(sitzung, jetzt: jetzt) ?? 0
                            }
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(Theme.surface)
                    }
                } else {
                    leerZeile
                        .listRowBackground(Color.clear)
                }
            } header: {
                stand
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("\(servername)-Sitzungen")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if lädt {
                    ProgressView().tint(Theme.gold)
                } else {
                    Button { Task { await neuLaden() } } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .tint(Theme.gold)
                    .accessibilityLabel("Neu laden")
                }
            }
        }
        .refreshable { await neuLaden() }
        .task { await laufen() }
        .onChange(of: scenePhase) { _, phase in imVordergrund = phase == .active }
        .onDisappear {
            let lader = lader
            Task { await lader?.trennen() }
        }
        .alert("Neue Sitzung", isPresented: $neueSitzungFragen) {
            TextField("Name", text: $neuerName)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("Anlegen") { neueSitzung() }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Buchstaben, Ziffern und . _ + - (höchstens 40 Zeichen). Gibt es die Sitzung schon, springst du hinein.")
        }
    }

    // MARK: Teile

    private func aktionsKnopf(_ titel: String, symbol: String, _ aktion: @escaping () -> Void) -> some View {
        Button(action: aktion) {
            Label(titel, systemImage: symbol)
                .font(Theme.bodyFont.weight(.semibold))
                .foregroundStyle(Theme.gold)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 11)
                .background(Theme.surfaceRaised, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.gold.opacity(0.25), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private var stand: some View {
        let anzahl = übersicht?.sitzungen.count ?? 0
        let menge = "\(anzahl) Sitzung\(anzahl == 1 ? "" : "en")"
        let text: String
        if let fehler {
            text = übersicht == nil ? "Nicht erreichbar: \(fehler)" : "\(menge) · zuletzt bekannt · \(fehler)"
        } else if übersicht == nil {
            text = "Lade Sitzungen …"
        } else {
            text = frisch ? "\(menge) · live" : "\(menge) · zuletzt bekannt, lade …"
        }
        return Text(text)
            .font(Theme.captionFont)
            .foregroundStyle(fehler == nil ? Theme.textSecondary : Theme.warning)
            .textCase(nil)
    }

    @ViewBuilder private var leerZeile: some View {
        if übersicht != nil {
            Text("Keine tmux-Sitzungen. Lege oben eine neue an.")
                .font(Theme.captionFont)
                .foregroundStyle(Theme.textSecondary)
        } else if fehler == nil {
            HStack(spacing: 8) {
                ProgressView().tint(Theme.gold)
                Text("Frage \(servername) nach den Sitzungen …")
                    .font(Theme.captionFont)
                    .foregroundStyle(Theme.textSecondary)
            }
        } else {
            Text("Zum erneuten Versuch nach unten ziehen.")
                .font(Theme.captionFont)
                .foregroundStyle(Theme.textSecondary)
        }
    }

    // MARK: Laden

    private func laufen() async {
        if übersicht == nil {
            übersicht = TmuxUebersicht.ausCache(adresse: adresse)
        }
        if lader == nil, let basis {
            lader = NovaUebersichtLader(host: basis, geheimnisQuelle: { [hosts] in
                hosts.geheimnis(für: basis)
            })
        }
        await neuLaden()
        while !Task.isCancelled {
            try? await Task.sleep(nanoseconds: Self.takt * 1_000_000_000)
            if Task.isCancelled { break }
            // Nach einem Fehlschlag nicht von selbst weiterprobieren (fail2ban),
            // erst wieder nach bewusstem Neuladen.
            if imVordergrund && fehler == nil && !lädt {
                await neuLaden()
            }
        }
    }

    private func neuLaden() async {
        guard let lader else {
            fehler = "Kein Eintrag für \(servername)"
            return
        }
        lädt = true
        defer { lädt = false }
        do {
            let neu = try await lader.laden()
            übersicht = neu
            frisch = true
            fehler = nil
            neu.inCache(adresse: adresse)
        } catch is CancellationError {
            return
        } catch {
            fehler = SSHConnection.lesbarerFehler(error)
        }
    }

    // MARK: Öffnen

    private func sitzungÖffnen(_ name: String?, befehl: String) {
        guard let host = hosts.sitzungsHost(adresse: adresse, sitzung: name, befehl: befehl) else { return }
        öffnen(host, basis)
    }

    private func leeresTerminal() {
        sitzungÖffnen(nil, befehl: "")
    }

    private func neueSitzung() {
        let name = neuerName.trimmingCharacters(in: .whitespaces)
        guard name.range(of: "^[A-Za-z0-9_.+-]{1,40}$", options: .regularExpression) != nil else { return }
        sitzungÖffnen(name, befehl: Host.tmuxNeuBefehl(name))
    }
}

/// Eine Sitzung in der Übersicht.
private struct SitzungsZeile: View {
    let sitzung: TmuxSitzung
    /// Sekunden seit der letzten Aktivität zu einem Zeitpunkt (Serveruhr).
    let alter: (Date) -> Double

    private var punktFarbe: Color {
        if sitzung.wartet { return Theme.wartet }
        if sitzung.arbeitet { return Theme.gold }
        if sitzung.offen { return Theme.offenWoanders }
        return Theme.ruht
    }

    private func info(_ alter: Double) -> String {
        var teile = ["tmux: \(sitzung.name)"]
        if sitzung.wartet {
            teile.append("wartet auf deine Freigabe")
        } else if sitzung.arbeitet {
            teile.append("arbeitet gerade")
        } else if sitzung.aktiv > 0 {
            teile.append(Self.vor(alter))
        }
        if sitzung.offen { teile.append("auch woanders geöffnet") }
        if sitzung.fenster > 1 { teile.append("\(sitzung.fenster) Fenster") }
        return teile.joined(separator: " · ")
    }

    /// Wie `vor()` in serverwahl.py.
    static func vor(_ sekunden: Double) -> String {
        if sekunden < 90 { return "gerade aktiv" }
        let m = Int(sekunden / 60)
        if m < 60 { return "vor \(m) Min aktiv" }
        let h = m / 60
        if h < 48 { return "vor \(h) Std aktiv" }
        return "vor \(h / 24) Tagen aktiv"
    }

    var body: some View {
        HStack(alignment: .top, spacing: Theme.spacing) {
            SitzungsLogo(name: sitzung.name, größe: 44)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 7) {
                    Text(sitzung.titel)
                        .font(Theme.headlineFont)
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                    Circle()
                        .fill(punktFarbe)
                        .frame(width: 9, height: 9)
                        .shadow(color: sitzung.wartet || sitzung.arbeitet ? punktFarbe.opacity(0.8) : .clear,
                                radius: 4)
                    Spacer(minLength: 0)
                }
                // Läuft alle 30 s weiter, damit „vor X Min“ nicht stehen bleibt.
                TimelineView(.periodic(from: .now, by: 30)) { kontext in
                    Text(info(alter(kontext.date)))
                        .font(Theme.captionFont)
                        .foregroundStyle(sitzung.wartet ? Theme.wartetText : Theme.textSecondary)
                        .lineLimit(1)
                }
                let zeilen = sitzung.vorschau.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.suffix(3)
                if !zeilen.isEmpty {
                    VStack(alignment: .leading, spacing: 1) {
                        ForEach(Array(zeilen.enumerated()), id: \.offset) { _, zeile in
                            Text(zeile)
                                .font(Theme.vorschauFont)
                                .foregroundStyle(sitzung.wartet ? Theme.wartetText : Theme.textSecondary.opacity(0.8))
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 8)
                            .fill(sitzung.wartet ? Theme.wartet.opacity(0.10) : Color.white.opacity(0.035))
                    )
                }
            }
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Öffnet die Sitzung im Terminal")
    }
}
