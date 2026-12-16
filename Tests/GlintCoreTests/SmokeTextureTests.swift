import Testing
import GlintCore

@Test func smokeHasTransparentEdgesAndDistinctFolds() {
    let pixels = SmokeTexture.pixels(seed: 1)
    #expect(pixels.count == SmokeTexture.width * SmokeTexture.height)
    #expect(pixels.prefix(SmokeTexture.width).allSatisfy { $0 < 60 })
    #expect(pixels.contains { $0 > 200 })
    #expect(pixels != SmokeTexture.pixels(seed: 2))
}
