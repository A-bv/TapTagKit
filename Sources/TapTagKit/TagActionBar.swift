import SwiftUI
import UIKit

enum BarConstants {
    static let cornerRadius: CGFloat = 22
    static let shadowOpacity: Float = 0.16
    static let shadowRadius: CGFloat = 16
    static let shadowOffset: CGFloat = 6
    static let borderOpacity: CGFloat = 0.28
    static let borderWidth: CGFloat = 0.5
    static let stackSpacing: CGFloat = 2
    static let stackInset: CGFloat = 8
    static let buttonHorizontalInset: CGFloat = 4
    static let buttonVerticalInset: CGFloat = 8
    static let imagePadding: CGFloat = 5
    static let prominentBackgroundAlpha = 0.15
    /// Minimum bar height, used at normal text sizes; the bar grows past it as the
    /// captions wrap onto more rows at larger sizes.
    static let barHeight: CGFloat = 70
    static let cancelFallback = "Cancel"
    /// Minimum tappable size per button, width and height, matching Apple's 44pt
    /// touch-target guideline — so "Actions" and Done each stay reachable in the menu bar.
    static let minButtonSize: CGFloat = 44
}

/// A UIKit container for the SwiftUI action bar presented by ``TapTextView``.
///
/// The rounded material background, its border, and its shadow form a fixed panel. The
/// bar keeps the full captioned buttons while they fit the width in one row, or wrap onto
/// rows taking at most a third of the text's visible height; past that it collapses to two
/// buttons — "Actions", opening a menu of the rest, and Done — so the text stays readable
/// and Done stays reachable. The shadow falls around the panel only, keeping it light.
final class TagActionBar: UIView {

    /// How the bar lays its buttons out, chosen by measuring in ``recomputeContent()``.
    enum Layout: Equatable {
        /// The full captioned buttons: one row while they fit the width, otherwise
        /// wrapped onto as many rows as fit, used while they stay within the budget.
        case captions
        /// A compact bar: "Actions" (opening a menu of the other actions) and Done,
        /// used when the captioned buttons would take more than their share of the text.
        case menu
    }

    /// One captioned button. `handler` runs on tap.
    struct Item: Identifiable {
        let id = UUID()
        let symbol: String
        /// The VoiceOver label and the text of the confirmation button.
        let title: String
        /// The text under the icon. Defaults to `title`; a shorter word where the
        /// full one would overflow the bar (French), so VoiceOver still reads `title`.
        let caption: String
        let tint: UIColor?
        let isProminent: Bool
        let confirmationTitle: String?
        let cancelTitle: String?
        let handler: () -> Void

        init(
            symbol: String,
            title: String,
            caption: String? = nil,
            tint: UIColor?,
            isProminent: Bool,
            confirmationTitle: String? = nil,
            cancelTitle: String? = nil,
            handler: @escaping () -> Void
        ) {
            self.symbol = symbol
            self.title = title
            self.caption = caption ?? title
            self.tint = tint
            self.isProminent = isProminent
            self.confirmationTitle = confirmationTitle
            self.cancelTitle = cancelTitle
            self.handler = handler
        }
    }

