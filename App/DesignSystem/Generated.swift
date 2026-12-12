import SwiftUI

/// The web's generated pictures (web/lib/components/boring.ts, from Boring Avatars, MIT, by Hayk An): the same name
/// draws the same picture in every deco.chat app.
enum Generated {
    /// deco's brand colours, in the web's order.
    static let palette: [UInt32] = [0xD0EC1A, 0x07401A, 0xA595FF, 0xFFC116, 0x69DAEC, 0x151042]

    static func hash(_ name: String) -> Int {
        abs(Int(name.utf16.reduce(Int32(0)) { $0 &* 31 &+ Int32($1) }))
    }

    private static func isEven(_ n: Int, _ place: Int) -> Bool { (n / (place == 1 ? 10 : place == 2 ? 100 : 1000)) % 2 == 0 }
    /// `n` within the range, negative when the digit at `place` is even.
    private static func unit(_ n: Int, _ range: Int, _ place: Int? = nil) -> Double {
        let value = Double(n % range)
        return place.map { isEven(n, $0) } == true ? -value : value
    }
    private static func pick(_ n: Int) -> UInt32 { palette[n % palette.count] }

    /// SVG `translate(x y) rotate(angle c c) scale(s)`.
    private static func transform(x: Double, y: Double, angle: Double, around c: Double, scale: Double = 1) -> CGAffineTransform {
        CGAffineTransform(translationX: x + c, y: y + c).rotated(by: angle * .pi / 180).translatedBy(x: -c, y: -c).scaledBy(x: scale, y: scale)
    }

    /// A person without a photo: a small round face, on a 36 x 36 canvas.
    struct Face: Equatable {
        let background, body: UInt32
        let x, y, angle, scale: Double
        let round, smile: Bool
        let faceX, faceY, faceAngle, mouth, eyes: Double

        init(_ email: String) {
            let n = hash(email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
            body = pick(n)
            background = pick(n + 13)
            let preX = unit(n, 10, 1), preY = unit(n, 10, 2)
            x = preX < 5 ? preX + 4 : preX
            y = preY < 5 ? preY + 4 : preY
            angle = unit(n, 360)
            scale = 1 + unit(n, 3) / 10
            round = isEven(n, 1)
            smile = isEven(n, 2)
            faceX = x > 6 ? x / 2 : unit(n, 8, 1)
            faceY = y > 6 ? y / 2 : unit(n, 7, 2)
            faceAngle = unit(n, 10, 3)
            mouth = 19 + unit(n, 3)
            eyes = unit(n, 5)
        }

        /// Black or white, whichever reads on the body.
        var ink: Color {
            let r = (body >> 16) & 0xFF, g = (body >> 8) & 0xFF, b = body & 0xFF
            return 299 * r + 587 * g + 114 * b >= 128_000 ? .black : .white
        }

        func draw(_ context: inout GraphicsContext, size: CGSize) {
            context.scaleBy(x: size.width / 36, y: size.height / 36)
            let square = CGRect(x: 0, y: 0, width: 36, height: 36)
            context.fill(Path(square), with: .color(Color(hex: background)))
            context.fill(Path(roundedRect: square, cornerRadius: round ? 18 : 6)
                .applying(transform(x: x, y: y, angle: angle, around: 18, scale: scale)), with: .color(Color(hex: body)))
            context.concatenate(transform(x: faceX, y: faceY, angle: faceAngle, around: 18))
            if smile {
                let line = Path { path in
                    path.move(to: CGPoint(x: 15, y: mouth))
                    path.addCurve(to: CGPoint(x: 21, y: mouth), control1: CGPoint(x: 17, y: mouth + 1), control2: CGPoint(x: 19, y: mouth + 1))
                }
                context.stroke(line, with: .color(ink), style: StrokeStyle(lineWidth: 1, lineCap: .round))
            } else {
                let half = Path { $0.addArc(center: .zero, radius: 1, startAngle: .zero, endAngle: .degrees(180), clockwise: false) }
                context.fill(half.applying(CGAffineTransform(a: 5, b: 0, c: 0, d: 3.75, tx: 18, ty: mouth)), with: .color(ink))
            }
            for eye in [14 - eyes, 20 + eyes] {
                context.fill(Path(ellipseIn: CGRect(x: eye, y: 14, width: 1.5, height: 2)), with: .color(ink))
            }
        }
    }

    /// A room without an icon: a soft marbled tile, on an 80 x 80 canvas.
    struct Marble: Equatable {
        struct Blob: Equatable { let color: UInt32; let x, y, angle: Double }
        let background: UInt32
        let first, second: Blob
        let scale: Double

        init(_ name: String) {
            let n = hash(name)
            func blob(_ i: Int) -> Blob {
                Blob(color: pick(n + i), x: unit(n * (i + 1), 8, 1), y: unit(n * (i + 1), 8, 2), angle: unit(n * (i + 1), 360, 1))
            }
            background = pick(n)
            first = blob(1)
            second = blob(2)
            scale = 1.2 + unit(n * 3, 4) / 10
        }

        func draw(_ context: inout GraphicsContext, size: CGSize) {
            let side = size.width / 80
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(hex: background)))
            for (blob, points, mode) in [(first, Self.firstShape, GraphicsContext.BlendMode.normal), (second, Self.secondShape, .overlay)] {
                var layer = context
                layer.blendMode = mode
                // The web blurs the shape before its transform scales it.
                layer.addFilter(.blur(radius: 7 * scale * side))
                let shape = Path { $0.addLines(points.map { CGPoint(x: $0.0, y: $0.1) }); $0.closeSubpath() }
                    .applying(transform(x: blob.x, y: blob.y, angle: blob.angle, around: 40, scale: scale))
                    .applying(CGAffineTransform(scaleX: side, y: side))
                layer.fill(shape, with: .color(Color(hex: blob.color)))
            }
        }

        private static let firstShape: [(Double, Double)] = [
            (32.414, 59.35), (50.376, 70.5), (72.5, 70.5), (72.5, -0.5), (33.728, -0.5), (26.5, 13.381), (45.557, 40.461)]
        private static let secondShape: [(Double, Double)] = [
            (22.216, 24), (0, 46.75), (14.108, 84.879), (78, 86), (74.919, 26.724), (52.541, 30.729), (65.513, 50.915), (42.163, 78.31)]
    }
}
