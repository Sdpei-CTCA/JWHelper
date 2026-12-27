import Flutter
import LocalAuthentication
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
      let messenger = registrar.messenger()
      registrar.register(
        NativeLiquidGlassViewFactory(messenger: messenger),
        withId: "edu.sdpei.JWSystem/native_liquid_glass"
      )
      registrar.register(
        NativeLiquidTabBarViewFactory(messenger: messenger),
        withId: "edu.sdpei.JWSystem/native_liquid_tab_bar"
      )
      registrar.register(
        NativeLiquidButtonViewFactory(messenger: messenger),
        withId: "edu.sdpei.JWSystem/native_liquid_button"
      )

      let biometricChannel = FlutterMethodChannel(
        name: "edu.sdpei.JWSystem/biometric_auth",
        binaryMessenger: messenger
      )
      biometricChannel.setMethodCallHandler { call, result in
        switch call.method {
        case "checkAvailability":
          let context = LAContext()
          var error: NSError?
          let available = context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error)
          let bioType = context.biometryType
          let hasBiometric = available && (bioType == .faceID || bioType == .touchID)
          let label: String
          if !available {
            label = "不可用"
          } else if bioType == .faceID {
            label = "面容 ID"
          } else if bioType == .touchID {
            label = "触控 ID"
          } else {
            label = "锁屏密码"
          }
          result([
            "available": available,
            "hasBiometric": hasBiometric,
            "label": label,
          ])
        case "authenticate":
          let args = call.arguments as? [String: Any]
          let reason = (args?["reason"] as? String) ?? "请验证您的身份"
          let context = LAContext()
          context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { success, evalError in
            DispatchQueue.main.async {
              if success {
                result(["success": true, "cancelled": false, "message": ""])
                return
              }
              let nsError = evalError as NSError?
              let code = nsError.map { LAError.Code(rawValue: $0.code) } ?? nil
              let cancelled = (code == .userCancel || code == .systemCancel || code == .appCancel)
              result([
                "success": false,
                "cancelled": cancelled,
                "message": cancelled ? "已取消验证" : (nsError?.localizedDescription ?? "验证失败"),
              ])
            }
          }
        default:
          result(FlutterMethodNotImplemented)
        }
      }
    }

    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }
}

private func parseArgbColor(_ argbNumber: NSNumber?) -> UIColor? {
  guard let number = argbNumber else { return nil }
  let value = number.uint32Value
  let a = CGFloat((value >> 24) & 0xFF) / 255.0
  let r = CGFloat((value >> 16) & 0xFF) / 255.0
  let g = CGFloat((value >> 8) & 0xFF) / 255.0
  let b = CGFloat(value & 0xFF) / 255.0
  return UIColor(red: r, green: g, blue: b, alpha: a)
}

// MARK: - 1. Native Liquid Glass Surface (UIVisualEffectView + UIGlassEffect)

/// 透传全部触摸事件给 Flutter 层的容器，避免原生玻璃背景拦截按钮与滚动手势。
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

/// 纯净原生 iOS 26 `UIGlassEffect` 液态玻璃背景视图：
/// - iOS 26+ 默认不叠加重度不透明 tint，完整保留系统原生光学折射、色散与镜面高光；
/// - 0% 不透明度直接隐藏，1%–49% 切至 `.clear` 高通透玻璃，50%–100% 切至 `.regular`；
/// - iOS 15–18 自动回退系统原生 `UIBlurEffect` 材质梯度。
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
    let tintColor = parseArgbColor(args["tintArgb"] as? NSNumber)

    effectView.overrideUserInterfaceStyle = isDark ? .dark : .light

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
}

// MARK: - 2. Native iOS 26 Liquid Glass UITabBar

private final class NativeLiquidTabBarViewFactory: NSObject, FlutterPlatformViewFactory {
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
    return NativeLiquidTabBarPlatformView(
      frame: frame,
      viewIdentifier: viewId,
      arguments: args as? [String: Any],
      messenger: messenger
    )
  }
}

/// 真正的原生 UIKit `UITabBar`：
/// 在 iOS 26+ 上自动呈现系统级悬浮液态玻璃胶囊、原生 SF Symbols 图标、
/// 实时跟手液态折射放大透镜与系统弹簧动效，不再由 Flutter 模拟绘制。
private final class NativeLiquidTabBarPlatformView: NSObject, FlutterPlatformView, UITabBarDelegate {
  private let containerView: UIView
  private let tabBar: UITabBar
  private let channel: FlutterMethodChannel
  private var lastItemsSignature: String = ""

