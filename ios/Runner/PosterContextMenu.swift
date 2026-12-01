import Flutter
import UIKit

final class PosterContextMenu: NSObject, UIContextMenuInteractionDelegate {
  private struct Action {
    let id: String
    let title: String
    let symbol: String
    let destructive: Bool
  }

  private struct Poster {
    let id: Int
    let rect: CGRect
    let radius: CGFloat
    let title: String
    let actions: [Action]
    let preparedAt = ProcessInfo.processInfo.systemUptime
    var image: UIImage?
  }

  private let registrar: FlutterPluginRegistrar
  private let channel: FlutterMethodChannel
  private var interaction: UIContextMenuInteraction?
  private var pending: Poster?
  private var displayed: Poster?
  private var liftView: UIView?
  private var touchShield: UIView?

  init(registrar: FlutterPluginRegistrar) {
    self.registrar = registrar
    channel = FlutterMethodChannel(
      name: "org.moviepilot/poster_context_menu", binaryMessenger: registrar.messenger()
    )
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else {
        result(nil)
        return
      }
      switch call.method {
      case "install":
        result(self.install())
      case "prepare":
        self.prepare(call.arguments)
        result(nil)
      case "preview":
        if let args = call.arguments as? [String: Any],
          let id = args["id"] as? Int, let data = args["bytes"] as? FlutterStandardTypedData,
          self.pending?.id == id
        {
          self.pending?.image = UIImage(data: data.data)
        }
        result(nil)
      case "cancel":
        if let id = call.arguments as? Int, self.pending?.id == id { self.pending = nil }
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func install() -> Bool {
    guard let view = registrar.viewController?.viewIfLoaded else { return false }
    if interaction?.view === view { return true }
    if let interaction { interaction.view?.removeInteraction(interaction) }
    let menu = UIContextMenuInteraction(delegate: self)
    view.addInteraction(menu)
    interaction = menu
    return true
  }

  private func prepare(_ arguments: Any?) {
    guard let args = arguments as? [String: Any],
      let id = args["id"] as? Int,
      let x = args["x"] as? Double, let y = args["y"] as? Double,
      let width = args["width"] as? Double, let height = args["height"] as? Double,
      let radius = args["radius"] as? Double,
      let title = args["title"] as? String,
      let items = args["actions"] as? [[String: Any]]
    else { return }
    let actions = items.compactMap { item -> Action? in
      guard let id = item["id"] as? String, let title = item["title"] as? String,
        let symbol = item["symbol"] as? String, let destructive = item["destructive"] as? Bool
      else { return nil }
      return Action(id: id, title: title, symbol: symbol, destructive: destructive)
    }
    guard !actions.isEmpty, width > 0, height > 0 else { return }
    pending = Poster(
      id: id, rect: CGRect(x: x, y: y, width: width, height: height),
      radius: radius, title: title, actions: actions
    )
  }

  func contextMenuInteraction(
    _ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint
  ) -> UIContextMenuConfiguration? {
    guard let poster = pending, poster.rect.contains(location),
      ProcessInfo.processInfo.systemUptime - poster.preparedAt < 2
    else { return nil }
    pending = nil
    displayed = poster
    return UIContextMenuConfiguration(
      identifier: NSNumber(value: poster.id),
      previewProvider: {
        let controller = UIViewController()
        controller.view = Self.previewView(poster)
        controller.preferredContentSize = poster.rect.size
        return controller
      },
      actionProvider: { [weak self] _ in
        UIMenu(children: poster.actions.map { action in
          UIAction(
            title: action.title, image: UIImage(systemName: action.symbol),
            attributes: action.destructive ? .destructive : []
          ) { [weak self] _ in
            self?.select(action.id, on: poster.id)
          }
        })
      }
    )
  }

  func contextMenuInteraction(
    _ interaction: UIContextMenuInteraction, configuration: UIContextMenuConfiguration,
    highlightPreviewForItemWithIdentifier identifier: NSCopying
  ) -> UITargetedPreview? {
    targetedPreview(in: interaction)
  }

  func contextMenuInteraction(
    _ interaction: UIContextMenuInteraction, configuration: UIContextMenuConfiguration,
    dismissalPreviewForItemWithIdentifier identifier: NSCopying
  ) -> UITargetedPreview? {
    targetedPreview(in: interaction)
  }

  private func targetedPreview(in interaction: UIContextMenuInteraction) -> UITargetedPreview? {
    guard let poster = displayed, let container = interaction.view else { return nil }
    let view = liftView ?? Self.previewView(poster)
    if view.superview == nil {
      view.frame.origin = CGPoint(x: -poster.rect.width * 2, y: -poster.rect.height * 2)
      container.addSubview(view)
      liftView = view
    }
    let params = UIPreviewParameters()
    params.backgroundColor = .clear
    params.visiblePath = UIBezierPath(roundedRect: view.bounds, cornerRadius: poster.radius)
    let center = CGPoint(x: poster.rect.midX, y: poster.rect.midY)
    return UITargetedPreview(
      view: view, parameters: params, target: UIPreviewTarget(container: container, center: center)
    )
  }

  func contextMenuInteraction(
    _ interaction: UIContextMenuInteraction,
    willPerformPreviewActionForMenuWith configuration: UIContextMenuConfiguration,
    animator: UIContextMenuInteractionCommitAnimating
  ) {
    guard let id = displayed?.id else { return }
    animator.addCompletion { [weak self] in self?.select("open", on: id) }
  }

  func contextMenuInteraction(
    _ interaction: UIContextMenuInteraction, willDisplayMenuFor configuration: UIContextMenuConfiguration,
    animator: UIContextMenuInteractionAnimating?
  ) {
    guard let container = interaction.view else { return }
    let shield = UIView(frame: container.bounds)
    shield.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    shield.accessibilityElementsHidden = true
    container.insertSubview(shield, at: 0)
    touchShield = shield
  }

  func contextMenuInteraction(
    _ interaction: UIContextMenuInteraction, willEndFor configuration: UIContextMenuConfiguration,
    animator: UIContextMenuInteractionAnimating?
  ) {
    let preview = liftView
    let shield = touchShield
    let id = displayed?.id
    let finish = { [weak self] in
      preview?.removeFromSuperview()
      shield?.removeFromSuperview()
      guard self?.displayed?.id == id else { return }
      self?.liftView = nil
      self?.touchShield = nil
      self?.displayed = nil
    }
    if let animator {
      animator.addCompletion(finish)
    } else {
      finish()
    }
  }

  private func select(_ action: String, on id: Int) {
    channel.invokeMethod("select", arguments: ["id": id, "action": action])
  }

  private static func previewView(_ poster: Poster) -> UIImageView {
    let view = UIImageView(image: poster.image)
    view.frame.size = poster.rect.size
    view.contentMode = .scaleAspectFill
    view.clipsToBounds = true
    view.layer.cornerRadius = poster.radius
    view.backgroundColor = .secondarySystemBackground
    view.accessibilityLabel = poster.title
    return view
  }
}
