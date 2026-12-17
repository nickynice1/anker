import SwiftUI
import UIKit

/// Die Logos der tmux-Sitzungen auf Nova, dieselben wie in der Serverwahl auf
/// dem NovaBook (`serverwahl.py`, Tabelle `LOGOS`). Alles ist in
/// Einheitskoordinaten 0..1 gezeichnet und wird erst beim Zeichnen auf die
/// echte Größe gebracht: abgerundetes Quadrat (Radius 0.24) mit Verlauf von
/// oben nach unten, darauf das Zeichen. Gibt es ein echtes App-Icon als
/// Bild-Asset `logo-<name>`, hat das Vorrang vor der Zeichnung (Stand
/// 17.12.: nova, afcv, afcv+, bms, folia, playbook, ticker als Bild; gezeichnet
/// nur noch afvd+, casino, earth300 -- die übrigen Zeichnungen bleiben als
/// Rückfall, falls ein Bild fehlt).
/// Unbekannte Sitzungen bekommen ein Kürzel auf einer aus dem Namen
/// berechneten Farbe, damit jede neue Sitzung trotzdem unterscheidbar ist.
struct SitzungsLogo: View {
    let name: String
    var größe: CGFloat = 44

    var body: some View {
        Group {
            if let bild = Self.bildAsset(für: name) {
                Image(uiImage: bild)
                    .resizable()
                    .interpolation(.high)
                    .clipShape(RoundedRectangle(cornerRadius: größe * 0.24, style: .circular))
                    .overlay(
                        RoundedRectangle(cornerRadius: größe * 0.24, style: .circular)
                            .stroke(Color.white.opacity(0.10), lineWidth: größe * 0.02)
                    )
            } else {
                Canvas { ctx, fläche in
                    LogoZeichner.zeichnen(name: name, in: &ctx, kante: min(fläche.width, fläche.height))
                }
            }
        }
        .frame(width: größe, height: größe)
        .accessibilityHidden(true)
    }

    /// Asset-Namen dürfen kein `+` enthalten; `afcv+` wird zu `logo-afcv-plus`.
    static func bildAsset(für name: String) -> UIImage? {
        let schlüssel = name.lowercased().replacingOccurrences(of: "+", with: "-plus")
        return UIImage(named: "logo-\(schlüssel)")
    }
}

/// Die eigentliche Zeichnung, getrennt von der Ansicht, damit sie als reine
/// Funktion nachvollziehbar bleibt (Zeile für Zeile wie `serverwahl.py`).
enum LogoZeichner {
    typealias RGB = (Double, Double, Double)

    static let gold: RGB = (0.945, 0.784, 0.478)
    static let weiß: RGB = (0.96, 0.96, 0.97)

    /// Name -> (Farbe oben, Farbe unten, Zeichen). Maßgeblich ist `LOGOS` in
    /// serverwahl.py; bei Änderungen dort hier nachziehen.
    static let tabelle: [String: (RGB, RGB, (inout Z) -> Void)] = [
        "nova": ((0.20, 0.15, 0.07), (0.07, 0.06, 0.04), nova),
        "afcv": ((0.165, 0.357, 0.71), (0.051, 0.133, 0.314), { afcv(&$0) }),
        "afcv+": ((0.122, 0.373, 0.659), (0.047, 0.137, 0.251), pokal),
        "afvd+": ((0.118, 0.227, 0.541), (0.043, 0.09, 0.212), afvd),
        "bms": ((0.486, 0.227, 0.929), (0.192, 0.18, 0.506), treppchen),
        "casino": ((0.122, 0.478, 0.302), (0.039, 0.2, 0.133), jeton),
        "earth300": ((0.122, 0.541, 0.541), (0.043, 0.235, 0.286), erde),
        "folia": ((0.482, 0.247, 0.894), (0.165, 0.059, 0.361), planetStern),
        "playbook": ((0.078, 0.722, 0.651), (0.059, 0.239, 0.227), spielzug),
        "ticker": ((0.878, 0.122, 0.149), (0.478, 0.063, 0.082), ticker),
    ]

