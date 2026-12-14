import SwiftUI
import SwiftTerm
import UIKit
import Observation

/// Brücke zwischen der eigenen Tastenleiste (SwiftUI) und der UIKit-
/// `TerminalView` eines Tabs. Jeder Tab hat seine eigene Steuerung, die
/// Leiste wirkt also immer auf das Terminal, unter dem sie steht.
///
/// Gebraucht, seit SwiftTerms eingebaute Zubehörleiste über der Tastatur
/// abgeschaltet ist (siehe `TerminalViewRepresentable.makeUIView`): Deren
/// Tastaturknopf sah aus wie „Tastatur zu“, schaltete aber nur auf SwiftTerms
/// eigene Ersatztastatur um. Die Tastatur ließ sich so nie ganz schließen.
/// Zuklappen, Aufklappen und Strg laufen jetzt über diese Steuerung.
@MainActor
@Observable
final class TerminalSteuerung {
    @ObservationIgnored weak var ansicht: SwiftTerm.TerminalView?

    /// Ob die Tastatur für DIESES Terminal offen ist. Wird bei jedem
    /// Tastatur-Ereignis neu gelesen statt mitgezählt, damit der Knopf nie
    /// den falschen Zustand zeigt, egal wie die Tastatur auf- oder zuging.
    private(set) var tastaturOffen = false

    /// Strg ist „eingerastet“: Die nächste getippte Taste geht als Strg+Taste
    /// raus, danach springt SwiftTerm von selbst zurück (siehe `strgZurück`).
    private(set) var strgAktiv = false

    func zustandLesen() {
        tastaturOffen = ansicht?.isFirstResponder ?? false
        strgAktiv = ansicht?.controlModifier ?? false
    }

    func tastaturUmschalten() {
        guard let ansicht else { return }
        if ansicht.isFirstResponder {
            // Eine evtl. noch gesetzte Ersatztastatur mit wegräumen, damit
            // beim nächsten Öffnen sicher wieder die normale iPhone-Tastatur
            // kommt.
            ansicht.inputView = nil
            _ = ansicht.resignFirstResponder()
        } else {
            _ = ansicht.becomeFirstResponder()
        }
        zustandLesen()
    }

    func tastaturSchließen() {
        guard let ansicht, ansicht.isFirstResponder else { return }
        _ = ansicht.resignFirstResponder()
        zustandLesen()
    }

    func strgUmschalten() {
        guard let ansicht else { return }
        ansicht.controlModifier.toggle()
        // Strg ohne Tastatur bringt nichts: Die nächste Taste muss ja
        // getippt werden können.
        if ansicht.controlModifier && !ansicht.isFirstResponder {
            _ = ansicht.becomeFirstResponder()
        }
        zustandLesen()
    }

    /// SwiftTerm meldet per Benachrichtigung, wenn es Strg nach einem
    /// Tastendruck selbst zurückgesetzt hat.
    func strgZurück() {
        strgAktiv = false
    }
}
