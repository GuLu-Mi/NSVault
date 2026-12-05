import UIKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {}

final class VaultSceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let controller = VaultWebViewController()
        for context in options.urlContexts { controller.receive(context.url) }
        let window = UIWindow(windowScene: scene)
        window.rootViewController = controller
        self.window = window
        window.makeKeyAndVisible()
    }

    func scene(_ scene: UIScene, openURLContexts contexts: Set<UIOpenURLContext>) {
        for context in contexts { controller?.receive(context.url) }
    }

    // Opening Photos or Files does not end a foreground session. Going to the background does.
    func sceneDidEnterBackground(_ scene: UIScene) { controller?.setForeground(false) }
    func sceneWillEnterForeground(_ scene: UIScene) { controller?.setForeground(true) }

    private var controller: VaultWebViewController? { window?.rootViewController as? VaultWebViewController }
}
