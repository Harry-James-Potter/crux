import SwiftUI
import UIKit

@main
struct CruxApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model = AppModel()
    /// The opening plays once, as the app starts (not in the UI tests, unless they ask with -Launch).
    @State private var opening = !CruxApp.arguments.contains("-UITesting") || CruxApp.arguments.contains("-Launch")

    private static let arguments = ProcessInfo.processInfo.arguments

    var body: some Scene {
        WindowGroup {
            ZStack {
                RootView()
                if opening {
                    LaunchView(holds: CruxApp.arguments.contains("-Launch")) {
                        withAnimation(.easeOut(duration: 0.45)) { opening = false }
                    }
                    .transition(.opacity)
                    .zIndex(1)
                }
            }
            .environment(model)
            .tint(Theme.accent)
            .preferredColorScheme(model.appearance.scheme)
            .onAppear { model.activate() }
            .onChange(of: model.needsPortrait, initial: true) { _, upright in Orientation.keep(upright: upright) }
        }
    }
}

/// The iPhone stays upright. The iPad turns any way (on a stand by the table, landscape suits it), except while its
/// camera is in use.
final class AppDelegate: NSObject, UIApplicationDelegate {
    static var orientations: UIInterfaceOrientationMask = UIDevice.current.userInterfaceIdiom == .pad ? .all : .portrait

    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        AppDelegate.orientations
    }
}

enum Orientation {
    static func keep(upright: Bool) {
        guard UIDevice.current.userInterfaceIdiom == .pad else { return }
        let mask: UIInterfaceOrientationMask = upright ? .portrait : .all
        guard AppDelegate.orientations != mask else { return }
        AppDelegate.orientations = mask
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            // Every screen shown asks again, the set screen and sheets over the tabs included.
            var controller = scene.keyWindow?.rootViewController
            while let c = controller {
                c.setNeedsUpdateOfSupportedInterfaceOrientations()
                controller = c.presentedViewController
            }
            if upright { scene.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait)) { _ in } }
        }
    }
}