  init(
    frame: CGRect,
    viewIdentifier viewId: Int64,
    arguments: [String: Any]?,
    messenger: FlutterBinaryMessenger
  ) {
    containerView = UIView(frame: frame)
    containerView.backgroundColor = .clear
    containerView.isOpaque = false

    tabBar = UITabBar(frame: .zero)
    tabBar.translatesAutoresizingMaskIntoConstraints = false
    containerView.addSubview(tabBar)

    NSLayoutConstraint.activate([
      tabBar.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
      tabBar.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),
      tabBar.bottomAnchor.constraint(equalTo: containerView.bottomAnchor),
    ])

    channel = FlutterMethodChannel(
      name: "edu.sdpei.JWSystem/native_liquid_tab_bar_\(viewId)",
      binaryMessenger: messenger
    )

    super.init()
    tabBar.delegate = self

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
    tabBar.delegate = nil
    channel.setMethodCallHandler(nil)
  }

  func view() -> UIView {
    return containerView
  }

  func tabBar(_ tabBar: UITabBar, didSelect item: UITabBarItem) {
    channel.invokeMethod("onTabSelected", arguments: ["index": item.tag])
  }

  private func apply(args: [String: Any]) {
    let isDark = (args["isDark"] as? Bool) ?? false
    let selectedIndex = (args["selectedIndex"] as? NSNumber)?.intValue ?? 0
    let tintColor = parseArgbColor(args["tintArgb"] as? NSNumber) ?? .systemBlue
    let rawOpacity = (args["opacity"] as? NSNumber)?.doubleValue ?? 1.0
    let opacity = min(max(rawOpacity, 0.0), 1.0)

    containerView.overrideUserInterfaceStyle = isDark ? .dark : .light
    tabBar.overrideUserInterfaceStyle = isDark ? .dark : .light
    tabBar.tintColor = tintColor

    if let rawItems = args["items"] as? [[String: Any]] {
      let sig = rawItems.map {
        "\($0["label"] ?? "")|\($0["symbol"] ?? "")|\($0["selectedSymbol"] ?? "")"
      }.joined(separator: ";")
      if sig != lastItemsSignature {
        lastItemsSignature = sig
        let items = rawItems.enumerated().map { index, dict -> UITabBarItem in
          let title = (dict["label"] as? String) ?? ""
          let symbol = (dict["symbol"] as? String) ?? "circle"
          let selectedSymbol = (dict["selectedSymbol"] as? String) ?? symbol
          let image = UIImage(systemName: symbol)
          let selectedImage = UIImage(systemName: selectedSymbol) ?? image
          let item = UITabBarItem(title: title, image: image, selectedImage: selectedImage)
          item.tag = index
          return item
        }
        tabBar.setItems(items, animated: false)
      }
    }

    if let items = tabBar.items, selectedIndex >= 0, selectedIndex < items.count {
      if tabBar.selectedItem !== items[selectedIndex] {
        tabBar.selectedItem = items[selectedIndex]
      }
    }

    // 重要：iOS 26 上切勿覆盖 standardAppearance.backgroundColor，否则会破坏系统原生液态玻璃！
    // 仅当用户主动调为 0% 全透明时使用透明背景外观；其余情况全部交给 iOS 26 原生 Liquid Glass。
    if opacity <= 0.005 {
      let transparent = UITabBarAppearance()
      transparent.configureWithTransparentBackground()
      tabBar.standardAppearance = transparent
      if #available(iOS 15.0, *) {
        tabBar.scrollEdgeAppearance = transparent
      }
    } else {
      #if compiler(>=6.2)
      if #available(iOS 26.0, *) {
        let defaultAppearance = UITabBarAppearance()
        defaultAppearance.configureWithDefaultBackground()
        tabBar.standardAppearance = defaultAppearance
        tabBar.scrollEdgeAppearance = nil
        return
      }
      #endif
      let appearance = UITabBarAppearance()
      appearance.configureWithDefaultBackground()
      tabBar.standardAppearance = appearance
      if #available(iOS 15.0, *) {
        tabBar.scrollEdgeAppearance = appearance
      }
    }
  }
}

// MARK: - 3. Native iOS 26 Liquid Glass UIButton (.glass() / .prominentGlass())

