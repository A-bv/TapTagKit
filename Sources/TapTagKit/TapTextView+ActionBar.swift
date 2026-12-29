import UIKit

/// SF Symbol names and layout insets for the self-presented action bar.
private enum Bar {
    static let copySymbol = "doc.on.doc"
    static let cutSymbol = "scissors"
    static let groupSymbol = "square.grid.2x2"
    static let deselectSymbol = "xmark.circle"
    static let deleteSymbol = "trash"
    static let doneSymbol = "checkmark"

    /// Tint for the destructive action. A deeper red in light mode keeps the icon
    /// above the 3:1 contrast ratio on the translucent bar, where the system red
    /// is too pale; the system red already clears the ratio in dark mode.
    static let destructiveTint = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? .systemRed
            : UIColor(red: 0.80, green: 0.0, blue: 0.10, alpha: 1)
    }

    static let horizontalInset: CGFloat = 12
    static let bottomInset: CGFloat = 8

    /// Minimum relative luminance for a default-tint icon in dark mode. The brand
    /// magenta sits far below the 3:1 non-text contrast ratio on the bar's
    /// translucent dark background; lightening it to this luminance clears the ratio
    /// with margin, while keeping as much of the magenta hue as possible. The margin
    /// narrows when bright content shows through the material behind the bar, so it is
    /// kept comfortably above 3:1 rather than tuned to an exact figure.
    static let minIconLuminanceDark: CGFloat = 0.26
}

/// Hosting for the captioned action bar: a SwiftUI view placed in the owning
/// view controller's tree so it tracks the presenting container and can show
/// its own confirmation dialog, and torn down with the text view.
extension TapTextView {

    func presentActionBar() {
        guard activeBar == nil else { return }
        // Host the bar on the owning view controller's view so it tracks whatever
        // container actually presents the text view — a sheet, a split-view column,
        // a secondary scene — instead of pinning to the window. Falls back to the
        // window (then superview) only when no view controller owns us.
        let owner = owningViewController
        guard let host = owner?.view ?? window ?? superview else { return }
        let bar = makeActionBar()
        activeBar = bar
        // Measure the bar against this text view's own visible height — not the whole host
        // view it floats in — so under a tall header it can't bury the short text view: it
        // collapses to the menu once wrapped captions would take more than a third of it.
        bar.visibleHeight = { [weak self] in
            self?.visibleHeightForBar() ?? .greatestFiniteMagnitude
        }
        host.addSubview(bar)
        let safe = host.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            bar.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: Bar.horizontalInset),
            bar.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -Bar.horizontalInset),
            bar.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -Bar.bottomInset),
        ])
        // Add the bar's SwiftUI hosting controller to the VC tree so its
        // confirmation alert can present.
        if let owner { bar.attach(to: owner) }

        // Inset the text so the bar never covers the last line. The bar grows taller
        // as its captions wrap at larger text sizes, up to the point where they would
        // take more than a third of the text and it collapses to the menu, and that
        // height isn't known until it lays out at its real width, so track it: the bar
        // reports its height on first layout and whenever a width or text-size change
        // re-wraps it (rotation, split view), and we reserve that much — plus the bar's
        // own margins — measured from the insets the caller had before.
        insetsBeforeBar = (contentInset, verticalScrollIndicatorInsets)
        bar.onHeightChange = { [weak self] height in
            guard let self, let base = self.insetsBeforeBar else { return }
            let occlusion = height + Bar.bottomInset * 2
            self.contentInset.bottom = base.content.bottom + occlusion
            self.verticalScrollIndicatorInsets.bottom = base.indicator.bottom + occlusion
        }
        // Reserve a first estimate now, so the inset is already set for a caller
        // that reads it before the bar's first layout. The callback refines it to
        // the real, possibly taller, wrapped height once the bar lays out.
        bar.onHeightChange?(bar.intrinsicContentSize.height)
    }

    func dismissActionBar() {
        activeBar?.onHeightChange = nil
        activeBar?.detach()
        activeBar?.removeFromSuperview()
        activeBar = nil
        if let saved = insetsBeforeBar {
            contentInset = saved.content
            verticalScrollIndicatorInsets = saved.indicator
            insetsBeforeBar = nil
        }
    }

    /// The nearest view controller up the responder chain, used to host the
    /// action bar's SwiftUI controller.
    var owningViewController: UIViewController? {
        var responder: UIResponder? = self
        while let next = responder?.next {
            if let viewController = next as? UIViewController { return viewController }
            responder = next
        }
        return nil
    }

    /// The height of this text view actually on screen — its frame clipped to the
    /// window — so the action bar caps to a share of what the user can see of the
    /// text, not of the whole view controller view it floats in. The package tracks
    /// no keyboard of its own; a host that avoids the keyboard shrinks this frame, so
    /// the keyboard is accounted for without the package second-guessing the host.
    func visibleHeightForBar() -> CGFloat {
        guard let superview, let window else { return bounds.height }
        let onScreen = superview.convert(frame, to: window).intersection(window.bounds)
        return onScreen.isNull ? bounds.height : onScreen.height
    }

    public override func willMove(toWindow newWindow: UIWindow?) {
        super.willMove(toWindow: newWindow)
        // Tear the bar down whenever the window actually changes — including a
        // direct move to another window — so `didMoveToWindow` re-presents it on
        // the new owner rather than leaving it stranded under the old one.
        if newWindow !== window { dismissActionBar() }
    }

    /// Re-presents the action bar when the view returns to a window mid-session, so
    /// leaving and re-entering the hierarchy can't strand the user in a suspended,
    /// non-editable session with no bar and no Done button.
    public override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil, isSelecting, activeBar == nil { presentActionBar() }
    }

    /// Builds the captioned action bar. Internal so tests can inspect it.
    func makeActionBar() -> TagActionBar {
        let a11y = configuration.accessibility
        let items: [TagActionBar.Item] = [
            .init(symbol: Bar.copySymbol, title: a11y.copyLabel, tint: nil, isProminent: false,
                  handler: { [weak self] in self?.copySelectedTags() }),
            .init(symbol: Bar.cutSymbol, title: a11y.cutLabel, tint: nil, isProminent: false,
                  handler: { [weak self] in self?.cutSelectedTags() }),
            .init(symbol: Bar.groupSymbol, title: a11y.groupLabel, tint: nil, isProminent: false,
                  handler: { [weak self] in self?.groupSelectedTags() }),
            .init(symbol: Bar.deselectSymbol, title: a11y.deselectLabel,
                  // Shorten the caption only while the label is the package
                  // default; a caller's own label stays shown in full.
                  caption: a11y.deselectLabel == L.deselect ? L.deselectShort : nil,
                  tint: nil, isProminent: false,
                  handler: { [weak self] in self?.clearSelection() }),
            .init(
                symbol: Bar.deleteSymbol,
                title: a11y.deleteLabel,
                caption: a11y.deleteLabel == L.delete ? L.deleteShort : nil,
                tint: Bar.destructiveTint,
                isProminent: false,
                confirmationTitle: a11y.deleteConfirmationTitle,
                cancelTitle: a11y.cancelLabel,
                handler: { [weak self] in self?.deleteSelectedTags() }
            ),
            .init(symbol: Bar.doneSymbol, title: a11y.doneLabel, tint: nil, isProminent: true,
                  handler: { [weak self] in self?.endSelection() }),
        ]
        return TagActionBar(
            items: items,
            tint: configuration.tagHighlightColor.legibleOnDarkBar(),
            actionsTitle: a11y.actionsLabel,
            highlightsCancel: configuration.highlightsCancelInConfirmation
        )
    }

    /// Rebuilds the on-screen action bar from the current configuration, so a
    /// tint or caption changed during a selection replaces the bar that was
    /// presented with the old values.
    func refreshActionBar() {
        guard activeBar != nil else { return }
        dismissActionBar()
        presentActionBar()
    }

    /// Whether a configuration change touches what the action bar shows — its
    /// tint or its captions. Other changes don't need the bar rebuilt.
    func barInputsDiffer(from old: Configuration) -> Bool {
        if configuration.tagHighlightColor != old.tagHighlightColor { return true }
        if configuration.highlightsCancelInConfirmation != old.highlightsCancelInConfirmation { return true }
        let new = configuration.accessibility, previous = old.accessibility
        return new.copyLabel != previous.copyLabel || new.cutLabel != previous.cutLabel
            || new.groupLabel != previous.groupLabel || new.deselectLabel != previous.deselectLabel
            || new.deleteLabel != previous.deleteLabel || new.doneLabel != previous.doneLabel
            || new.actionsLabel != previous.actionsLabel
            || new.deleteConfirmationTitle != previous.deleteConfirmationTitle
            || new.cancelLabel != previous.cancelLabel
    }
}