    private(set) var items: [Item]
    private let tint: UIColor
    /// The word on the collapse button that opens the menu; internal so tests can read it.
    let actionsTitle: String
    /// The VoiceOver heading that names the bar as a section for the Headings rotor;
    /// internal so tests can read it.
    let sectionTitle: String
    /// Whether Cancel is the emphasized button in the confirmation; internal so tests can read it.
    let highlightsCancel: Bool
    /// A transparent strip at the top of the panel that is a VoiceOver heading, so the
    /// Headings rotor reaches the bar and the buttons read to its right. It paints nothing
    /// and passes touches through; internal so tests can read its label and trait.
    let headingView = UIView()
    private let hostingController: UIHostingController<TagActionBarContent>
    /// The fixed rounded background — material and border — hugging the content, centered.
    private let backgroundView = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterial))
    /// Casts the drop shadow around the panel only — masked so none greys the material.
    private let shadowView = UIView()
    private let shadowMask = CAShapeLayer()
    /// Clips the content to the panel's rounded shape. The content never scrolls (the
    /// actions menu is a system menu), so its own scrolling stays off and this only clips.
    private let scrollView = UIScrollView()
    /// The width of the rounded panel: the content's own width, updated as the text size
    /// or available width changes. The panel is centered in the bar.
    private lazy var panelWidth = backgroundView.widthAnchor.constraint(equalToConstant: 0)

    private var lastLaidOutWidth: CGFloat = 0
    private var lastCapHeight: CGFloat = -1
    /// The text size the content was last measured at, so a Dynamic Type change during
    /// a selection re-picks the layout even when the width and cap are the same.
    private var lastContentSizeCategory: UIContentSizeCategory = .unspecified
    /// The layout the bar last measured and chose; tests read it to check the mode.
    private(set) var layout: Layout = .captions
    /// The measured height of the chosen content, reported as the intrinsic height.
    private var measuredHeight: CGFloat = BarConstants.barHeight
    /// The chosen content's width, used to size the rounded panel to hug the buttons.
    private var panelContentWidth: CGFloat = 0

    /// The text view's visible height, supplied by the presenter. Wrapped rows may take
    /// at most a third of it before the bar collapses to the menu. Falls back to a share
    /// of the superview until set.
    var visibleHeight: (() -> CGFloat)?

    /// Reports the bar's real height whenever it changes — first layout, a width
    /// change, a text-size change, or a resize that moves the cap — so the presenter
    /// can keep its content inset in step with the bar.
    var onHeightChange: ((CGFloat) -> Void)?
    /// The height last handed to ``onHeightChange``; the presenter reads it to measure
    /// the bar's footprint without waiting on a fresh layout. `-1` until first reported.
    private(set) var lastReportedHeight: CGFloat = -1

    /// The bar's height: the fitted height of the chosen layout, measured in
    /// ``recomputeContent()`` whenever the width, the budget, or the text size changes.
    override var intrinsicContentSize: CGSize {
        CGSize(width: UIView.noIntrinsicMetric, height: measuredHeight)
    }

    /// Measures a layout at `width`. Swaps in that layout first, then measures with an
    /// unbounded height (which the hosting controller reports reliably), so the size is
    /// what will actually show.
    private func measuredHostSize(layout: Layout, width: CGFloat) -> CGSize {
        hostingController.rootView = content(layout: layout)
        hostingController.view.layoutIfNeeded()
        let fitted = hostingController.sizeThatFits(
            in: CGSize(width: width, height: .greatestFiniteMagnitude)
        )
        return CGSize(width: ceil(fitted.width), height: max(BarConstants.barHeight, ceil(fitted.height)))
    }

    /// Picks the layout and records its height and panel width: captions while they fit
    /// one row or wrap within a third of the text, otherwise the menu. The last measurement
    /// swap leaves the chosen layout showing.
    private func recomputeContent() {
        let width = bounds.width > 0 ? bounds.width : 10_000
        let visible = visibleHeightValue
        // The captions' natural one-row width, so one row is kept whenever it fits, even
        // when tall; the third-of-the-text budget governs wrapping only.
        let oneRowWidth = measuredHostSize(layout: .captions, width: 100_000).width
        let captions = measuredHostSize(layout: .captions, width: width)

        let chosen: Layout
        let size: CGSize
        if oneRowWidth <= width + 0.5 || captions.height <= visible / 3 {
            chosen = .captions
            size = captions
        } else {
            chosen = .menu
            size = measuredHostSize(layout: .menu, width: width)
        }

        layout = chosen
        // In menu mode the single "Actions" button is itself the Headings-rotor target (it
        // carries the header trait), so the separate strip would make VoiceOver read "Actions"
        // twice: suppress it there. In captions mode there is no such button, so the strip is it.
        headingView.isAccessibilityElement = (chosen == .captions)
        panelContentWidth = size.width
        if abs(size.height - measuredHeight) > 0.5 {
            measuredHeight = size.height
            invalidateIntrinsicContentSize()
        }
    }

    private func content(layout: Layout) -> TagActionBarContent {
        TagActionBarContent(items: items, defaultTint: tint, actionsTitle: actionsTitle,
                            highlightsCancel: highlightsCancel, layout: layout)
    }

    /// The text view's visible height, from the presenter via ``visibleHeight`` — the basis
    /// for the one-third budget. Falls back to the superview's height, then to unbounded.
    private var visibleHeightValue: CGFloat {
        if let visible = visibleHeight?() {
            return max(BarConstants.barHeight, visible)
        } else if let superview {
            let insets = superview.safeAreaInsets
            return max(BarConstants.barHeight, superview.bounds.height - insets.top - insets.bottom)
        } else {
            return .greatestFiniteMagnitude
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // The chosen layout depends on the width, the visible height, and the text size:
        // width and height move on rotation or a split-view resize, the text size on a
        // Dynamic Type change mid-selection. Recompute whenever any of them changes.
        let visible = visibleHeightValue
        let category = traitCollection.preferredContentSizeCategory
        // Compare within half a point: the visible height comes from a live frame
        // intersection and jitters sub-pixel, which would otherwise flip the layout.
        if abs(bounds.width - lastLaidOutWidth) > 0.5
            || abs(visible - lastCapHeight) > 0.5
            || category != lastContentSizeCategory {
            lastLaidOutWidth = bounds.width
            lastCapHeight = visible
            lastContentSizeCategory = category
            recomputeContent()
        }
        // Size the rounded panel to the content's width (never wider than the bar), so the
        // background hugs the buttons and stays centered instead of filling the width.
        let panel = min(panelContentWidth, bounds.width)
        if abs(panelWidth.constant - panel) > 0.5 {
            panelWidth.constant = panel
        }
        // Draw the drop shadow at the panel's shape, with the shape punched out so the
        // shadow falls only around the edges — never under the translucent material.
        let shape = CGRect(x: 0, y: 0, width: panel, height: bounds.height)
        let rounded = UIBezierPath(roundedRect: shape, cornerRadius: BarConstants.cornerRadius)
        shadowView.layer.shadowPath = rounded.cgPath
        let spread = BarConstants.shadowRadius * 3
        let cutout = UIBezierPath(rect: shape.insetBy(dx: -spread, dy: -spread))
        cutout.append(rounded)
        shadowMask.path = cutout.cgPath
        // Report the real, capped height so the presenter can reserve room for it.
        let height = intrinsicContentSize.height
        if abs(height - lastReportedHeight) > 0.5 {
            lastReportedHeight = height
            onHeightChange?(height)
        }
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        if traitCollection.preferredContentSizeCategory != previous?.preferredContentSizeCategory {
            invalidateIntrinsicContentSize()
        }
    }

    init(items: [Item], tint: UIColor, actionsTitle: String, sectionTitle: String, highlightsCancel: Bool) {
        self.items = items
        self.tint = tint
        self.actionsTitle = actionsTitle
        self.sectionTitle = sectionTitle
        self.highlightsCancel = highlightsCancel
        hostingController = UIHostingController(
            rootView: TagActionBarContent(items: items, defaultTint: tint,
                                          actionsTitle: actionsTitle, highlightsCancel: highlightsCancel)
        )
        super.init(frame: .zero)

        if #available(iOS 16.0, *) {
            hostingController.sizingOptions = .intrinsicContentSize
        }
        translatesAutoresizingMaskIntoConstraints = false
        // The shadow spills past the panel, so the bar must not clip its subviews.
        clipsToBounds = false

        // Back to front: each piece is drawn above the one before.
        addShadow()
        addBackground()
        addButtons()
        addHeading()
        pinShadowToBackground()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// Adds the SwiftUI hosting controller to `parent`'s view-controller tree so
    /// presentations from the bar (the Delete confirmation alert) work. Call
    /// once the bar is already in the view hierarchy.
    func attach(to parent: UIViewController) {
        guard hostingController.parent == nil else { return }
        parent.addChild(hostingController)
        hostingController.didMove(toParent: parent)
    }

    /// Removes the hosting controller from its parent view controller.
    func detach() {
        guard hostingController.parent != nil else { return }
        hostingController.willMove(toParent: nil)
        hostingController.removeFromParent()
    }
}

