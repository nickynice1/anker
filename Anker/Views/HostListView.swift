import SwiftUI

/// Die gespeicherten Server als Liste. Antippen öffnet den Server in einem
/// neuen Tab (über `onÖffnen`), der Bearbeiten-Knopf führt zum Formular.
/// Ein Server mit festen tmux-Einträgen (Nova) erscheint als eine Zeile, die
/// zuerst zur Sitzungsübersicht führt; seine Einzeleinträge stehen unten
/// eingeklappt und bleiben bearbeitbar.
struct HostListView: View {
    @Bindable var hosts: HostsStore
    /// Host zum Öffnen, dazu (bei Einträgen aus der Übersicht) der Eintrag,
    /// dessen Geheimnis gilt.
    var onÖffnen: (Host, Host?) -> Void

    @Environment(\.dismiss) private var schließen
    @State private var bearbeiteterHost: Host?
    @State private var neuerHostAnlegen = false
    @State private var öffentlicherSchlüssel: String?
    @State private var kopiert = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if let zeile = öffentlicherSchlüssel {
                        Text(zeile)
                            .font(Theme.monoFont)
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(2)
                            .truncationMode(.middle)
                            .textSelection(.enabled)
                        Button {
                            UIPasteboard.general.string = zeile
                            kopiert = true
                        } label: {
                            Label(kopiert ? "Kopiert" : "Öffentlichen Schlüssel kopieren",
                                  systemImage: kopiert ? "checkmark" : "doc.on.doc")
                        }
                        ShareLink(item: zeile) {
                            Label("Öffentlichen Schlüssel senden", systemImage: "square.and.arrow.up")
                        }
                    } else {
                        Text("Schlüssel nicht lesbar. Ist das Handy entsperrt?")
                            .font(Theme.captionFont)
                            .foregroundStyle(Theme.warning)
                    }
                } header: {
                    Text("Dieses Handy")
                } footer: {
                    Text("Nur der öffentliche Teil. Der private bleibt im Schlüsselbund dieses Handys.")
                }

                Section("Server") {
                    ForEach(hosts.tmuxServer, id: \.self) { adresse in
                        NavigationLink {
                            NovaUebersichtView(hosts: hosts, adresse: adresse, öffnen: onÖffnen)
                        } label: {
                            TmuxServerZeile(name: hosts.anzeigename(für: adresse), adresse: adresse)
                        }
                        .listRowBackground(Theme.surface)
                    }
                    let sichtbar = hosts.sortiert.filter { !hosts.vonÜbersichtErsetzt($0) }
                    ForEach(sichtbar) { host in
                        HostZeile(host: host) {
                            onÖffnen(host, nil)
                        } bearbeiten: {
                            bearbeiteterHost = host
                        }
                    }
                    .onDelete { indexSet in
                        for index in indexSet { hosts.entfernen(sichtbar[index]) }
                    }
                    .onMove { quellen, ziel in
                        hosts.verschieben(sichtbar: sichtbar, von: quellen, nach: ziel)
                    }
                }

                let ausgeblendet = hosts.sortiert.filter { hosts.vonÜbersichtErsetzt($0) }
                if !ausgeblendet.isEmpty {
                    Section {
                        DisclosureGroup("Feste Sitzungseinträge (\(ausgeblendet.count))") {
                            ForEach(ausgeblendet) { host in
                                HostZeile(host: host) {
                                    onÖffnen(host, nil)
                                } bearbeiten: {
                                    bearbeiteterHost = host
                                }
                            }
                            .onDelete { indexSet in
                                for index in indexSet { hosts.entfernen(ausgeblendet[index]) }
                            }
                        }
                        .tint(Theme.textSecondary)
                        .listRowBackground(Theme.surface)
                    } footer: {
                        Text("Diese Einträge öffnest du normalerweise über die Sitzungsübersicht. Hier nur zum Bearbeiten.")
                    }
                }
            }
            .onAppear { öffentlicherSchlüssel = GeraeteSchluessel.öffentlicheZeile() }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Server")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Fertig") { schließen() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { neuerHostAnlegen = true } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .sheet(item: $bearbeiteterHost) { host in
                HostEditView(hosts: hosts, host: host)
            }
            .sheet(isPresented: $neuerHostAnlegen) {
                HostEditView(hosts: hosts, host: .leer())
            }
        }
    }
}
