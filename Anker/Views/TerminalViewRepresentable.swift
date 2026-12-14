import SwiftUI
import SwiftTerm

/// Bindet SwiftTerms echte `TerminalView` (UIKit) in SwiftUI ein — bewusst
/// selbst geschrieben statt SwiftTerms eigene `SwiftUITerminalView` zu
/// nehmen: die ist im Quelltext ausdrücklich als "Internal, for testing"
/// markiert und nur in Debug-Builds überhaupt enthalten.
///
/// Das Terminal ist immer direkt bedienbar: Antippen holt die Tastatur,
/// jedes Zeichen geht sofort an die SSH-Sitzung. Autokorrektur kann iOS hier
/// grundsätzlich nicht anbieten — SwiftTerm nutzt das UIKit-Eingabeprotokoll
/// `UIKeyInput`, nicht das volle `UITextInput`, das iOS dafür braucht.
struct TerminalViewRepresentable: UIViewRepresentable {
    let verbindung: SSHConnection
    /// Ob dies gerade der sichtbare Tab ist. Alle Tabs bleiben jetzt dauerhaft
    /// aufgebaut (siehe `TerminalTabsView`), darum darf nur der sichtbare die
    /// Tastatur halten -- sonst tippt man blind in einen Tab im Hintergrund.
    let istAktiv: Bool
    /// Verbindung zur eigenen Tastenleiste unter dem Terminal.
    let steuerung: TerminalSteuerung

    func makeUIView(context: Context) -> SwiftTerm.TerminalView {
        let ansicht = SwiftTerm.TerminalView(frame: .zero)
        ansicht.terminalDelegate = context.coordinator
        ansicht.backgroundColor = UIColor(Theme.terminalBackground)
        // SwiftTerm setzt die Textfarbe sonst auf `UIColor.label` -- das dreht
        // sich bei hellem Systemdesign ins fast Schwarze. Unser Terminal bleibt
        // aber bewusst in JEDER Systemeinstellung dunkel (siehe oben), darum
        // müssen Vordergrund und Hintergrund hier fest zusammenpassen, nicht
        // dem System überlassen bleiben -- sonst wird der Text unsichtbar.
        ansicht.nativeBackgroundColor = UIColor(Theme.terminalBackground)
        ansicht.nativeForegroundColor = .white
        ansicht.autocorrectionType = .no
        ansicht.smartQuotesType = .no
        ansicht.smartDashesType = .no
        // SwiftTerms eingebaute Leiste über der Tastatur (esc, ctrl, ~ | / -,
        // Pfeile, Hand, Tastatur) abschalten: Sie doppelte unsere eigene
        // Tastenleiste, und ihr Tastaturknopf schloss die Tastatur nicht,
        // sondern schaltete nur auf SwiftTerms Ersatztastatur um -- darum
        // ging die Tastatur nie ganz zu. Alles Nötige (inkl. Strg und
        // Tastatur zu/auf) steckt jetzt in der Leiste in `TerminalSessionView`.
        ansicht.inputAccessoryView = nil
        ansicht.inputView = nil
        steuerung.ansicht = ansicht
        context.coordinator.verbindung = verbindung
        context.coordinator.ansicht = ansicht
        context.coordinator.anAusgabeHängen()
        context.coordinator.warAktiv = istAktiv
        // Nur fokussieren, wenn das hier auch der sichtbare Tab ist -- ein neu
        // im Hintergrund geöffneter Tab soll der gerade angezeigten Sitzung
        // nicht die Tastatur wegnehmen.
        if istAktiv {
            DispatchQueue.main.async { ansicht.becomeFirstResponder() }
        }
        return ansicht
    }

    func updateUIView(_ ansicht: SwiftTerm.TerminalView, context: Context) {
        // Läuft u. a. bei jedem Tab-Wechsel (die Sichtbarkeits-Opacity in
        // `TerminalTabsView` ändert sich für ALLE Tabs gleichzeitig). Die
        // Tastatur wird nur beim ÜBERGANG unsichtbar→sichtbar zurückgeholt,
        // nicht bei jeder Aktualisierung währenddessen -- sonst ließe sich ein
        // manuelles Zuklappen nie dauerhaft halten (siehe `makeUIView`-Notiz
        // weiter oben in der Git-Historie).
        guard context.coordinator.warAktiv != istAktiv else { return }
        context.coordinator.warAktiv = istAktiv
        if istAktiv {
            ansicht.becomeFirstResponder()
        } else {
            ansicht.controlModifier = false
            ansicht.resignFirstResponder()
        }
        // Nicht mitten im SwiftUI-Aktualisieren beobachteten Zustand ändern.
        let steuerung = steuerung
        Task { @MainActor in steuerung.zustandLesen() }
    }

