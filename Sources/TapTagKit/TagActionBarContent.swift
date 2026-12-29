import SwiftUI
import UIKit

/// The SwiftUI content hosted inside the action bar: the captioned buttons, or the
/// compact "Actions" menu, plus the Delete confirmation it presents.
struct TagActionBarContent: View {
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
            .padding(BarConstants.stackInset)
            // Size to the buttons; a floor keeps the panel from collapsing below one row.
            .frame(minHeight: BarConstants.barHeight)
            // Measure by the buttons alone, not the host's safe area, so the height is stable.
            .ignoresSafeArea()
            .tint(Color.primary)  // Delete + Cancel in the label color, not iOS's pale red
            .alert(item: $pendingConfirmation) { item in
                Alert(
                    title: Text(item.confirmationTitle ?? item.title),
                    // .default, not .destructive, so the tint applies; the title warns instead of red.
                    primaryButton: .default(Text(item.title), action: item.handler),
                    secondaryButton: .cancel(Text(item.cancelTitle ?? BarConstants.cancelFallback))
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
        return HStack(spacing: BarConstants.stackSpacing) {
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
        return VStack(spacing: BarConstants.stackSpacing) {
            ForEach(Array(chunks.enumerated()), id: \.offset) { _, rowItems in
                HStack(spacing: BarConstants.stackSpacing) {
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
        VStack(spacing: BarConstants.imagePadding) {
            Image(systemName: symbol)
                .foregroundColor(tint)
            Text(caption)
                .font(.caption2.weight(.medium))
                .lineLimit(1)
                .foregroundColor(.primary)
        }
        .padding(.horizontal, BarConstants.buttonHorizontalInset)
        .padding(.vertical, BarConstants.buttonVerticalInset)
        .frame(minWidth: BarConstants.minButtonSize, minHeight: BarConstants.minButtonSize)
        .background {
            if isProminent {
                RoundedRectangle(cornerRadius: BarConstants.cornerRadius / 2, style: .continuous)
                    .fill(tint.opacity(BarConstants.prominentBackgroundAlpha))
            }
        }
        .contentShape(Rectangle())
    }
}
