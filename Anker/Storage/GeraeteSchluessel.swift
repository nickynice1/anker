import Foundation
import Crypto

/// Der eine SSH-Schlüssel dieses Handys.
///
/// Er entsteht beim ersten Gebrauch AUF dem Gerät und verlässt es nie: Der
/// private Teil liegt nur im Schlüsselbund (`WhenUnlockedThisDeviceOnly`,
/// also nicht im Backup, nicht auf einem anderen Gerät). Nach außen geht nur
/// der öffentliche Teil, den man auf den Servern in `authorized_keys`
/// einträgt. Darum steht in dieser Quelle (das Repo ist öffentlich) und in der
/// fertigen App nichts, womit sich jemand anderes anmelden könnte.
enum GeraeteSchluessel {
    private static let konto = "geraeteschluessel.ed25519"
    static let kommentar = "anker-iphone"

    /// Den Schlüssel lesen, beim allerersten Mal erzeugen.
    ///
    /// Wichtig: Scheitert das LESEN (z. B. weil das Telefon gerade gesperrt
    /// ist), wird NICHT neu erzeugt -- sonst würde ein vorhandener, auf den
    /// Servern schon eingetragener Schlüssel still überschrieben. Neu erzeugt
    /// wird nur, wenn der Schlüsselbund sicher meldet: Eintrag gibt es nicht.
    static func privat() -> Curve25519.Signing.PrivateKey? {
        let gespeichert: String?
        do {
            gespeichert = try KeychainStore.lesen(konto)
        } catch {
            return nil
        }
        if let gespeichert {
            guard let roh = Data(base64Encoded: gespeichert) else { return nil }
            return try? Curve25519.Signing.PrivateKey(rawRepresentation: roh)
        }
        let neu = Curve25519.Signing.PrivateKey()
        do {
            try KeychainStore.speichern(neu.rawRepresentation.base64EncodedString(), für: konto)
        } catch {
            return nil
        }
        return neu
    }

    /// Öffentlicher Teil als eine `authorized_keys`-Zeile:
    /// `ssh-ed25519 AAAA… anker-iphone`.
    static func öffentlicheZeile() -> String? {
        guard let schlüssel = privat() else { return nil }
        var blob = Data()
        func feld(_ daten: Data) {
            var länge = UInt32(daten.count).bigEndian
            blob.append(Data(bytes: &länge, count: 4))
            blob.append(daten)
        }
        feld(Data("ssh-ed25519".utf8))
        feld(schlüssel.publicKey.rawRepresentation)
        return "ssh-ed25519 \(blob.base64EncodedString()) \(kommentar)"
    }
}
