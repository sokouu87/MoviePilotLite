import Flutter
import UIKit

public class NativeLiquidTabBarPlugin: NSObject, FlutterPlugin {
  public static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "native_liquid_tab_bar", binaryMessenger: registrar.messenger())
    let instance = NativeLiquidTabBarPlugin()
    registrar.addMethodCallDelegate(instance, channel: channel)

    let factory = NativeTabBarFactory(messenger: registrar.messenger())
    registrar.register(factory, withId: "NativeTabBar")
    registrar.register(NativeGlassSurfaceFactory(), withId: "NativeGlassSurface")
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    if call.method == "isLiquidGlassSupported" {
      if #available(iOS 26, *) {
        result(true)
      } else {
        result(false)
      }
    } else {
      result(FlutterMethodNotImplemented)
    }
  }
}

private final class NativeGlassSurfaceFactory: NSObject, FlutterPlatformViewFactory {
  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    FlutterStandardMessageCodec.sharedInstance()
  }

  func create(
    withFrame frame: CGRect,
    viewIdentifier viewId: Int64,
    arguments args: Any?
  ) -> FlutterPlatformView {
    NativeGlassSurfaceView(frame: frame, isDark: args as? Bool ?? false)
  }
}

private final class NativeGlassSurfaceView: NSObject, FlutterPlatformView {
  private let surface: UIVisualEffectView

  init(frame: CGRect, isDark: Bool) {
    if #available(iOS 26, *) {
      let glass = UIVisualEffectView(effect: UIGlassEffect(style: .regular))
      glass.cornerConfiguration = .capsule()
      surface = glass
    } else {
      surface = UIVisualEffectView(effect: UIBlurEffect(style: .systemMaterial))
    }
    super.init()
    surface.frame = frame
    surface.overrideUserInterfaceStyle = isDark ? .dark : .light
    surface.isUserInteractionEnabled = false
    surface.accessibilityElementsHidden = true
  }

  func view() -> UIView { surface }
}
