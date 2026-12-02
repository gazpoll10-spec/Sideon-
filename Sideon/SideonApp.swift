import SwiftData
import SwiftUI

@main
struct SideonApp: App {
    var body: some Scene {
        WindowGroup {
            HomeView()
                .tint(Theme.lime)
                .preferredColorScheme(.dark)
        }
        .modelContainer(for: ShotRecord.self)
    }
}
