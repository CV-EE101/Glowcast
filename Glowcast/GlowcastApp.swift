import SwiftUI

@main
struct GlowcastApp: App {
    @State private var store = ForecastStore()
    @State private var settings = AppSettings()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(store)
                .environment(settings)
                .preferredColorScheme(.dark)
                .tint(Theme.golden)
        }
    }
}
