import Cocoa
import FlutterMacOS
import window_manager

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    // Make the Flutter surface transparent so the blur view behind shows through.
    flutterViewController.backgroundColor = .clear

    let effectView = NSVisualEffectView()
    effectView.material = .hudWindow
    effectView.blendingMode = .behindWindow
    effectView.state = .active

    let container = NSViewController()
    container.view = effectView
    container.addChild(flutterViewController)
    flutterViewController.view.frame = effectView.bounds
    flutterViewController.view.autoresizingMask = [.width, .height]
    effectView.addSubview(flutterViewController.view)

    let windowFrame = self.frame
    self.contentViewController = container
    self.setFrame(windowFrame, display: true)
    self.isOpaque = false
    self.backgroundColor = .clear

    RegisterGeneratedPlugins(registry: flutterViewController)

    // Lets the Dart side ask whether a drag is in progress.
    let channel = FlutterMethodChannel(
      name: "narada/window",
      binaryMessenger: flutterViewController.engine.binaryMessenger)
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "pressedMouseButtons":
        result(NSEvent.pressedMouseButtons)
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    super.awakeFromNib()
  }

  // Show no window at launch, only the menu bar icon.
  override public func order(_ place: NSWindow.OrderingMode, relativeTo otherWin: Int) {
    super.order(place, relativeTo: otherWin)
    hiddenWindowAtLaunch()
  }
}