    func makeCoordinator() -> Koordinator { Koordinator() }

    @MainActor
    final class Koordinator: NSObject, TerminalViewDelegate {
        var verbindung: SSHConnection?
        weak var ansicht: SwiftTerm.TerminalView?
        var warAktiv = false
        private var ausgabeAufgabe: Task<Void, Never>?

        /// Liest den Byte-Strom der Verbindung und füttert ihn laufend ins
        /// Terminal. Läuft so lange die Koordinator-Instanz lebt.
        func anAusgabeHängen() {
            guard let verbindung else { return }
            ausgabeAufgabe?.cancel()
            ausgabeAufgabe = Task { [weak self, verbindung] in
                for await stück in verbindung.ausgabe {
                    guard let ansicht = self?.ansicht else { return }
                    ansicht.feed(byteArray: stück[...])
                }
            }
        }

        deinit { ausgabeAufgabe?.cancel() }

        // MARK: TerminalViewDelegate

        func send(source: SwiftTerm.TerminalView, data: ArraySlice<UInt8>) {
            guard let verbindung else { return }
            // Absicherung für den unwahrscheinlichen Fall, dass UIKit beim
            // Zuklappen eines Sheets kurzzeitig den vorherigen, jetzt
            // unsichtbaren Tab wieder zum First Responder macht: lieber eine
            // Eingabe verwerfen als sie in den falschen Tab zu schicken.
            guard warAktiv else { return }
            Task { await verbindung.rohSenden(Array(data)) }
        }

        /// SwiftTerm meldet hier JEDE Größenänderung, auch die allererste --
        /// die kommt praktisch sofort nach dem Einfügen in die View-Hierarchie,
        /// oft bevor überhaupt eine Verbindung existiert. Genau dafür wird sie
        /// gebraucht: Mit der echten Spalten-/Zeilenzahl verbinden, statt mit
        /// einem Schätzwert zu starten und hinterher umzugrößern, wo sich
        /// schon gezeichneter Inhalt (tmux-Statuszeile, TUI-Ausgabe) nicht
        /// sauber neu aufbaut, sondern überlagert. Ob das hier ein Erstaufbau
        /// oder ein Umgrößern ist, entscheidet der echte Verbindungsstatus.
        ///
        /// WICHTIG: Für den "noch nicht aktiv"-Zweig wird NICHT `verbinden()`
        /// gerufen, sondern `verbindenFallsNeu()` -- das verbindet nur beim
        /// allerersten Mal automatisch. Größenänderungen kommen bei jedem
        /// Tastatur-Auf/Zu, jeder Drehung, und für ALLE gemounteten Tabs
        /// gleichzeitig (auch unsichtbare). Würde das nach einem Fehlschlag
        /// erneut `verbinden()` aufrufen, entstünde bei falschem oder leerem
        /// Passwort eine schnelle Serie von Anmeldeversuchen -- genug, um von
        /// fail2ban auf dem Server gesperrt zu werden.
        func sizeChanged(source: SwiftTerm.TerminalView, newCols: Int, newRows: Int) {
            guard let verbindung else { return }
            Task {
                if await verbindung.istAktiv {
                    await verbindung.größeÄndern(spalten: newCols, zeilen: newRows)
                } else {
                    await verbindung.verbindenFallsNeu(spalten: newCols, zeilen: newRows)
                }
            }
        }

        func setTerminalTitle(source: SwiftTerm.TerminalView, title: String) {}
        func hostCurrentDirectoryUpdate(source: SwiftTerm.TerminalView, directory: String?) {}
        func scrolled(source: SwiftTerm.TerminalView, position: Double) {}
        func requestOpenLink(source: SwiftTerm.TerminalView, link: String, params: [String: String]) {}
        func bell(source: SwiftTerm.TerminalView) {}
        func clipboardCopy(source: SwiftTerm.TerminalView, content: Data) {
            UIPasteboard.general.setData(content, forPasteboardType: "public.utf8-plain-text")
        }
        func rangeChanged(source: SwiftTerm.TerminalView, startY: Int, endY: Int) {}
    }
}
