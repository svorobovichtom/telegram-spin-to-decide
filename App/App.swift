import UIKit
import TelegramShell

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }
}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: scene)
        // The demo runs in the dark theme (Telegram's Night), like the other concepts. Launch with -light to follow
        // the system appearance instead.
        if !ProcessInfo.processInfo.arguments.contains("-light") {
            window.overrideUserInterfaceStyle = .dark
        }
        // The demo opens straight in the group (DemoDinner); the other chats are the shell's.
        let feature = SpinToDecideFeature(members: DemoDinner.wheel)
        window.rootViewController = ShellApp.makeRoot(
            chats: [DemoDinner.chat] + DemoData.chats,
            startInChat: true,
            features: [feature, DemoScenario(feature: feature)]
        )
        window.makeKeyAndVisible()
        self.window = window
    }
}