// MARK: - Setup

private extension TagActionBar {

    /// The drop shadow, cast around the panel only. Its mask (set each layout)
    /// punches the panel's shape out, so no shadow is drawn under the material.
    func addShadow() {
        shadowView.translatesAutoresizingMaskIntoConstraints = false
        shadowView.backgroundColor = .clear
        shadowView.layer.shadowColor = UIColor.black.cgColor
        shadowView.layer.shadowOpacity = BarConstants.shadowOpacity
        shadowView.layer.shadowRadius = BarConstants.shadowRadius
        shadowView.layer.shadowOffset = CGSize(width: 0, height: BarConstants.shadowOffset)
        shadowMask.fillRule = .evenOdd
        shadowView.layer.mask = shadowMask
        addSubview(shadowView)
    }

    /// The fixed rounded material and its border: centered, hugging the content's width
    /// (set in layout), top to bottom of the bar. The other pieces match its frame.
    func addBackground() {
        backgroundView.translatesAutoresizingMaskIntoConstraints = false
        backgroundView.layer.cornerRadius = BarConstants.cornerRadius
        backgroundView.layer.cornerCurve = .continuous
        backgroundView.clipsToBounds = true
        backgroundView.layer.borderWidth = BarConstants.borderWidth
        backgroundView.layer.borderColor = UIColor.white
            .withAlphaComponent(BarConstants.borderOpacity).cgColor
        addSubview(backgroundView)
        NSLayoutConstraint.activate([
            backgroundView.topAnchor.constraint(equalTo: topAnchor),
            backgroundView.bottomAnchor.constraint(equalTo: bottomAnchor),
            backgroundView.centerXAnchor.constraint(equalTo: centerXAnchor),
            panelWidth,
        ])
    }

