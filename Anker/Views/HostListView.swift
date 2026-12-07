import SwiftUI

/// Die gespeicherten Server als Liste. Antippen öffnet den Server in einem
/// neuen Tab (über `onÖffnen`), der Bearbeiten-Knopf führt zum Formular.
struct HostListView: View {
    @Bindable var hosts: HostsStore
    var onÖffnen: (Host) -> Void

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
                ForEach(hosts.hosts.sorted(by: { $0.reihenfolge < $1.reihenfolge })) { host in
                    HostZeile(host: host) {
                        onÖffnen(host)
                    } bearbeiten: {
                        bearbeiteterHost = host
                    }
                }
                .onDelete { indexSet in
                    for index in indexSet { hosts.entfernen(hosts.hosts[index]) }
                }
                .onMove(perform: hosts.verschieben)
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
