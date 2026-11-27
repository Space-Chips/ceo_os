import Flutter
import UIKit

/// Hands Dart the APNs device token for this install.
///
/// Deliberately not a Firebase dependency: the app registers with Apple itself,
/// and the Edge Function signs its own provider token and posts to APNs
/// directly. That keeps one registry of devices — the `device_tokens` table —
/// instead of one here and one at a vendor that has to be kept in step with it.
///
/// Lives in its own file rather than inside AppDelegate because AppDelegate is
/// already 2000 lines carrying Screen Time, Live Activities and the focus
/// bridge; a fourth concern in there is a fourth reason to open it.
///
/// Wiring, one line in `AppDelegate.application(_:didFinishLaunchingWithOptions:)`,
/// after `GeneratedPluginRegistrant.register(with: self)`:
///
///     PushTokenBridge.shared.attach(registrar: registrar, application: application)
///
/// and two forwards from AppDelegate, which owns the delegate callbacks:
///
///     override func application(_ app: UIApplication,
///         didRegisterForRemoteNotificationsWithDeviceToken token: Data) {
///       PushTokenBridge.shared.didRegister(deviceToken: token)
///     }
///     override func application(_ app: UIApplication,
///         didFailToRegisterForRemoteNotificationsWithError error: Error) {
///       PushTokenBridge.shared.didFail(error: error)
///     }
final class PushTokenBridge: NSObject {
  static let shared = PushTokenBridge()

  private static let channelName = "com.wakeapp.ceoos/push"

  private var channel: FlutterMethodChannel?
  private weak var application: UIApplication?

  /// Registration is asynchronous and answers through a delegate callback, so
  /// the Dart result is parked here until Apple replies. Only one call is ever
  /// in flight: Dart serializes its side, and a second request while the first
  /// is pending is answered by the same reply.
  private var pending: [FlutterResult] = []

  private override init() {}

  func attach(registrar: FlutterPluginRegistrar, application: UIApplication) {
    self.application = application
    let channel = FlutterMethodChannel(
      name: PushTokenBridge.channelName,
      binaryMessenger: registrar.messenger()
    )
    channel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "registerForPush" else {
        result(FlutterMethodNotImplemented)
        return
      }
      self?.registerForPush(result: result)
    }
    self.channel = channel
  }

  private func registerForPush(result: @escaping FlutterResult) {
    guard let application = application else {
      result(nil)
      return
    }

    UNUserNotificationCenter.current().getNotificationSettings { settings in
      // Never asks for permission here. The app has one place that does that
      // (`NotificationCenter.requestPermissionsOnce`), owning the "ask once,
      // and never when it is already granted" rule — a second prompt from a
      // different layer is how a user gets asked twice.
      guard settings.authorizationStatus == .authorized
              || settings.authorizationStatus == .provisional else {
        result(nil)
        return
      }
      DispatchQueue.main.async {
        self.pending.append(result)
        application.registerForRemoteNotifications()
      }
    }
  }

  func didRegister(deviceToken: Data) {
    let token = deviceToken.map { String(format: "%02x", $0) }.joined()
    flush { $0(token) }
  }

  func didFail(error: Error) {
    NSLog("🔴PUSH APNs registration failed: %@", String(describing: error))
    flush { $0(nil) }
  }

  private func flush(_ answer: (FlutterResult) -> Void) {
    let waiting = pending
    pending = []
    waiting.forEach(answer)
  }
}
