import SwiftUI
import UIKit

private enum Constants {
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
    private var measuredHeight: CGFloat = Constants.barHeight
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
    private var lastReportedHeight: CGFloat = -1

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
        return CGSize(width: ceil(fitted.width), height: max(Constants.barHeight, ceil(fitted.height)))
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
        panelContentWidth = size.width
        if abs(size.height - measuredHeight) > 0.5 {
            measuredHeight = size.height
            invalidateIntrinsicContentSize()
        }
    }

    private func content(layout: Layout) -> TagActionBarContent {
        TagActionBarContent(items: items, defaultTint: tint, actionsTitle: actionsTitle, layout: layout)
    }

    /// The text view's visible height, from the presenter via ``visibleHeight`` — the basis
    /// for the one-third budget. Falls back to the superview's height, then to unbounded.
    private var visibleHeightValue: CGFloat {
        if let visible = visibleHeight?() {
            return max(Constants.barHeight, visible)
        } else if let superview {
            let insets = superview.safeAreaInsets
            return max(Constants.barHeight, superview.bounds.height - insets.top - insets.bottom)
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
        let rounded = UIBezierPath(roundedRect: shape, cornerRadius: Constants.cornerRadius)
        shadowView.layer.shadowPath = rounded.cgPath
        let spread = Constants.shadowRadius * 3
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

    init(items: [Item], tint: UIColor, actionsTitle: String) {
        self.items = items
        self.tint = tint
        self.actionsTitle = actionsTitle
        hostingController = UIHostingController(
            rootView: TagActionBarContent(items: items, defaultTint: tint, actionsTitle: actionsTitle)
        )
        super.init(frame: .zero)

        if #available(iOS 16.0, *) {
            hostingController.sizingOptions = .intrinsicContentSize
        }
        translatesAutoresizingMaskIntoConstraints = false
        // The shadow spills past the panel, so the bar must not clip its subviews.
        clipsToBounds = false

        // The drop shadow, cast around the panel only. Its mask (set each layout)
        // punches the panel's shape out, so no shadow is drawn under the material.
        shadowView.translatesAutoresizingMaskIntoConstraints = false
        shadowView.backgroundColor = .clear
        shadowView.layer.shadowColor = UIColor.black.cgColor
        shadowView.layer.shadowOpacity = Constants.shadowOpacity
        shadowView.layer.shadowRadius = Constants.shadowRadius
        shadowView.layer.shadowOffset = CGSize(width: 0, height: Constants.shadowOffset)
        shadowMask.fillRule = .evenOdd
        shadowView.layer.mask = shadowMask
        addSubview(shadowView)

        // The fixed rounded material and its border, hugging the panel width.
        backgroundView.translatesAutoresizingMaskIntoConstraints = false
        backgroundView.layer.cornerRadius = Constants.cornerRadius
        backgroundView.layer.cornerCurve = .continuous
        backgroundView.clipsToBounds = true
        backgroundView.layer.borderWidth = Constants.borderWidth
        backgroundView.layer.borderColor = UIColor.white
            .withAlphaComponent(Constants.borderOpacity).cgColor
        addSubview(backgroundView)

        // The buttons, clipped to the same rounded shape.
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.backgroundColor = .clear
        scrollView.layer.cornerRadius = Constants.cornerRadius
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
        let frame = scrollView.frameLayoutGuide
        NSLayoutConstraint.activate([
            // The panel: centered, hugging the captions' width (set in layout), top to
            // bottom of the bar. The shadow and scroll view match its frame.
            backgroundView.topAnchor.constraint(equalTo: topAnchor),
            backgroundView.bottomAnchor.constraint(equalTo: bottomAnchor),
            backgroundView.centerXAnchor.constraint(equalTo: centerXAnchor),
            panelWidth,

            shadowView.topAnchor.constraint(equalTo: backgroundView.topAnchor),
            shadowView.bottomAnchor.constraint(equalTo: backgroundView.bottomAnchor),
            shadowView.leadingAnchor.constraint(equalTo: backgroundView.leadingAnchor),
            shadowView.trailingAnchor.constraint(equalTo: backgroundView.trailingAnchor),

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
            hostedView.widthAnchor.constraint(equalTo: frame.widthAnchor),
        ])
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

private struct TagActionBarContent: View {
    let items: [TagActionBar.Item]
    let defaultTint: UIColor
    /// The localized word on the button that opens the actions menu.
    let actionsTitle: String
    /// Which layout the bar measured and chose; the content just renders it.
    var layout: TagActionBar.Layout = .captions

    /// The system "more" glyph shown on the collapse button.
    private static let actionsSymbol = "ellipsis.circle"

    @State private var pendingConfirmation: TagActionBar.Item?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// Just the buttons: the material, border and shadow are the bar's fixed, transparent background.
    var body: some View {
        adaptiveRow
            .padding(Constants.stackInset)
            // Size to the buttons; a floor keeps the panel from collapsing below one row.
            .frame(minHeight: Constants.barHeight)
            // Measure by the buttons alone, not the host's safe area, so the height is stable.
            .ignoresSafeArea()
            .tint(Color.primary)  // Delete + Cancel in the label color, not iOS's pale red
            .alert(item: $pendingConfirmation) { item in
                Alert(
                    title: Text(item.confirmationTitle ?? item.title),
                    // .default, not .destructive, so the tint applies; the title warns instead of red.
                    primaryButton: .default(Text(item.title), action: item.handler),
                    secondaryButton: .cancel(Text(item.cancelTitle ?? Constants.cancelFallback))
                )
            }
    }

    /// Renders the chosen layout: the full captioned buttons, or the compact "Actions" menu.
    @ViewBuilder
    private var adaptiveRow: some View {
        switch layout {
        case .captions: wrappedCaptions
        case .menu: menuBar()
        }
    }

    /// The captioned buttons: one row if they fit the width, else wrapped to the widest fit.
    @ViewBuilder
    private var wrappedCaptions: some View {
        if #available(iOS 16.0, *) {
            ViewThatFits(in: .horizontal) {
                grid(columns: items.count)
                grid(columns: 3)
                grid(columns: 2)
                grid(columns: 1)
            }
        } else {
            grid(columns: dynamicTypeSize.isAccessibilitySize ? 2 : items.count)
        }
    }

    /// The compact bar: "Actions", opening a menu of every other action in full words, beside
    /// Done. Done stays a plain button so it is always one tap, never behind the menu.
    private func menuBar() -> some View {
        let parts = splitItems
        return HStack(spacing: Constants.stackSpacing) {
            Menu {
                // iOS orders the menu; the items carry full titles and keep Delete's confirmation.
                ForEach(parts.menu) { item in
                    Button {
                        if item.confirmationTitle == nil {
                            item.handler()
                        } else {
                            pendingConfirmation = item
                        }
                    } label: {
                        Label(item.title, systemImage: item.symbol)
                    }
                }
            } label: {
                buttonLabel(
                    symbol: Self.actionsSymbol,
                    caption: actionsTitle,
                    tint: Color(uiColor: defaultTint),
                    isProminent: false
                )
            }
            .accessibilityLabel(actionsTitle)
            if let done = parts.done {
                actionButton(for: done)
            }
        }
        // Hug one row's height so the measured bar height is a single row, not greedy.
        .fixedSize(horizontal: false, vertical: true)
    }

    /// Splits the actions into the menu's contents and the Done button kept out of it
    /// (the prominent item, falling back to the last).
    private var splitItems: (menu: [TagActionBar.Item], done: TagActionBar.Item?) {
        if let done = items.first(where: { $0.isProminent }) {
            return (items.filter { $0.id != done.id }, done)
        }
        return (Array(items.dropLast()), items.last)
    }

    /// Lays the buttons out in rows of at most `columns`.
    private func grid(columns: Int) -> some View {
        let perRow = max(1, columns)
        let chunks = stride(from: 0, to: items.count, by: perRow).map { start in
            Array(items[start..<min(start + perRow, items.count)])
        }
        return VStack(spacing: Constants.stackSpacing) {
            ForEach(Array(chunks.enumerated()), id: \.offset) { _, rowItems in
                HStack(spacing: Constants.stackSpacing) {
                    ForEach(rowItems) { item in
                        actionButton(for: item)
                    }
                }
            }
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private func actionButton(for item: TagActionBar.Item) -> some View {
        Button {
            if item.confirmationTitle == nil {
                item.handler()
            } else {
                pendingConfirmation = item
            }
        } label: {
            buttonLabel(
                symbol: item.symbol,
                caption: item.caption,
                tint: Color(uiColor: item.tint ?? defaultTint),
                isProminent: item.isProminent
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.title)
    }

    /// Icon-over-caption label shared by the buttons and the "Actions" menu trigger; explicit
    /// colors keep it legible and tinted even inside a menu.
    private func buttonLabel(symbol: String, caption: String, tint: Color, isProminent: Bool) -> some View {
        VStack(spacing: Constants.imagePadding) {
            Image(systemName: symbol)
                .foregroundColor(tint)
            Text(caption)
                .font(.caption2.weight(.medium))
                .lineLimit(1)
                .foregroundColor(.primary)
        }
        .padding(.horizontal, Constants.buttonHorizontalInset)
        .padding(.vertical, Constants.buttonVerticalInset)
        .frame(minWidth: Constants.minButtonSize, minHeight: Constants.minButtonSize)
        .background {
            if isProminent {
                RoundedRectangle(cornerRadius: Constants.cornerRadius / 2, style: .continuous)
                    .fill(tint.opacity(Constants.prominentBackgroundAlpha))
            }
        }
        .contentShape(Rectangle())
    }
}
