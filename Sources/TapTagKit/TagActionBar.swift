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
    /// The most of the surrounding area the bar may fill before it stops growing and
    /// scrolls its captions instead. Keeps the bar inside the screen and leaves the
    /// rest of the text visible even at the largest text sizes.
    static let maxHeightFraction: CGFloat = 0.5
    static let cancelFallback = "Cancel"
    /// Minimum tappable width per button, matching Apple's 44pt touch-target size.
    static let minButtonWidth: CGFloat = 44
}

/// A UIKit container for the SwiftUI action bar presented by ``TapTextView``.
///
/// The rounded material background, its border, and its shadow form a fixed panel
/// that hugs the captions' width and stays centered. Only the captioned buttons
/// scroll, inside a scroll view clipped to the same rounded shape, so at the largest
/// text sizes the captions scroll within a panel that itself stays put — not one that
/// slides and shows a cut edge. The shadow is cast around the panel only, never under
/// the translucent material, so the material keeps its light tone.
final class TagActionBar: UIView {

    /// One captioned button. `handler` runs on tap.
    struct Item: Identifiable {
        let id = UUID()
        let symbol: String
        /// The VoiceOver label and the text of the destructive-alert button.
        let title: String
        /// The text drawn under the icon. Defaults to `title`; a shorter string
        /// where the full word would overflow the bar (French), so VoiceOver
        /// keeps reading `title` while the button shows less.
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
    private let hostingController: UIHostingController<TagActionBarContent>
    /// The fixed rounded background: the material and its border. Hugs the captions'
    /// width, centered, and stays put while the captions scroll over it.
    private let backgroundView = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterial))
    /// Casts the drop shadow around the panel only — masked so none is drawn under the
    /// translucent material, which would grey it. Sits behind the background.
    private let shadowView = UIView()
    private let shadowMask = CAShapeLayer()
    /// Scrolls the captions when they wrap taller than the capped bar, clipped to the
    /// panel's rounded shape so nothing shows past the corners.
    private let scrollView = UIScrollView()
    /// The width of the rounded panel: the captions' own width, updated as the text
    /// size or the available width changes. The panel is centered in the bar.
    private lazy var panelWidth = backgroundView.widthAnchor.constraint(equalToConstant: 0)

    private var lastLaidOutWidth: CGFloat = 0
    private var lastCapHeight: CGFloat = -1

    /// Reports the bar's real height whenever it changes — first layout, a width
    /// change, a text-size change, or a resize that moves the cap — so the presenter
    /// can keep its content inset in step with the bar.
    var onHeightChange: ((CGFloat) -> Void)?
    private var lastReportedHeight: CGFloat = -1

    /// The captions' natural size at the current available width: the panel's width
    /// (so the rounded background hugs the buttons) and the height before the cap.
    private func fittedContentSize() -> CGSize {
        let width = bounds.width > 0 ? bounds.width : 10_000
        let fitted = hostingController.sizeThatFits(
            in: CGSize(width: width, height: .greatestFiniteMagnitude)
        )
        return CGSize(width: ceil(fitted.width), height: max(Constants.barHeight, ceil(fitted.height)))
    }

    /// The height the captions need laid out at the current width, before the cap.
    private var naturalHeight: CGFloat { fittedContentSize().height }

    /// As tall as the captions need, but never more than ``cappedHeight`` so the bar
    /// stays on screen and leaves the text visible; the captions scroll past that.
    override var intrinsicContentSize: CGSize {
        CGSize(width: UIView.noIntrinsicMetric, height: min(naturalHeight, cappedHeight))
    }

    /// The tallest the bar may be: a share of the area it sits in, so it can't grow
    /// past the screen and bury the text. Unbounded until it has a superview.
    private var cappedHeight: CGFloat {
        guard let superview else { return .greatestFiniteMagnitude }
        let insets = superview.safeAreaInsets
        let available = superview.bounds.height - insets.top - insets.bottom
        return max(Constants.barHeight, available * Constants.maxHeightFraction)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // The wrap depends on the width, and the cap on the area the bar sits in,
        // which both change on rotation or a split-view resize, so recompute the
        // height when either moves.
        let cap = cappedHeight
        if bounds.width != lastLaidOutWidth || cap != lastCapHeight {
            lastLaidOutWidth = bounds.width
            lastCapHeight = cap
            invalidateIntrinsicContentSize()
        }
        // Size the rounded panel to the captions' width (never wider than the bar), so
        // the background hugs the buttons and stays centered instead of filling the
        // whole width.
        let panel = min(fittedContentSize().width, bounds.width)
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

    init(items: [Item], tint: UIColor) {
        self.items = items
        hostingController = UIHostingController(
            rootView: TagActionBarContent(items: items, defaultTint: tint)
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

        // The scrolling captions, clipped to the same rounded shape.
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.backgroundColor = .clear
        scrollView.layer.cornerRadius = Constants.cornerRadius
        scrollView.layer.cornerCurve = .continuous
        scrollView.clipsToBounds = true
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.alwaysBounceHorizontal = false
        scrollView.alwaysBounceVertical = false
        scrollView.delaysContentTouches = false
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
            // Only scroll vertically: the captions fill the panel's width and wrap.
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

    @State private var pendingConfirmation: TagActionBar.Item?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// Just the captioned buttons: the material, border and shadow are the bar's
    /// fixed background, so this content is transparent and free to scroll.
    var body: some View {
        adaptiveRow
            .padding(Constants.stackInset)
            // Size to the captions, not the full width, so the bar's rounded panel
            // hugs the buttons; a floor keeps it from collapsing below one row.
            .frame(minHeight: Constants.barHeight)
            // Measure by the captions alone, never the host's safe area, so the bar's
            // height is the same wherever it is placed.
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

    /// Keeps every caption visible. The buttons sit in one row while it fits the
    /// bar's width, then wrap into rows of three, two, and finally one as the text
    /// grows, so the bar gets taller (and scrolls past its cap) instead of running
    /// past the screen edge.
    @ViewBuilder
    private var adaptiveRow: some View {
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

    /// Lays the captioned buttons out in rows of at most `columns`.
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
        let tint = Color(uiColor: item.tint ?? defaultTint)

        return Button {
            if item.confirmationTitle == nil {
                item.handler()
            } else {
                pendingConfirmation = item
            }
        } label: {
            VStack(spacing: Constants.imagePadding) {
                Image(systemName: item.symbol)
                    .foregroundColor(tint)
                Text(item.caption)
                    .font(.caption2.weight(.medium))
                    .lineLimit(1)
                    .foregroundColor(.primary)
            }
            .padding(.horizontal, Constants.buttonHorizontalInset)
            .padding(.vertical, Constants.buttonVerticalInset)
            .frame(minWidth: Constants.minButtonWidth)
            .background {
                if item.isProminent {
                    RoundedRectangle(cornerRadius: Constants.cornerRadius / 2, style: .continuous)
                        .fill(tint.opacity(Constants.prominentBackgroundAlpha))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.title)
    }
}
