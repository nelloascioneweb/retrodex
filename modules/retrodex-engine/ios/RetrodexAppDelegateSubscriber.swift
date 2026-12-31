import ExpoModulesCore
import UIKit

// The app's screens are portrait only, the games landscape only, unless the
// player chose to play upright (RetrodexGameLauncher.upright). The game has
// its own window (SDL's), so the choice is made per window: SDL's window is
// landscape or upright, every other window portrait. Answering "landscape" for the app's
// own window while a game starts would crash UIKit when a portrait-only
// screen (such as a React Native modal) is still on it.
public class RetrodexAppDelegateSubscriber: ExpoAppDelegateSubscriber {
  static var gameRunning = false

  static func isGameWindow(_ window: UIWindow?) -> Bool {
    guard let window else { return false }
    return NSStringFromClass(type(of: window)) == "SDL_uikitwindow"
  }

  public func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
    // GBA/DS games (RetrodexEmulator.mm): the game screen says (DS turns freely).
    if let window, NSStringFromClass(type(of: window)) == "RetrodexEmuWindow" {
      return window.rootViewController?.supportedInterfaceOrientations ?? .landscape
    }
    return RetrodexAppDelegateSubscriber.isGameWindow(window) && !RetrodexGameLauncher.upright ? .landscape : .portrait
  }
}