    /// The buttons, clipped to the same rounded shape.
    func addButtons() {
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.backgroundColor = .clear
        scrollView.layer.cornerRadius = BarConstants.cornerRadius
        scrollView.layer.cornerCurve = .continuous
        scrollView.clipsToBounds = true
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.alwaysBounceHorizontal = false
        scrollView.alwaysBounceVertical = false
        scrollView.delaysContentTouches = false
        // Off; it only clips the content to the rounded corners.
        scrollView.isScrollEnabled = false
        addSubview(scrollView)

        let hostedView = hostingController.view!
        hostedView.backgroundColor = .clear
        hostedView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(hostedView)

        let content = scrollView.contentLayoutGuide
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: backgroundView.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: backgroundView.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: backgroundView.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: backgroundView.trailingAnchor),

            hostedView.topAnchor.constraint(equalTo: content.topAnchor),
            hostedView.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            hostedView.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            hostedView.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            // Match the panel's width: the buttons fill it and wrap; the bar sizes to
            // their height, so there is nothing to scroll.
            hostedView.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor),
        ])
    }

    /// A VoiceOver-only heading in the panel's top padding, above the buttons: the
    /// Headings rotor jumps here from anywhere in the text — past every selected tag —
    /// and the actions read to its right. It paints nothing and passes touches through.
    func addHeading() {
        headingView.translatesAutoresizingMaskIntoConstraints = false
        headingView.backgroundColor = .clear
        headingView.isUserInteractionEnabled = false
        headingView.isAccessibilityElement = true
        headingView.accessibilityTraits = .header
        headingView.accessibilityLabel = sectionTitle
        addSubview(headingView)
        NSLayoutConstraint.activate([
            headingView.topAnchor.constraint(equalTo: backgroundView.topAnchor),
            headingView.leadingAnchor.constraint(equalTo: backgroundView.leadingAnchor),
            headingView.trailingAnchor.constraint(equalTo: backgroundView.trailingAnchor),
            headingView.heightAnchor.constraint(equalToConstant: BarConstants.stackInset),
        ])
    }

    /// Apart from ``addShadow()``: the shadow sits behind the background, so it is added
    /// before the view it is pinned to.
    func pinShadowToBackground() {
        NSLayoutConstraint.activate([
            shadowView.topAnchor.constraint(equalTo: backgroundView.topAnchor),
            shadowView.bottomAnchor.constraint(equalTo: backgroundView.bottomAnchor),
            shadowView.leadingAnchor.constraint(equalTo: backgroundView.leadingAnchor),
            shadowView.trailingAnchor.constraint(equalTo: backgroundView.trailingAnchor),
        ])
    }
}
