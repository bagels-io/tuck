import AppKit
import UniformTypeIdentifiers
import SwiftUI
import TuckCore

struct SettingsView: View {
    @ObservedObject var model: MenuBarModel
    @AppStorage(AutoHide.defaultsKey) private var autoHideDelay = AutoHide.defaultDelay

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if !model.isTrusted {
                PermissionBanner()
            }
            ForEach(TuckCore.Section.allCases) { section in
                SectionRow(section: section, model: model)
            }
            Picker("Hide again after showing:", selection: $autoHideDelay) {
                ForEach(AutoHide.delays, id: \.self) { seconds in
                    Text(Self.delayLabel(seconds)).tag(seconds)
                }
            }
            .pickerStyle(.menu)
            .fixedSize()
            Text("Also when you switch to another app. Waits while the pointer is in the menu bar or a menu is open.")
                .font(.callout).foregroundStyle(.secondary)
                .padding(.top, -12)
            HStack {
                if model.isBusy {
                    ProgressView().controlSize(.small)
                    Text("Moving…").foregroundStyle(.secondary)
                } else if let message = model.message {
                    Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(.secondary)
                }
                Spacer()
                Button("Refresh") { Task { await model.refresh() } }
                    .disabled(!model.isTrusted || model.isBusy)
            }
            .font(.callout)
        }
        .padding(20)
        .frame(minWidth: 620, minHeight: 360, alignment: .topLeading)
    }

    private static func delayLabel(_ seconds: Int) -> String {
        switch seconds {
        case 0: "Never"
        case 60: "1 minute"
        default: "\(seconds) seconds"
        }
    }
}

private struct PermissionBanner: View {
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "hand.raised.fill").font(.title2).foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 6) {
                Text("Tuck needs Accessibility permission").font(.headline)
                Text("It uses it to see other apps' menu bar items and to move them for you.")
                    .foregroundStyle(.secondary)
                HStack {
                    Button("Grant Access…") { AX.requestTrust() }
                    Button("Open Privacy Settings") { AX.openPrivacySettings() }
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
    }
}

private struct SectionRow: View {
    let section: TuckCore.Section
    @ObservedObject var model: MenuBarModel
    @StateObject private var drop = DropState()

    private var subtitle: String {
        switch section {
        case .visible: "Always in the menu bar."
        case .hidden: "Shown when you click Tuck’s ••• in the menu bar. Drag onto an item to put it beside it."
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(section.title).font(.headline)
                Text(subtitle).font(.callout).foregroundStyle(.secondary)
            }
            // Wraps onto as many rows as it needs: every item is always in view.
            FlowLayout(spacing: 6) {
                let items = model.items(in: section)
                if items.isEmpty {
                    Text(model.isTrusted ? "Drag items here" : "—")
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 5)
                }
                ForEach(items) { item in
                    ItemChip(item: item, current: section, model: model)
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(drop.isTargeted ? Color.accentColor.opacity(0.15) : Color.secondary.opacity(0.08))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(drop.isTargeted ? Color.accentColor : Color.clear, lineWidth: 1.5)
            )
            .dropDestination(for: String.self) { ids, _ in
                guard let id = ids.first else { return false }
                Task { await model.move(itemID: id, to: section) }
                return true
            } isTargeted: { drop.isTargeted = $0 }
        }
    }
}

private struct ItemChip: View {
    let item: MenuBarItem
    let current: TuckCore.Section
    @ObservedObject var model: MenuBarModel
    /// Its width, and which side a dragged item over it would land on.
    @StateObject private var drop = DropState()

    var body: some View {
        let chip = HStack(spacing: 6) {
            Image(nsImage: icon).resizable().frame(width: 18, height: 18)
            Text(item.displayName).lineLimit(1)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(.background, in: Capsule())
        .overlay(Capsule().strokeBorder(.separator))
        .overlay(alignment: drop.side == true ? .trailing : .leading) {
            if drop.side != nil {
                Capsule().fill(Color.accentColor).frame(width: 3).padding(.vertical, 2)
                    .offset(x: drop.side == true ? 5 : -5)
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { drop.width = $0 }
        .onDrop(of: [.plainText], delegate: ChipDrop(target: item.id, state: drop, model: model))
        .opacity(item.isMovable ? 1 : 0.5)
        .help(item.isMovable ? item.displayName : "\(item.displayName) can't be moved")
        .contextMenu {
            ForEach(TuckCore.Section.allCases.filter { $0 != current }) { target in
                Button("Move to \(target.title)") { Task { await model.move(itemID: item.id, to: target) } }
            }
        }

        if item.isMovable {
            chip.draggable(item.id)
        } else {
            chip
        }
    }

    private var icon: NSImage {
        // System menu extras are drawn by MenuBarAgent, whose app icon is blank.
        if item.bundleID?.hasPrefix("com.apple.menuextra.") == true || item.bundleID == "com.apple.TextInputMenuAgent" {
            return NSImage(systemSymbolName: "menubar.rectangle", accessibilityDescription: nil)!
        }
        return NSRunningApplication(processIdentifier: item.pid)?.icon
            ?? NSImage(systemSymbolName: "app", accessibilityDescription: nil)!
    }
}

/// Lays children out left to right, starting a new row when one is full.
private struct FlowLayout: SwiftUI.Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews, width: proposal.width ?? .infinity)
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(subviews, width: bounds.width) {
            var x = bounds.minX
            for i in row.indices {
                let size = subviews[i].sizeThatFits(.unspecified)
                subviews[i].place(at: CGPoint(x: x, y: y + (row.height - size.height) / 2), proposal: .unspecified)
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row { var indices: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> [Row] {
        var rows: [Row] = [Row()]
        for (i, view) in subviews.enumerated() {
            let size = view.sizeThatFits(.unspecified)
            let extra = rows[rows.count - 1].indices.isEmpty ? size.width : spacing + size.width
            if rows[rows.count - 1].width + extra > width, !rows[rows.count - 1].indices.isEmpty {
                rows.append(Row())
            }
            var row = rows[rows.count - 1]
            row.width += row.indices.isEmpty ? size.width : spacing + size.width
            row.height = max(row.height, size.height)
            row.indices.append(i)
            rows[rows.count - 1] = row
        }
        return rows.filter { !$0.indices.isEmpty }
    }
}

/// Dropping an item on a chip puts it before or after that item, by which
/// half of the chip the pointer is over.
private struct ChipDrop: DropDelegate {
    let target: String
    let state: DropState
    let model: MenuBarModel

    private var width: CGFloat { state.width }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        state.side = info.location.x > width / 2
        return DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) { state.side = nil }

    func performDrop(info: DropInfo) -> Bool {
        let after = info.location.x > width / 2
        state.side = nil
        guard let provider = info.itemProviders(for: [.plainText]).first else { return false }
        _ = provider.loadObject(ofClass: NSString.self) { object, _ in
            guard let id = object as? String, id != target else { return }
            Task { @MainActor in await model.move(itemID: id, beside: target, after: after) }
        }
        return true
    }
}

/// View state for drop targets. An object rather than `@State`, which needs a
/// macro plugin the Command Line Tools don't ship.
@MainActor
private final class DropState: ObservableObject {
    @Published var isTargeted = false
    @Published var width: CGFloat = 0
    /// While an item is dragged over a chip: true if it would land after it.
    @Published var side: Bool?
}
