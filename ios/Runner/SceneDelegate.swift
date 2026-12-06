import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  private var frostedChannels: FrostedChannels? {
    (UIApplication.shared.delegate as? AppDelegate)?.frostedChannels
  }

  override func scene(
    _ scene: UIScene,
    willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    let urls = connectionOptions.urlContexts.map(\.url)
      + connectionOptions.userActivities.compactMap(\.webpageURL)
    frostedChannels?.receiveLinks(urls, initial: true)
    super.scene(scene, willConnectTo: session, options: connectionOptions)
  }

  override func scene(_ scene: UIScene, openURLContexts contexts: Set<UIOpenURLContext>) {
    super.scene(scene, openURLContexts: contexts)
    frostedChannels?.receiveLinks(contexts.map(\.url))
  }

  override func scene(_ scene: UIScene, continue userActivity: NSUserActivity) {
    super.scene(scene, continue: userActivity)
    if let url = userActivity.webpageURL {
      frostedChannels?.receiveLinks([url])
    }
  }
}
