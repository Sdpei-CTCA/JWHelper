import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    if #available(iOS 10.0, *) {
      UNUserNotificationCenter.current().delegate = self as? UNUserNotificationCenterDelegate
    }
    GeneratedPluginRegistrant.register(with: self)

    if let registrar = self.registrar(forPlugin: "NativeLiquidGlassPlugin") {
      let factory = NativeLiquidGlassViewFactory(messenger: registrar.messenger())
      registrar.register(
        factory,
        withId: "edu.sdpei.JWSystem/native_liquid_glass"
      )
    }

    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }
}

/// 透传全部触摸事件给 Flutter 层的容器，避免原生玻璃背景拦截按钮与滚动手势；
/// 并在布局变化时同步更新旧版 iOS 胶囊圆角。
private final class PassThroughGlassHostView: UIView {
  var onLayout: (() -> Void)?

  override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
    return nil
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    onLayout?()
  }
}

private final class NativeLiquidGlassViewFactory: NSObject, FlutterPlatformViewFactory {
  private let messenger: FlutterBinaryMessenger

  init(messenger: FlutterBinaryMessenger) {
    self.messenger = messenger
    super.init()
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    return FlutterStandardMessageCodec.sharedInstance()
  }

  func create(
    withFrame frame: CGRect,
    viewIdentifier viewId: Int64,
    arguments args: Any?
  ) -> FlutterPlatformView {
    return NativeLiquidGlassPlatformView(
      frame: frame,
      viewIdentifier: viewId,
      arguments: args as? [String: Any],
      messenger: messenger
    )
  }
}

/// iOS 原生液态玻璃视图：
/// - iOS 26+（Xcode 26 SDK 编译）：使用真正的 `UIGlassEffect`（`.clear` / `.regular`）+ `UICornerConfiguration`，
///   全程保持 `effectView.alpha = 1.0`（遵循 Apple UIKit 规范，不触发离屏渲染破坏折射），
///   通过切换 `.clear`/`.regular` 材质与动态 `tintColor` 平滑响应 0%–100% 透明度设置；
/// - iOS 15–18 或旧版 Xcode 兜底：使用原生 `UIBlurEffect` 材质梯度 + 动态着色。
private final class NativeLiquidGlassPlatformView: NSObject, FlutterPlatformView {
  private let hostView: PassThroughGlassHostView
  private let effectView: UIVisualEffectView
  private let channel: FlutterMethodChannel
  private var isCapsuleFallback = false