    static func zeichnen(name: String, in ctx: inout GraphicsContext, kante: CGFloat) {
        var z = Z(ctx: ctx, s: kante)
        let oben: RGB
        let unten: RGB
        let zeichen: (inout Z) -> Void
        if let eintrag = tabelle[name] {
            oben = eintrag.0
            unten = eintrag.1
            zeichen = eintrag.2
        } else {
            // Wie Python: sum(ord(c) * (i + 7) for i, c in enumerate(name)) % 360
            var summe = 0
            for (i, c) in name.unicodeScalars.enumerated() { summe += Int(c.value) * (i + 7) }
            let h = Double(summe % 360) / 360
            oben = hlsZuRGB(h, 0.36, 0.45)
            unten = hlsZuRGB(h, 0.18, 0.45)
            zeichen = { kürzel(&$0, name) }
        }
        let rahmen = Path(roundedRect: CGRect(x: 0, y: 0, width: 1, height: 1),
                          cornerRadius: 0.24, style: .circular)
        z.ctx.fill(z.skaliert(rahmen), with: .linearGradient(
            Gradient(colors: [farbe(oben), farbe(unten)]),
            startPoint: .zero, endPoint: CGPoint(x: 0, y: kante)))
        z.strich(rahmen, (1, 1, 1), 0.02, deckkraft: 0.10)
        zeichen(&z)
    }

    // MARK: Werkzeug

    /// Zeichenhilfe: nimmt Pfade in 0..1 und bringt sie auf `s` Punkte.
    struct Z {
        var ctx: GraphicsContext
        let s: CGFloat

        func skaliert(_ p: Path) -> Path { p.applying(CGAffineTransform(scaleX: s, y: s)) }

        func füllen(_ p: Path, _ c: RGB, deckkraft: Double = 1) {
            ctx.fill(skaliert(p), with: .color(LogoZeichner.farbe(c, deckkraft)))
        }

        func strich(_ p: Path, _ c: RGB, _ breite: CGFloat, deckkraft: Double = 1,
                    rund: Bool = false) {
            ctx.stroke(skaliert(p), with: .color(LogoZeichner.farbe(c, deckkraft)),
                       style: StrokeStyle(lineWidth: breite * s, lineJoin: rund ? .round : .miter))
        }

        /// Fetter Text, `x`/`grundlinie` wie bei cairo (`move_to` setzt die
        /// Grundlinie, nicht die Mitte). `zentriert` heißt: x ist die Mitte.
        func text(_ t: String, x: CGFloat, grundlinie: CGFloat, größe: CGFloat, _ c: RGB,
                  zentriert: Bool = false) {
            let schrift = Font.system(size: größe * s, weight: .bold, design: .default)
            let aufgelöst = ctx.resolve(Text(t).font(schrift).foregroundColor(LogoZeichner.farbe(c)))
            // Großbuchstaben und Ziffern: Mitte etwa 0.36 Schriftgrößen über der Grundlinie.
            let mitteY = (grundlinie - größe * 0.36) * s
            if zentriert {
                ctx.draw(aufgelöst, at: CGPoint(x: x * s, y: mitteY), anchor: .center)
            } else {
                ctx.draw(aufgelöst, at: CGPoint(x: x * s, y: mitteY), anchor: .leading)
            }
        }
    }

    static func farbe(_ c: RGB, _ deckkraft: Double = 1) -> Color {
        Color(.sRGB, red: c.0, green: c.1, blue: c.2, opacity: deckkraft)
    }