private final class NativeLiquidButtonViewFactory: NSObject, FlutterPlatformViewFactory {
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
    return NativeLiquidButtonPlatformView(
      frame: frame,
      viewIdentifier: viewId,
      arguments: args as? [String: Any],
      messenger: messenger
    )
  }
}

/// 真正的原生 iOS 26 `UIButton.Configuration.glass()` / `.prominentGlass()` 按钮，
/// 用于课表右下角「更多功能」悬浮按钮与扇形弹出的功能胶囊按钮。
private final class NativeLiquidButtonPlatformView: NSObject, FlutterPlatformView {
  private let containerView: UIView
  private let button: UIButton
  private let channel: FlutterMethodChannel

  init(
    frame: CGRect,
    viewIdentifier viewId: Int64,
    arguments: [String: Any]?,
    messenger: FlutterBinaryMessenger
  ) {
    containerView = UIView(frame: frame)
    containerView.backgroundColor = .clear
    containerView.isOpaque = false

    button = UIButton(type: .system)
    button.translatesAutoresizingMaskIntoConstraints = false
    containerView.addSubview(button)

    NSLayoutConstraint.activate([
      button.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
      button.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),
      button.topAnchor.constraint(equalTo: containerView.topAnchor),
      button.bottomAnchor.constraint(equalTo: containerView.bottomAnchor),
    ])

    channel = FlutterMethodChannel(
      name: "edu.sdpei.JWSystem/native_liquid_button_\(viewId)",
      binaryMessenger: messenger
    )

    super.init()

    button.addTarget(self, action: #selector(handleTap), for: .touchUpInside)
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
    return containerView
  }

  @objc private func handleTap() {
    channel.invokeMethod("onTap", arguments: nil)
  }

  private func apply(args: [String: Any]) {
    let isDark = (args["isDark"] as? Bool) ?? false
    let title = (args["title"] as? String) ?? ""
    let symbol = (args["symbol"] as? String) ?? "square.grid.2x2.fill"
    let iconSize = CGFloat((args["iconSize"] as? NSNumber)?.doubleValue ?? 18.0)
    let prominent = (args["prominent"] as? Bool) ?? false
    let clearStyle = (args["clearStyle"] as? Bool) ?? false
    let tintColor = parseArgbColor(args["tintArgb"] as? NSNumber)
    let fgColor = parseArgbColor(args["foregroundArgb"] as? NSNumber)

    containerView.overrideUserInterfaceStyle = isDark ? .dark : .light
    button.overrideUserInterfaceStyle = isDark ? .dark : .light

    let symbolConfig = UIImage.SymbolConfiguration(pointSize: iconSize, weight: .semibold)
    let image = UIImage(systemName: symbol, withConfiguration: symbolConfig)

    #if compiler(>=6.2)
    if #available(iOS 26.0, *) {
      var config: UIButton.Configuration
      if prominent {
        config = UIButton.Configuration.prominentGlass()
        if let tint = tintColor {
          config.baseBackgroundColor = tint
        }
      } else if clearStyle {
        config = UIButton.Configuration.clearGlass()
      } else {
        config = UIButton.Configuration.glass()
      }
      config.cornerStyle = .capsule
      config.image = image
      if !title.isEmpty {
        var attributed = AttributedString(title)
        attributed.font = UIFont.systemFont(ofSize: 13.5, weight: .semibold)
        config.attributedTitle = attributed
        config.imagePadding = 6
        config.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 14, bottom: 8, trailing: 16)
      } else {
        config.title = nil
        config.contentInsets = .zero
      }
      if let fg = fgColor {
        config.baseForegroundColor = fg
      }
      button.configuration = config
      return
    }
    #endif

    if #available(iOS 15.0, *) {
      var config = prominent ? UIButton.Configuration.filled() : UIButton.Configuration.tinted()
      config.cornerStyle = .capsule
      config.image = image
      if !title.isEmpty {
        config.title = title
        config.imagePadding = 6
      } else {
        config.title = nil
        config.contentInsets = .zero
      }
      if let tint = tintColor {
        config.baseBackgroundColor = tint
      }
      if let fg = fgColor {
        config.baseForegroundColor = fg
      }
      button.configuration = config
    } else {
      button.setImage(image, for: .normal)
      button.setTitle(title.isEmpty ? nil : title, for: .normal)
      button.tintColor = fgColor ?? tintColor ?? .systemBlue
    }
  }
}