extension UIColor {
    /// Keeps its value in light mode but, in dark mode, lightens toward a legible
    /// luminance so anything drawn in this color clears the 3:1 non-text contrast
    /// ratio on the bar's dark translucent background. This is the bar's shared
    /// default tint, so it colors the plain icons and the Done button's fill alike;
    /// a caller's own per-item tint (the destructive red, already dark-aware) does
    /// not go through this. Internal so the contrast is covered by tests.
    func legibleOnDarkBar() -> UIColor {
        UIColor { traits in
            let base = self.resolvedColor(with: traits)
            guard traits.userInterfaceStyle == .dark else { return base }
            return base.lightened(toLuminance: Bar.minIconLuminanceDark)
        }
    }

    /// Blends toward white until the relative luminance reaches `target`, leaving
    /// an already-bright color untouched. A saturated red or magenta gains
    /// luminance only by desaturating, so its hue shifts toward a lighter tint.
    func lightened(toLuminance target: CGFloat) -> UIColor {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        guard getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return self }
        func linear(_ value: CGFloat) -> CGFloat {
            value <= 0.03928 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        func luminance(_ redValue: CGFloat, _ greenValue: CGFloat, _ blueValue: CGFloat) -> CGFloat {
            0.2126 * linear(redValue) + 0.7152 * linear(greenValue) + 0.0722 * linear(blueValue)
        }
        guard luminance(red, green, blue) < target else { return self }
        var low: CGFloat = 0, high: CGFloat = 1
        for _ in 0..<20 {
            let mix = (low + high) / 2
            if luminance(red + mix * (1 - red), green + mix * (1 - green), blue + mix * (1 - blue)) < target {
                low = mix
            } else {
                high = mix
            }
        }
        let mix = (low + high) / 2
        return UIColor(
            red: red + mix * (1 - red),
            green: green + mix * (1 - green),
            blue: blue + mix * (1 - blue),
            alpha: alpha
        )
    }
}
