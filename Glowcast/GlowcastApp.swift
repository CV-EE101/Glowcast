import SwiftUI

@main
struct GlowcastApp: App {
    @State private var store = ForecastStore()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(store)
                .preferredColorScheme(.dark)
                .tint(Theme.golden)
        }
    }
}
