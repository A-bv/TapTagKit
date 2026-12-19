import SwiftUI
import UIKit

private enum Constants {
    static let cornerRadius: CGFloat = 22
    static let shadowOpacity = 0.16
    static let shadowRadius: CGFloat = 16
    static let shadowOffset: CGFloat = 6
    static let borderOpacity = 0.28
    static let stackSpacing: CGFloat = 2
    static let stackInset: CGFloat = 8
    static let buttonHorizontalInset: CGFloat = 4
    static let buttonVerticalInset: CGFloat = 6
    static let imagePadding: CGFloat = 5
    static let titleFontSize: CGFloat = 11
    static let iconFontSize: CGFloat = 17
    static let prominentBackgroundAlpha = 0.15
    static let barHeight: CGFloat = 70
    static let cancelFallback = "Cancel"
    /// Lets a long caption wrap to two lines before it shrinks.
    static let titleLineLimit = 2
    /// How far a wrapped caption may shrink before truncating.
    static let titleMinimumScale: CGFloat = 0.8
    /// Caps how far Dynamic Type grows the bar and captions, so the floating
    /// bar stays usable at the largest accessibility text sizes.
    static let maxContentScale: CGFloat = 1.8
}

/// A UIKit container for the SwiftUI action bar presented by ``TapTextView``.
final class TagActionBar: UIView {

    /// One captioned button. `handler` runs on tap.
    struct Item: Identifiable {
        let id = UUID()
        let symbol: String
        let title: String
        let tint: UIColor?
        let isProminent: Bool
        let confirmationTitle: String?
        let cancelTitle: String?
        let handler: () -> Void

        init(
            symbol: String,
            title: String,
            tint: UIColor?,
            isProminent: Bool,
            confirmationTitle: String? = nil,
            cancelTitle: String? = nil,
            handler: @escaping () -> Void
        ) {
            self.symbol = symbol
            self.title = title
            self.tint = tint
            self.isProminent = isProminent
            self.confirmationTitle = confirmationTitle
            self.cancelTitle = cancelTitle
            self.handler = handler
        }
    }

    private(set) var items: [Item]
    private let hostingController: UIHostingController<TagActionBarContent>

    /// Dynamic Type scale applied to the bar's height and its captions, read
    /// when the bar is built and capped so the floating bar never runs away.
    private let contentScale: CGFloat

    override var intrinsicContentSize: CGSize {
        CGSize(width: UIView.noIntrinsicMetric, height: Constants.barHeight * contentScale)
    }

    init(items: [Item], tint: UIColor) {
        self.items = items
        let rawScale = UIFontMetrics(forTextStyle: .caption2)
            .scaledValue(for: Constants.titleFontSize) / Constants.titleFontSize
        let scale = min(max(rawScale, 1), Constants.maxContentScale)
        contentScale = scale
        hostingController = UIHostingController(
            rootView: TagActionBarContent(items: items, defaultTint: tint, contentScale: scale)
        )
        super.init(frame: .zero)

        translatesAutoresizingMaskIntoConstraints = false

        let hostedView = hostingController.view!
        hostedView.backgroundColor = .clear
        hostedView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(hostedView)
        NSLayoutConstraint.activate([
            hostedView.topAnchor.constraint(equalTo: topAnchor),
            hostedView.bottomAnchor.constraint(equalTo: bottomAnchor),
            hostedView.leadingAnchor.constraint(equalTo: leadingAnchor),
            hostedView.trailingAnchor.constraint(equalTo: trailingAnchor),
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
    let contentScale: CGFloat

    @State private var pendingConfirmation: TagActionBar.Item?

    var body: some View {
        HStack(spacing: Constants.stackSpacing) {
            ForEach(items) { item in
                actionButton(for: item)
            }
        }
        .padding(Constants.stackInset)
        .background(
            .ultraThinMaterial,
            in: RoundedRectangle(cornerRadius: Constants.cornerRadius, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: Constants.cornerRadius, style: .continuous)
                .stroke(.white.opacity(Constants.borderOpacity), lineWidth: 0.5)
        }
        .shadow(
            color: .black.opacity(Constants.shadowOpacity),
            radius: Constants.shadowRadius,
            y: Constants.shadowOffset
        )
        .ignoresSafeArea()
        .alert(item: $pendingConfirmation) { item in
            Alert(
                title: Text(item.confirmationTitle ?? item.title),
                primaryButton: .destructive(Text(item.title), action: item.handler),
                secondaryButton: .cancel(Text(item.cancelTitle ?? Constants.cancelFallback))
            )
        }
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
                    .font(.system(size: Constants.iconFontSize * contentScale))
                Text(item.title)
                    .font(.system(size: Constants.titleFontSize * contentScale, weight: .semibold))
                    .lineLimit(Constants.titleLineLimit)
                    .minimumScaleFactor(Constants.titleMinimumScale)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, Constants.buttonHorizontalInset)
            .padding(.vertical, Constants.buttonVerticalInset)
            .foregroundColor(tint)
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
