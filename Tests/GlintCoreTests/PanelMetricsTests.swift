import GlintCore
import Testing

@Test func panelFitsItsVisibleProvidersAndWindows() {
    for count in 0...6 {
        let compact = PanelMetrics(providers: count, rows: 1)
        let full = PanelMetrics(providers: count, rows: 2)
        for index in 0..<count {
            #expect(compact.tray.contains(compact.button(at: index)))
            if index > 0 { #expect(!compact.button(at: index - 1).intersects(compact.button(at: index))) }
        }
        if count > 0 {
            #expect(compact.track(at: 0).maxY < compact.footer)
            #expect(full.track(at: 1).maxY < full.footer)
            #expect(full.size.height - compact.size.height == 53)
        }
    }
    #expect(PanelMetrics(providers: 3, rows: 1).size.width < PanelMetrics(providers: 4, rows: 1).size.width)
}
