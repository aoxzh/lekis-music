import Cocoa
import CoreWLAN
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  private var openAudioChannel: FlutterMethodChannel?
  private var windowChannel: FlutterMethodChannel?
  private var pendingOpenPaths: [String] = []
  private var openAudioDartReady = false
  private var closeToTrayEnabled = false

  func attachOpenAudioChannel(_ channel: FlutterMethodChannel) {
    openAudioChannel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(FlutterMethodNotImplemented)
        return
      }
      if call.method == "getInitialFiles" {
        self.openAudioDartReady = true
        let copy = self.pendingOpenPaths
        self.pendingOpenPaths.removeAll()
        result(copy)
        return
      }
      result(FlutterMethodNotImplemented)
    }
  }

  func attachWindowChannel(_ channel: FlutterMethodChannel) {
    windowChannel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(FlutterMethodNotImplemented)
        return
      }
      switch call.method {
      case "setCloseToTray":
        self.closeToTrayEnabled = (call.arguments as? Bool) ?? false
        result(nil)
      case "setWindowTitle":
        if let title = call.arguments as? String, !title.isEmpty {
          self.mainFlutterWindow?.title = title
        }
        result(nil)
      case "getWifiSsid":
        let raw = CWWiFiClient.shared().interface()?.ssid()?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let ssid = raw, !ssid.isEmpty, ssid.lowercased() != "<redacted>" {
          result(ssid)
        } else {
          result(nil)
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  override func application(_ application: NSApplication, open urls: [URL]) {
    let paths = urls.filter { $0.isFileURL }.map { $0.path }.filter { !$0.isEmpty }
    guard !paths.isEmpty else { return }
    if openAudioDartReady, let channel = openAudioChannel {
      channel.invokeMethod("onOpenAudioFiles", arguments: paths)
    } else {
      pendingOpenPaths.append(contentsOf: paths)
    }
  }

  override func applicationDidFinishLaunching(_ notification: Notification) {
    super.applicationDidFinishLaunching(notification)
    let appName =
      Bundle.main.localizedInfoDictionary?["CFBundleDisplayName"] as? String
      ?? Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
      ?? "Lekis Music"
    if let appMenu = NSApp.mainMenu?.items.first?.submenu {
      appMenu.title = appName
      for item in appMenu.items where item.title.contains("APP_NAME") {
        item.title = item.title.replacingOccurrences(of: "APP_NAME", with: appName)
      }
    }
  }

  override func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
    if !flag {
      if let window = mainFlutterWindow {
        if window.isMiniaturized {
          window.deminiaturize(nil)
        }
        window.makeKeyAndOrderFront(nil)
      } else {
        sender.windows.first?.makeKeyAndOrderFront(nil)
      }
      sender.activate(ignoringOtherApps: true)
    }
    return true
  }

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return !closeToTrayEnabled
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }
}
