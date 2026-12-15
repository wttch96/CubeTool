import SwiftUI

@main
struct CubeToolApp: App {
    var body: some Scene {
        WindowGroup {
            #if os(iOS)
            TrainingScanTabs()
            #else
            TrainingHome()
            #endif
        }
    }
}
