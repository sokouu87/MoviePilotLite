import Flutter
import UIKit

class NativeTabBarFactory: NSObject, FlutterPlatformViewFactory {
	private var messenger: FlutterBinaryMessenger

	init(messenger: FlutterBinaryMessenger) {
		self.messenger = messenger
		super.init()
	}

	func create(withFrame frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?)
		-> FlutterPlatformView
	{
		return NativeTabBarPlatformView(
			frame: frame,
			viewId: viewId,
			args: args,
			messenger: messenger
		)
	}

	func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
		return FlutterStandardMessageCodec.sharedInstance()
	}
}

class NativeTabBarPlatformView: NSObject, FlutterPlatformView {
	private let controller: LiquidGlassTabBarController

	init(frame: CGRect, viewId: Int64, args: Any?, messenger: FlutterBinaryMessenger) {
		self.controller = LiquidGlassTabBarController(
			viewId: viewId,
			messenger: messenger,
			args: args
		)
		super.init()
	}

	func view() -> UIView {
		return controller.view
	}
}

struct TabBarConfig: Equatable {
	var labels: [String] = []
	var symbols: [String] = []
	var calendarDays: [Int] = []
	var showLabels = true
	var actionButtonSymbol: String = ""  // Default to empty
	var tintColor: UIColor = .systemBlue
	var selectedIndex: Int = 0
	var isDark: Bool = false

	init(from dict: [String: Any]?) {
		guard let dict = dict else { return }
		if let l = dict["labels"] as? [String] { self.labels = l }
		if let s = dict["symbols"] as? [String] { self.symbols = s }
		if let days = dict["calendarDays"] as? [Int] { self.calendarDays = days }
		if let showLabels = dict["showLabels"] as? Bool { self.showLabels = showLabels }

		if let action = dict["actionButtonSymbol"] as? String {
			self.actionButtonSymbol = action
		}

		if let colorInt = dict["tintColor"] as? NSNumber {
			self.tintColor = TabBarConfig.uiColorFromARGB(colorInt.intValue)
		}
		if let idx = dict["selectedIndex"] as? Int {
			self.selectedIndex = idx
		}
		if let isDark = dict["isDark"] as? Bool {
			self.isDark = isDark
		}
	}

	func structuralChange(from other: TabBarConfig) -> Bool {
		return labels.count != other.labels.count || symbols.count != other.symbols.count
			|| showLabels != other.showLabels || (actionButtonSymbol.isEmpty != other.actionButtonSymbol.isEmpty)
	}

	func calendarDay(at index: Int) -> Int? {
		guard calendarDays.indices.contains(index), (1...31).contains(calendarDays[index]) else { return nil }
		return calendarDays[index]
	}

	private static func uiColorFromARGB(_ argb: Int) -> UIColor {
		let a = CGFloat((argb >> 24) & 0xFF) / 255.0
		let r = CGFloat((argb >> 16) & 0xFF) / 255.0
		let g = CGFloat((argb >> 8) & 0xFF) / 255.0
		let b = CGFloat(argb & 0xFF) / 255.0
		return UIColor(red: r, green: g, blue: b, alpha: a)
	}
}

class LiquidGlassTabBarController: UITabBarController, UITabBarControllerDelegate {
	private let channel: FlutterMethodChannel
	private var config: TabBarConfig
	private var currentAppearanceIsDark: Bool

	init(viewId: Int64, messenger: FlutterBinaryMessenger, args: Any?) {
		self.channel = FlutterMethodChannel(
			name: "NativeTabBar_\(viewId)",
			binaryMessenger: messenger
		)
		self.config = TabBarConfig(from: args as? [String: Any])
		self.currentAppearanceIsDark = config.isDark
		super.init(nibName: nil, bundle: nil)
	}

	required init?(coder: NSCoder) {
		fatalError("init(coder:) has not been implemented")
	}

	override func viewDidLoad() {
		super.viewDidLoad()

		self.view.backgroundColor = .clear
		self.view.isOpaque = false
		self.delegate = self
		overrideUserInterfaceStyle = config.isDark ? .dark : .light

		configureAppearance()
		performFullRebuild()

		channel.setMethodCallHandler { [weak self] call, result in
			self?.handle(call, result: result)
		}
	}

	override func viewDidLayoutSubviews() {
		super.viewDidLayoutSubviews()
		self.view.backgroundColor = .clear
	}

	private func configureAppearance() {
		if #available(iOS 26.0, *) {
			tabBar.isTranslucent = true
			tabBar.backgroundColor = .clear
			tabBar.barTintColor = nil
			tabBar.tintColor = config.tintColor
			tabBar.unselectedItemTintColor = .secondaryLabel
			return
		}

		let appearance = UITabBarAppearance()
		appearance.configureWithDefaultBackground()
		appearance.backgroundColor = .clear
		appearance.shadowColor = .clear
		appearance.backgroundEffect = UIBlurEffect(style: config.isDark ? .dark : .light)

		let itemAppearance = UITabBarItemAppearance()
		itemAppearance.normal.iconColor = .systemGray
		itemAppearance.selected.iconColor = config.tintColor

		appearance.stackedLayoutAppearance = itemAppearance
		appearance.inlineLayoutAppearance = itemAppearance
		appearance.compactInlineLayoutAppearance = itemAppearance

