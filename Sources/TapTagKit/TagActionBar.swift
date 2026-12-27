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
    static let buttonVerticalInset: CGFloat = 8
    static let imagePadding: CGFloat = 5
    static let prominentBackgroundAlpha = 0.15
    static let barHeight: CGFloat = 70
    static let cancelFallback = "Cancel"
    /// Icon point size used when captions are dropped at large text sizes, so all
    /// six actions still fit within the narrowest screen.
    static let iconOnlySize: CGFloat = 26
    /// Minimum tappable width per button, matching Apple's 44pt touch-target size.
    static let minButtonWidth: CGFloat = 44
}

/// A UIKit container for the SwiftUI action bar presented by ``TapTextView``.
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

    override var intrinsicContentSize: CGSize {
        CGSize(width: UIView.noIntrinsicMetric, height: Constants.barHeight)
    }

    init(items: [Item], tint: UIColor) {
        self.items = items
        hostingController = UIHostingController(
            rootView: TagActionBarContent(items: items, defaultTint: tint)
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

    @State private var pendingConfirmation: TagActionBar.Item?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        adaptiveRow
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

    /// Shows captioned buttons when they fit the bar's width and drops to icons
    /// alone (the captions stay as VoiceOver labels) when they would not, so the
    /// bar never grows wider than the screen at large Dynamic Type sizes.
    @ViewBuilder
    private var adaptiveRow: some View {
        if #available(iOS 16.0, *) {
            ViewThatFits(in: .horizontal) {
                row(labeled: true)
                row(labeled: false)
            }
        } else {
            row(labeled: !dynamicTypeSize.isAccessibilitySize)
        }
    }

    private func row(labeled: Bool) -> some View {
        HStack(spacing: Constants.stackSpacing) {
            ForEach(items) { item in
                actionButton(for: item, labeled: labeled)
            }
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private func actionButton(for item: TagActionBar.Item, labeled: Bool) -> some View {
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
                    .font(labeled ? nil : .system(size: Constants.iconOnlySize))
                    .foregroundColor(tint)
                if labeled {
                    Text(item.caption)
                        .font(.caption2.weight(.medium))
                        .lineLimit(1)
                        .foregroundColor(.primary)
                }
            }
            .frame(maxHeight: .infinity)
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
