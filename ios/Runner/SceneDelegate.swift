import Flutter
import UIKit
import share_handler_ios

class SceneDelegate: FlutterSceneDelegate {
  // PDF/slika otvorena "u Kalkulino" (Mail, WhatsApp, Viber, Files) stiže kao
  // file:// URL. Flutter ga prosljeđuje share_handler-u samo kao događaj, pa
  // se izgubi ako Dart još ne sluša (aplikacija tek pokrenuta). Ovdje ga
  // predajemo i kao početni fajl; Dart ignoriše duplikate.
  override func scene(
    _ scene: UIScene,
    willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    super.scene(scene, willConnectTo: session, options: connectionOptions)
    connectionOptions.urlContexts.forEach { predaj($0.url) }
  }

  override func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
    super.scene(scene, openURLContexts: URLContexts)
    URLContexts.forEach { predaj($0.url) }
  }

  private func predaj(_ url: URL) {
    _ = SwiftShareHandlerIosPlatform.instance.application(
      UIApplication.shared,
      didFinishLaunchingWithOptions: [UIApplication.LaunchOptionsKey.url: url]
    )
  }
}
