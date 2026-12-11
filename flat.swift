import Foundation
import CoreGraphics
import simd

// Builds a crease-free base: flat paper, the title, the illustration (in its moved position), the dandelion head and the
// plain ball, each laid down as clean ink. Everything else is then drawn onto it by `compose`.
@main struct Flat {
    static func main() {
        let args = CommandLine.arguments
        let out = args[1]
        func opt(_ name: String, _ d: Double) -> Double { args.firstIndex(of: name).map { Double(args[$0 + 1])! } ?? d }
        let clean = loadImage("clean.png"), src = loadImage("src.jpg")
        let tY = loadImage("tm_y.png"), tG = loadImage("tm_g.png")
        let w = clean.w, h = clean.h
        let blu = SIMD3<Float>(27, 76, 169) / 255, yel = SIMD3<Float>(221, 202, 2) / 255, grn = SIMD3<Float>(70, 181, 25) / 255
        var img = Img(w: w, h: h, px: [Float](repeating: 0, count: w * h * 3), space: clean.space)
        for y in 0..<h { for x in 0..<w { img.set(x, y, blu) } }

        // Title.
        for y in 0..<tY.h { for x in 0..<w {
            let ay = tY.px[(y * w + x) * 3], ag = tG.px[(y * w + x) * 3] * (1 - ay)
            if ay > 0 || ag > 0 { img.set(x, y, blu * (1 - ay - ag) + grn * ag + yel * ay) }
        } }

        // Illustration: white ink lifted off the paper as an alpha. Paper creases are white too, so a piece only counts
        // as ink if it is big, or small but as solidly white as the drawing's own strokes.
        let top = 480, bh = 1320 - 480, shift = 42
        var sB = [Float](repeating: 0, count: w * bh), eB = sB
        for y in 0..<bh { for x in 0..<w { (sB[y * w + x], eB[y * w + x]) = fit(clean.at(x, y + top), blu) } }
        var seed = [Bool](repeating: false, count: w * bh)
        for y in (488 - top)..<(1314 - top) { for x in 0..<1097 { let i = y * w + x; seed[i] = sB[i] > 0.35 && eB[i] < 0.2 } }
        var strong = [Bool](repeating: false, count: w * bh), seen = strong
        let bigPx = Int(opt("--big", 400)), peakMin = Float(opt("--peak", 0.9)), meanMin = Float(opt("--mean", 0.62))
        var kept = 0, dropped = 0
        var dbg = clean
        for start in 0..<(w * bh) where seed[start] && !seen[start] {
            var stack = [start], comp: [Int] = []
            seen[start] = true
            while let i = stack.popLast() {
                comp.append(i)
                let x = i % w, y = i / w
                for dy in -1...1 { for dx in -1...1 {
                    let nx = x + dx, ny = y + dy
                    guard nx >= 0, nx < w, ny >= 0, ny < bh else { continue }
                    let j = ny * w + nx
                    if seed[j] && !seen[j] { seen[j] = true; stack.append(j) }
                } }
            }
            let peak = comp.map { sB[$0] }.max()!, mean = comp.map { sB[$0] }.reduce(0, +) / Float(comp.count)
            let isInk = comp.count >= bigPx || (comp.count >= 5 && peak >= peakMin && mean >= meanMin)
            if comp.count < bigPx {
                let xs = comp.map { $0 % w }, ys = comp.map { $0 / w + top }
                print(String(format: "%@ piece %4d px  x %4d...%4d  y %4d...%4d  peak %.2f mean %.2f", isInk ? "keep" : "DROP", comp.count, xs.min()!, xs.max()!, ys.min()!, ys.max()!, peak, mean))
                for i in comp { dbg.set(i % w, i / w + top, isInk ? SIMD3(0, 1, 0) : SIMD3(1, 0, 0)) }
            }
            if isInk { kept += 1; for i in comp { strong[i] = true } } else { dropped += 1 }
        }
        print("ink pieces kept", kept, "| dropped as crease", dropped)
        if args.contains("--debug") { saveImage(dbg, "flat_pieces.png") }
        let near = dilate(strong, w, bh, 2)
        for y in 0..<bh { for x in 0..<w {
            let i = y * w + x
            guard near[i] && eB[i] < 0.25 else { continue }
            let a = max(0, min(1, (sB[i] - 0.12) / 0.80))
            if a > 0, y + top + shift < h { let o = img.at(x, y + top + shift); img.set(x, y + top + shift, o + a * (white - o)) }
        } }

        // Dandelion head and the top of its stem, read off the original where the paper behind it was bare.
        for y in 362..<430 { for x in 984..<w {
            let f = fit(src.at(x, y), blu)
            guard f.err < 0.12, f.s > 0 else { continue }
            let a = f.s * smoothstep(Float(opt("--dlo", 0.06)), Float(opt("--dhi", 0.14)), f.s) * (1 - smoothstep(425, 429, Float(y)))
            if a > 0.004 { let o = img.at(x, y); img.set(x, y, o + a * (white - o)) }
        } }

        // The ball, as a plain disc.
        let bcx = 151.53, bcy = 1595.21, bR = 96.06
        for y in 1490..<h { for x in 40..<260 {
            let cov = Float(max(0, min(1, bR + 0.5 - hypot(Double(x) - bcx, Double(y) - bcy))))
            if cov > 0 { let o = img.at(x, y); img.set(x, y, o + cov * (yel - o)) }
        } }
        saveImage(img, out)
    }
}