    static func kreis(_ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: 2 * r, height: 2 * r))
    }

    /// Ellipse um (0,0) mit Halbachsen rx/ry, gedreht und verschoben -- wie
    /// cairo `translate; rotate; scale; arc`.
    static func ellipse(_ cx: CGFloat, _ cy: CGFloat, _ rx: CGFloat, _ ry: CGFloat,
                        dreh: CGFloat = 0) -> Path {
        Path(ellipseIn: CGRect(x: -rx, y: -ry, width: 2 * rx, height: 2 * ry))
            .applying(drehVerschieb(cx, cy, dreh))
    }

    static func drehVerschieb(_ cx: CGFloat, _ cy: CGFloat, _ dreh: CGFloat) -> CGAffineTransform {
        CGAffineTransform(rotationAngle: dreh).concatenating(CGAffineTransform(translationX: cx, y: cy))
    }

    static func linie(_ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: x1, y: y1))
        p.addLine(to: CGPoint(x: x2, y: y2))
        return p
    }

    static func vieleck(_ punkte: [(CGFloat, CGFloat)]) -> Path {
        var p = Path()
        p.addLines(punkte.map { CGPoint(x: $0.0, y: $0.1) })
        p.closeSubpath()
        return p
    }

    /// Kreisbogen mit steigendem Winkel (in y-unten-Koordinaten also im
    /// Uhrzeigersinn) -- genau wie cairo `arc`, ohne SwiftUIs verwirrende
    /// `clockwise`-Umkehrung.
    static func bogen(_ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat, von a0: CGFloat, bis a1: CGFloat) -> Path {
        var p = Path()
        let schritte = 32
        for i in 0...schritte {
            let a = a0 + (a1 - a0) * CGFloat(i) / CGFloat(schritte)
            let pt = CGPoint(x: cx + r * cos(a), y: cy + r * sin(a))
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        return p
    }

    static func stern(_ z: inout Z, _ cx: CGFloat, _ cy: CGFloat, _ ra: CGFloat, _ ri: CGFloat,
                      _ n: Int, _ c: RGB, dreh: CGFloat = -.pi / 2) {
        var punkte: [(CGFloat, CGFloat)] = []
        for i in 0..<(2 * n) {
            let r = i % 2 == 0 ? ra : ri
            let a = dreh + CGFloat(i) * .pi / CGFloat(n)
            punkte.append((cx + r * cos(a), cy + r * sin(a)))
        }
        z.füllen(vieleck(punkte), c)
    }

    /// colorsys.hls_to_rgb aus Python, damit unbekannte Sitzungen auf dem
    /// Handy dieselbe Farbe haben wie auf dem NovaBook.
    static func hlsZuRGB(_ h: Double, _ l: Double, _ s: Double) -> RGB {
        if s == 0 { return (l, l, l) }
        let m2 = l <= 0.5 ? l * (1 + s) : l + s - l * s
        let m1 = 2 * l - m2
        func v(_ hue: Double) -> Double {
            let h = hue - floor(hue)
            if h < 1.0 / 6 { return m1 + (m2 - m1) * h * 6 }
            if h < 0.5 { return m2 }
            if h < 2.0 / 3 { return m1 + (m2 - m1) * (2.0 / 3 - h) * 6 }
            return m1
        }
        return (v(h + 1.0 / 3), v(h), v(h - 1.0 / 3))
    }

    // MARK: Zeichen

    static func nova(_ z: inout Z) {
        z.füllen(kreis(0.5, 0.5, 0.27), gold, deckkraft: 0.25)
        stern(&z, 0.5, 0.5, 0.3, 0.07, 4, gold, dreh: 0)
        stern(&z, 0.5, 0.5, 0.15, 0.04, 4, (1, 0.93, 0.75), dreh: .pi / 4)
    }

    static func footballGold(_ z: inout Z, cx: CGFloat = 0.5, cy: CGFloat = 0.52, sx: CGFloat = 0.34,
                             sy: CGFloat = 0.2, dreh: CGFloat = -.pi / 5, lw: CGFloat = 1) {
        let t = drehVerschieb(cx, cy, dreh)
        z.füllen(ellipse(cx, cy, sx, sy, dreh: dreh), gold)
        z.strich(linie(-sx * 0.38, 0, sx * 0.38, 0).applying(t), weiß, 0.04 * lw)
        for f: CGFloat in [-0.24, -0.08, 0.08, 0.24] {
            z.strich(linie(sx * f, -sy * 0.25, sx * f, sy * 0.25).applying(t), weiß, 0.03 * lw)
        }
    }

    static func afcv(_ z: inout Z) {
        footballGold(&z)
    }

    static func pokal(_ z: inout Z) {
        var becher = Path()
        becher.move(to: CGPoint(x: 0.33, y: 0.24))
        becher.addLine(to: CGPoint(x: 0.67, y: 0.24))
        becher.addCurve(to: CGPoint(x: 0.5, y: 0.58),
                        control1: CGPoint(x: 0.67, y: 0.46), control2: CGPoint(x: 0.6, y: 0.56))
        becher.addCurve(to: CGPoint(x: 0.33, y: 0.24),
                        control1: CGPoint(x: 0.4, y: 0.56), control2: CGPoint(x: 0.33, y: 0.46))
        becher.closeSubpath()
        z.füllen(becher, gold)
        // Henkel: links die linke, rechts die rechte Kreishälfte.
        z.strich(bogen(0.3, 0.34, 0.075, von: .pi / 2, bis: 3 * .pi / 2), gold, 0.04)
        z.strich(bogen(0.7, 0.34, 0.075, von: -.pi / 2, bis: .pi / 2), gold, 0.04)
        z.füllen(Path(CGRect(x: 0.47, y: 0.57, width: 0.06, height: 0.1)), gold)
        z.füllen(Path(roundedRect: CGRect(x: 0.36, y: 0.66, width: 0.28, height: 0.1),
                      cornerRadius: 0.025, style: .circular), gold)
        stern(&z, 0.5, 0.36, 0.07, 0.03, 5, (0.05, 0.14, 0.25))
    }

    static func afvd(_ z: inout Z) {
        var schild = Path()
        schild.move(to: CGPoint(x: 0.5, y: 0.17))
        schild.addLine(to: CGPoint(x: 0.79, y: 0.27))
        schild.addCurve(to: CGPoint(x: 0.5, y: 0.85),
                        control1: CGPoint(x: 0.79, y: 0.57), control2: CGPoint(x: 0.70, y: 0.73))
        schild.addCurve(to: CGPoint(x: 0.21, y: 0.27),
                        control1: CGPoint(x: 0.30, y: 0.73), control2: CGPoint(x: 0.21, y: 0.57))
        schild.closeSubpath()
        z.strich(schild, weiß, 0.04)
        footballGold(&z, cx: 0.5, cy: 0.49, sx: 0.21, sy: 0.125, dreh: -.pi / 5, lw: 0.75)
    }

    static func treppchen(_ z: inout Z) {
        for (x, y) in [(0.2, 0.58), (0.4, 0.44), (0.6, 0.66)] as [(CGFloat, CGFloat)] {
            z.füllen(Path(roundedRect: CGRect(x: x, y: y, width: 0.19, height: 0.8 - y),
                          cornerRadius: 0.025, style: .circular), weiß)
        }
        for (x, y, t) in [(0.295, 0.71, "2"), (0.495, 0.57, "1"), (0.695, 0.765, "3")] as [(CGFloat, CGFloat, String)] {
            z.text(t, x: x, grundlinie: y, größe: 0.13, (0.2, 0.18, 0.45), zentriert: true)
        }
        stern(&z, 0.495, 0.28, 0.11, 0.045, 5, gold)
    }

    static func jeton(_ z: inout Z) {
        z.füllen(kreis(0.5, 0.5, 0.29), gold)
        for i in 0..<6 {
            let t = drehVerschieb(0.5, 0.5, CGFloat(i) * .pi / 3)
            z.füllen(Path(CGRect(x: 0.205, y: -0.04, width: 0.085, height: 0.08)).applying(t), weiß)
        }
        z.strich(kreis(0.5, 0.5, 0.15), weiß, 0.035)
        z.füllen(kreis(0.5, 0.5, 0.11), (0.04, 0.2, 0.13), deckkraft: 0.35)
    }

    static func erde(_ z: inout Z) {
        z.strich(kreis(0.46, 0.46, 0.26), weiß, 0.04)
        z.strich(linie(0.2, 0.46, 0.72, 0.46), weiß, 0.03)
        for sx: CGFloat in [0.1, 0.19] {
            z.strich(ellipse(0.46, 0.46, sx, 0.26), weiß, 0.03)
        }
        // goldener Block rechts unten
        let x: CGFloat = 0.62, y: CGFloat = 0.62, a: CGFloat = 0.17
        z.füllen(Path(CGRect(x: x - 0.03, y: y - 0.06, width: a + 0.09, height: a + 0.09)), (0.04, 0.24, 0.29))
        z.füllen(Path(CGRect(x: x, y: y, width: a, height: a)), gold)
        z.füllen(vieleck([(x, y), (x + 0.05, y - 0.05), (x + a + 0.05, y - 0.05), (x + a, y)]), (1, 0.92, 0.7))
        z.füllen(vieleck([(x + a, y), (x + a + 0.05, y - 0.05), (x + a + 0.05, y + a - 0.05), (x + a, y + a)]),
                 (0.75, 0.58, 0.3))
    }

    static func planetStern(_ z: inout Z) {
        z.füllen(kreis(0.5, 0.5, 0.18), gold)
        z.strich(ellipse(0.5, 0.5, 0.36, 0.1, dreh: -.pi / 9), weiß, 0.035)
        z.füllen(kreis(0.78, 0.25, 0.035), weiß)
        stern(&z, 0.77, 0.24, 0.075, 0.022, 4, weiß, dreh: 0)
    }

    static func spielzug(_ z: inout Z) {
        z.strich(kreis(0.29, 0.71, 0.08), weiß, 0.045)
        z.strich(linie(0.63, 0.22, 0.79, 0.38), weiß, 0.045)
        z.strich(linie(0.79, 0.22, 0.63, 0.38), weiß, 0.045)
        var weg = Path()
        weg.move(to: CGPoint(x: 0.36, y: 0.65))
        weg.addCurve(to: CGPoint(x: 0.55, y: 0.34),
                     control1: CGPoint(x: 0.5, y: 0.6), control2: CGPoint(x: 0.38, y: 0.38))
        z.strich(weg, gold, 0.045)
        z.füllen(vieleck([(0.63, 0.31), (0.52, 0.25), (0.55, 0.42)]), gold)
    }

    /// Flagticker: weißer Play-Pfeil mit runden Ecken in einem dünnen Kreis.
    static func ticker(_ z: inout Z) {
        z.strich(kreis(0.5, 0.5, 0.3), weiß, 0.035, deckkraft: 0.18)
        let pfeil = vieleck([(0.42, 0.33), (0.67, 0.5), (0.42, 0.67)])
        z.strich(pfeil, weiß, 0.06, rund: true)
        z.füllen(pfeil, weiß)
    }

    static func kürzel(_ z: inout Z, _ name: String) {
        var erlaubt = ""
        for u in name.unicodeScalars where u.isASCII && CharacterSet.alphanumerics.contains(u) {
            erlaubt.unicodeScalars.append(u)
        }
        var t = erlaubt.prefix(2).uppercased()
        if t.isEmpty { t = "?" }
        let größe: CGFloat = t.count == 2 ? 0.36 : 0.44
        z.text(t, x: 0.5, grundlinie: 0.5 + größe * 0.36, größe: größe, weiß, zentriert: true)
    }
}
