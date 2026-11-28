import UIKit

/// Use Apple's actual tab bar controller, not a replica of its selector.
/// The WKWebView stays alive beneath a transparent, full-size child controller.
/// No custom pan, optical snapshots, overlapping glass views or display link.
@available(iOS 26.0, *)
final class ForgeGlassDock: UIView, UITabBarControllerDelegate {
    var onSelection: ((String) -> Void)?
    var onBarPositionChange: ((CGFloat) -> Void)?
    private var lastBarTop: CGFloat?
    private let ids = ["cibo", "allenamento", "home", "studio", "trainer"]
    private let names = ["Cibo", "Palestra", "Home", "Studio", "Trainer"]
    private let assets = ["food", "workout", "home", "book", "trainer"]
    private let symbols = ["fork.knife", "dumbbell.fill", "house.fill", "book.fill", "person.crop.circle"]
    private let controller = UITabBarController()
    private var acknowledged = 2
    private var synchronizing = false
    private let accent = UIColor(red: 1, green: 64/255, blue: 84/255, alpha: 1)
    private let auditLabel = UILabel()

    init(iconDirectory: URL) {
        super.init(frame: .zero)
        isOpaque = false
        backgroundColor = .clear
        overrideUserInterfaceStyle = .dark
        controller.overrideUserInterfaceStyle = .dark
        controller.delegate = self
        controller.viewControllers = ids.indices.map { i in
            let content = UIViewController()
            content.view.backgroundColor = .clear
            content.view.isOpaque = false
            let url = iconDirectory.appendingPathComponent(assets[i]+".png")
            let icon = UIImage(contentsOfFile: url.path).map { original -> UIImage in
                let size = CGSize(width: 25, height: 25)
                let format = UIGraphicsImageRendererFormat()
                format.opaque = false
                return UIGraphicsImageRenderer(size: size, format: format).image { _ in
                    let scale = min(size.width / max(1, original.size.width), size.height / max(1, original.size.height))
                    let w = original.size.width * scale, h = original.size.height * scale
                    original.draw(in: CGRect(x: (size.width-w)/2, y: (size.height-h)/2, width: w, height: h))
                }.withRenderingMode(.alwaysTemplate)
            } ?? UIImage(systemName: symbols[i])
            let item = UITabBarItem(title: names[i], image: icon, tag: i)
            item.accessibilityIdentifier = "dock." + ids[i]
            content.tabBarItem = item
            return content
        }
        controller.selectedIndex = 2
        controller.tabBar.tintColor = accent
        controller.tabBar.isTranslucent = true
        controller.tabBarMinimizeBehavior = .never
        controller.view.backgroundColor = .clear
        controller.view.isOpaque = false
        // Leave standardAppearance, scrollEdgeAppearance, selection indicator,
        // layout, accessibility and touch handling entirely to UIKit.
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--forge-ui-qa") {
            auditLabel.text = "home"
            auditLabel.accessibilityIdentifier = "forge.native.route"
            auditLabel.isAccessibilityElement = true
            auditLabel.textColor = .clear
            auditLabel.frame = CGRect(x: 0, y: 0, width: 1, height: 1)
            auditLabel.isUserInteractionEnabled = false
        }
        #endif
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func install(in parent: UIViewController) {
        parent.addChild(controller)
        controller.view.translatesAutoresizingMaskIntoConstraints = false
        addSubview(controller.view)
        NSLayoutConstraint.activate([
            controller.view.topAnchor.constraint(equalTo: topAnchor),
            controller.view.bottomAnchor.constraint(equalTo: bottomAnchor),
            controller.view.leadingAnchor.constraint(equalTo: leadingAnchor),
            controller.view.trailingAnchor.constraint(equalTo: trailingAnchor)
        ])
        controller.didMove(toParent: parent)
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--forge-ui-qa") { addSubview(auditLabel) }
        #endif
    }

    // A transparent host must never consume taps or scrolls on the web content.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard !isHidden, alpha > 0.01, isUserInteractionEnabled, window != nil else { return nil }
        let bar = controller.tabBar
        guard !bar.isHidden, !bar.bounds.isEmpty else { return nil }
        let region = bar.convert(bar.bounds, to: self).insetBy(dx: -2, dy: -2)
        guard region.contains(point) else { return nil }
        return super.hitTest(point, with: event)
    }

    func setHaptics(_ enabled: Bool) {
        // The system owns the tab bar's native interaction feedback.
    }
    func setIntensity(_ value: Double) {
        // Native Liquid Glass follows the system material and accessibility
        // settings, not an arbitrary blur multiplier. Web fallback owns this.
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        reportBarPosition()
    }

    func reportBarPosition() {
        guard !isHidden, let parentView = superview else { return }
        let bar = controller.tabBar
        guard !bar.isHidden, !bar.bounds.isEmpty else { return }
        let barTop = bar.convert(bar.bounds, to: parentView).minY
        guard lastBarTop != barTop else { return }
        lastBarTop = barTop
        onBarPositionChange?(barTop)
    }

    func setVisible(_ visible: Bool) {
        guard isHidden == visible else { return }
        isHidden = !visible
        lastBarTop = nil
        if visible { setNeedsLayout() }
    }
    func setSelected(_ id: String) {
        guard let index = ids.firstIndex(of: id) else { return }
        acknowledged = index
        #if DEBUG
        auditLabel.text = id
        #endif
        guard controller.selectedIndex != index else { return }
        synchronizing = true
        controller.selectedIndex = index
        synchronizing = false
    }
    func setGlassAudit(painted: Int, total: Int, bubbleClean: Bool) {}
    func tabBarController(_ tabBarController: UITabBarController, didSelect viewController: UIViewController) {
        let index = tabBarController.selectedIndex
        guard !synchronizing, ids.indices.contains(index), index != acknowledged else { return }
        onSelection?(ids[index])
    }
}
