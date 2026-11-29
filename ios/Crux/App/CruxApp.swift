import SwiftUI

@main
struct CruxApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .tint(Theme.accent)
                .preferredColorScheme(model.appearance.scheme)
                .onAppear { model.activate() }
        }
    }
}
