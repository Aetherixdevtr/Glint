import Foundation

/// A static opacity map. Warping a second noise field around the first produces
/// thin folds inside diffuse clouds. The compositor moves the maps independently.
public enum SmokeTexture {
    public static let width = 560
    public static let height = 112

    public static func pixels(seed: Int) -> [UInt8] {
        var result = [UInt8](repeating: 0, count: width * height)
        let offset = Double(seed) * 27.14
        for row in 0..<height {
            let y = Double(row) / Double(height) - 0.5
            for col in 0..<width {
                let x = Double(col) / Double(width) * 5 + offset
                let twist = turbulence(x * 1.35, y * 2 + offset)
                let drift = turbulence(x + twist, y * 1.7 + 9)
                let fold = turbulence(x * 1.8 - drift, y * 3.5 + twist)
                let d = abs(y + drift * 0.23 + fold * 0.095)
                let haze = exp(-d * d * 25) * (0.44 + 0.24 * twist)
                let ridge = exp(-d * 32) * (0.53 + 0.32 * fold)
                result[row * width + col] = UInt8(clamping: Int(255 * (haze + ridge)))
            }
        }
        return result
    }

    private static func turbulence(_ x: Double, _ y: Double) -> Double {
        var u = x, v = y, sum = 0.0, gain = 0.68
        for _ in 0..<5 {
            sum += noise(u, v) * gain
            (u, v) = (1.68 * u - 1.24 * v, 1.24 * u + 1.68 * v)
            gain *= 0.48
        }
        return sum
    }

    private static func noise(_ x: Double, _ y: Double) -> Double {
        func hash(_ a: Int, _ b: Int) -> Double {
            var n = UInt32(truncatingIfNeeded: a &* 374761393 &+ b &* 668265263)
            n = (n ^ (n >> 13)) &* 1274126177
            return Double(n ^ (n >> 16)) / 2147483648 - 1
        }
        func smooth(_ t: Double) -> Double { t * t * (3 - 2 * t) }
        let i = Int(floor(x)), j = Int(floor(y))
        let u = smooth(x - Double(i)), v = smooth(y - Double(j))
        let top = hash(i, j) * (1 - u) + hash(i + 1, j) * u
        let bottom = hash(i, j + 1) * (1 - u) + hash(i + 1, j + 1) * u
        return top * (1 - v) + bottom * v
    }
}