  init(
    frame: CGRect,
    viewIdentifier viewId: Int64,
    arguments: [String: Any]?,
    messenger: FlutterBinaryMessenger
  ) {
    hostView = PassThroughGlassHostView(frame: frame)
    hostView.backgroundColor = .clear
    hostView.isOpaque = false
    hostView.isUserInteractionEnabled = false

    effectView = UIVisualEffectView(effect: nil)
    effectView.translatesAutoresizingMaskIntoConstraints = false
    effectView.isUserInteractionEnabled = false

    hostView.addSubview(effectView)
    NSLayoutConstraint.activate([
      effectView.leadingAnchor.constraint(equalTo: hostView.leadingAnchor),
      effectView.trailingAnchor.constraint(equalTo: hostView.trailingAnchor),
      effectView.topAnchor.constraint(equalTo: hostView.topAnchor),
      effectView.bottomAnchor.constraint(equalTo: hostView.bottomAnchor),
    ])

    channel = FlutterMethodChannel(
      name: "edu.sdpei.JWSystem/native_liquid_glass_\(viewId)",
      binaryMessenger: messenger
    )

    super.init()

    hostView.onLayout = { [weak self] in
      guard let self = self, self.isCapsuleFallback else { return }
      let minSide = min(self.hostView.bounds.height, self.hostView.bounds.width)
      if minSide > 0 {
        self.effectView.layer.cornerRadius = minSide / 2.0
      }
    }

    apply(args: arguments ?? [:])

    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(nil)
        return
      }
      if call.method == "update", let args = call.arguments as? [String: Any] {
        self.apply(args: args)
      }
      result(nil)
    }
  }

  deinit {
    channel.setMethodCallHandler(nil)
  }

  func view() -> UIView {
    return hostView
  }

  private func apply(args: [String: Any]) {
    let rawOpacity = (args["opacity"] as? NSNumber)?.doubleValue ?? 1.0
    let opacity = CGFloat(min(max(rawOpacity, 0.0), 1.0))
    let isDark = (args["isDark"] as? Bool) ?? false
    let styleName = (args["style"] as? String) ?? "auto"
    let interactive = (args["interactive"] as? Bool) ?? false
    let isCapsule = (args["capsule"] as? Bool) ?? false
    let topLeft = CGFloat((args["topLeft"] as? NSNumber)?.doubleValue ?? 0.0)
    let topRight = CGFloat((args["topRight"] as? NSNumber)?.doubleValue ?? 0.0)
    let bottomLeft = CGFloat((args["bottomLeft"] as? NSNumber)?.doubleValue ?? 0.0)
    let bottomRight = CGFloat((args["bottomRight"] as? NSNumber)?.doubleValue ?? 0.0)
    let tintColor = parseColor(args["tintArgb"] as? NSNumber)

    effectView.overrideUserInterfaceStyle = isDark ? .dark : .light

    // 完全透明时直接隐藏原生玻璃层，避免保留任何残留磨砂边界
    if opacity <= 0.005 {
      effectView.isHidden = true
      effectView.effect = nil
      return
    }
    effectView.isHidden = false
    effectView.alpha = 1.0

    #if compiler(>=6.2)
    if #available(iOS 26.0, *) {
      isCapsuleFallback = false
      let glassStyle: UIGlassEffect.Style
      if styleName == "clear" {
        glassStyle = .clear
      } else if styleName == "regular" {
        glassStyle = .regular
      } else {
        // auto: 透明度较低时切到高通透 .clear 液态玻璃，较高时切到 .regular
        glassStyle = opacity < 0.50 ? .clear : .regular
      }

      let glassEffect = UIGlassEffect(style: glassStyle)
      glassEffect.isInteractive = interactive
      glassEffect.tintColor = tintColor
      effectView.effect = glassEffect
      effectView.contentView.backgroundColor = .clear
      effectView.clipsToBounds = false
      effectView.layer.cornerRadius = 0

      if isCapsule {
        effectView.cornerConfiguration = .capsule()
      } else if topLeft > 0 || topRight > 0 || bottomLeft > 0 || bottomRight > 0 {
        effectView.cornerConfiguration = .corners(
          topLeftRadius: .fixed(topLeft),
          topRightRadius: .fixed(topRight),
          bottomLeftRadius: .fixed(bottomLeft),
          bottomRightRadius: .fixed(bottomRight)
        )
      } else {
        effectView.cornerConfiguration = .corners(radius: .fixed(0))
      }
      return
    }
    #endif

    // iOS 15–18 或旧版 Xcode 编译时的原生 UIBlurEffect 材质梯度回退
    let blurStyle: UIBlurEffect.Style
    if opacity < 0.35 {
      blurStyle = isDark ? .systemUltraThinMaterialDark : .systemUltraThinMaterialLight
    } else if opacity < 0.72 {
      blurStyle = isDark ? .systemThinMaterialDark : .systemThinMaterialLight
    } else {
      blurStyle = isDark ? .systemMaterialDark : .systemMaterialLight
    }
    effectView.effect = UIBlurEffect(style: blurStyle)
    effectView.contentView.backgroundColor = tintColor ?? .clear

    let maxRadius = max(max(topLeft, topRight), max(bottomLeft, bottomRight))
    if isCapsule {
      isCapsuleFallback = true
      effectView.clipsToBounds = true
      let minSide = min(hostView.bounds.height, hostView.bounds.width)
      effectView.layer.cornerRadius = minSide > 0 ? minSide / 2.0 : maxRadius
      effectView.layer.cornerCurve = .continuous
      effectView.layer.maskedCorners = [
        .layerMinXMinYCorner,
        .layerMaxXMinYCorner,
        .layerMinXMaxYCorner,
        .layerMaxXMaxYCorner,
      ]
    } else if maxRadius > 0 {
      isCapsuleFallback = false
      var mask: CACornerMask = []
      if topLeft > 0 { mask.insert(.layerMinXMinYCorner) }
      if topRight > 0 { mask.insert(.layerMaxXMinYCorner) }
      if bottomLeft > 0 { mask.insert(.layerMinXMaxYCorner) }
      if bottomRight > 0 { mask.insert(.layerMaxXMaxYCorner) }
      effectView.clipsToBounds = true
      effectView.layer.cornerRadius = maxRadius
      effectView.layer.cornerCurve = .continuous
      effectView.layer.maskedCorners = mask
    } else {
      isCapsuleFallback = false
      effectView.clipsToBounds = false
      effectView.layer.cornerRadius = 0
    }
  }

  private func parseColor(_ argbNumber: NSNumber?) -> UIColor? {
    guard let number = argbNumber else { return nil }
    let value = number.uint32Value
    let a = CGFloat((value >> 24) & 0xFF) / 255.0
    let r = CGFloat((value >> 16) & 0xFF) / 255.0
    let g = CGFloat((value >> 8) & 0xFF) / 255.0
    let b = CGFloat(value & 0xFF) / 255.0
    return UIColor(red: r, green: g, blue: b, alpha: a)
  }
}