		tabBar.standardAppearance = appearance
		if #available(iOS 15.0, *) {
			tabBar.scrollEdgeAppearance = appearance
		}

		tabBar.isTranslucent = true
		tabBar.tintColor = config.tintColor
	}

	private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
		if call.method == "update", let dict = call.arguments as? [String: Any] {
			let newConfig = TabBarConfig(from: dict)
			let oldConfig = self.config

			if newConfig.structuralChange(from: oldConfig) {
				self.config = newConfig
				performFullRebuild()  // Destructive
			} else {
				// 2. Light Updates (In-Place)
				self.config = newConfig

				// A. Update Colors
				updateSelectionAndColors()

				for vc in viewControllers ?? [] where vc.tabBarItem.tag != 99 {
					let i = vc.tabBarItem.tag
					if oldConfig.calendarDay(at: i) != newConfig.calendarDay(at: i) {
						updateIcon(vc.tabBarItem)
					}
				}

				// B. Update Symbol In-Place (Fixes Jank)
				if oldConfig.actionButtonSymbol != newConfig.actionButtonSymbol {
					updateActionSymbolInPlace()
				}
			}

			result(nil)
		} else {
			result(FlutterMethodNotImplemented)
		}
	}

	// Updates the icon without destroying the TabBarItem
	private func updateActionSymbolInPlace() {
		guard let vcs = self.viewControllers else { return }

		// Find the action button (Tag 99)
		if let actionVC = vcs.first(where: { $0.tabBarItem.tag == 99 }) {
			actionVC.tabBarItem.image = resolveSymbol(config.actionButtonSymbol)
		}
	}

	private func performFullRebuild() {
		var controllers: [UIViewController] = []
		let count = max(config.labels.count, config.symbols.count)

		// Standard Tabs
		for i in 0..<count {
			let dummyVC = UIViewController()
			dummyVC.view.backgroundColor = .clear

			let label = i < config.labels.count ? config.labels[i] : ""

			dummyVC.tabBarItem = UITabBarItem(
				title: config.showLabels ? label : nil,
				image: nil,
				tag: i
			)
			dummyVC.tabBarItem.accessibilityLabel = label
			updateIcon(dummyVC.tabBarItem)
			controllers.append(dummyVC)
		}

		// Action Button
		if !config.actionButtonSymbol.isEmpty {
			let actionVC = UIViewController()
			actionVC.view.backgroundColor = .clear

			let item = UITabBarItem(tabBarSystemItem: .search, tag: 99)
			item.image = resolveSymbol(config.actionButtonSymbol)

			actionVC.tabBarItem = item
			controllers.append(actionVC)
		}

		self.setViewControllers(controllers, animated: false)
		updateSelectionAndColors()
	}

	private func updateSelectionAndColors() {
		let needsAppearanceUpdate =
			tabBar.tintColor != config.tintColor
			|| currentAppearanceIsDark != config.isDark

		if needsAppearanceUpdate {
			tabBar.tintColor = config.tintColor
			currentAppearanceIsDark = config.isDark
			overrideUserInterfaceStyle = config.isDark ? .dark : .light
			configureAppearance()
		}

		if self.selectedIndex != config.selectedIndex {
			if let vcs = self.viewControllers,
				config.selectedIndex < vcs.count,
				vcs[config.selectedIndex].tabBarItem.tag != 99
			{
				self.selectedIndex = config.selectedIndex
			}
		}
	}
    
	private func updateIcon(_ item: UITabBarItem) {
		let i = item.tag
		if let day = config.calendarDay(at: i) {
			let image = Self.calendarImage(day: day)
			item.image = image
			item.selectedImage = image
			item.accessibilityValue = String(day)
		} else {
			let symbol = config.symbols.indices.contains(i) ? config.symbols[i] : "questionmark"
			item.image = resolveSymbol(symbol)
			item.selectedImage = nil
			item.accessibilityValue = nil
		}
	}

	private static func calendarImage(day: Int) -> UIImage {
		let size = CGSize(width: 25, height: 25)
		return UIGraphicsImageRenderer(size: size).image { _ in
			UIColor.black.setStroke()
			let frame = UIBezierPath(roundedRect: CGRect(x: 1.5, y: 3.5, width: 22, height: 19.5), cornerRadius: 3)
			frame.lineWidth = 1.8
			frame.stroke()
			let lines = UIBezierPath()
			lines.move(to: CGPoint(x: 2, y: 8))
			lines.addLine(to: CGPoint(x: 23, y: 8))
			for x in [CGFloat(7), 18] {
				lines.move(to: CGPoint(x: x, y: 1.5))
				lines.addLine(to: CGPoint(x: x, y: 4.5))
			}
			lines.lineCapStyle = .round
			lines.lineWidth = 1.8
			lines.stroke()
			let text = String(day) as NSString
			let attributes: [NSAttributedString.Key: Any] = [
				.font: UIFont.monospacedDigitSystemFont(ofSize: 12, weight: .bold),
				.foregroundColor: UIColor.black,
			]
			let bounds = text.size(withAttributes: attributes)
			text.draw(at: CGPoint(x: (size.width - bounds.width) / 2, y: 15.5 - bounds.height / 2), withAttributes: attributes)
		}.withRenderingMode(.alwaysTemplate)
	}

    private func resolveSymbol(_ name: String) -> UIImage? {
        return UIImage(systemName: name) ?? UIImage(named: name)
    }

	// MARK: - Delegate
	func tabBarController(
		_ tabBarController: UITabBarController,
		shouldSelect viewController: UIViewController
	) -> Bool {
		if viewController.tabBarItem.tag == 99 {
			channel.invokeMethod("actionButtonPressed", arguments: nil)
			return false
		}
		return true
	}

	func tabBarController(
		_ tabBarController: UITabBarController,
		didSelect viewController: UIViewController
	) {
		let tag = viewController.tabBarItem.tag
		if tag != 99 {
			config.selectedIndex = tag
			channel.invokeMethod("valueChanged", arguments: ["index": tag])
		}
	}
}
