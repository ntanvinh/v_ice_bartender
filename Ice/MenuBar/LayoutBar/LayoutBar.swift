//
//  LayoutBar.swift
//  Ice
//

import SwiftUI

struct LayoutBar: View {
    private struct Representable: NSViewRepresentable {
        let appState: AppState
        let section: MenuBarSection.Name
        let onDragHoverChanged: (Bool) -> Void

        func makeNSView(context: Context) -> LayoutBarScrollView {
            let scrollView = LayoutBarScrollView(appState: appState, section: section)
            scrollView.onDragHoverChanged = onDragHoverChanged
            return scrollView
        }

        func updateNSView(_ nsView: LayoutBarScrollView, context: Context) {
            nsView.onDragHoverChanged = onDragHoverChanged
        }
    }

    @EnvironmentObject var appState: AppState
    @ObservedObject var imageCache: MenuBarItemImageCache
    @State private var isDropTargeted = false

    let section: MenuBarSection.Name
    var isEmpty: Bool = false
    var showEmptyState: Bool = false

    private var backgroundShape: some InsettableShape {
        if #available(macOS 26.0, *) {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
        } else {
            RoundedRectangle(cornerRadius: 9, style: .circular)
        }
    }

    private var emptyPlaceholderText: LocalizedStringKey {
        switch section {
        case .visible:
            "Drag icons here to keep visible"
        case .hidden, .alwaysHidden:
            "Drag icons here to hide"
        }
    }

    var body: some View {
        mainContent
            .overlay {
                if showEmptyState, isEmpty, !isDropTargeted {
                    Text(emptyPlaceholderText)
                        .font(.callout)
                        .opacity(0.78)
                        .allowsHitTesting(false)
                }
            }
            .frame(height: 48)
            .frame(maxWidth: .infinity)
            .menuBarItemContainer(appState: appState)
            .containerShape(backgroundShape)
            .clipShape(backgroundShape)
            .contentShape([.interaction, .focusEffect], backgroundShape)
            .overlay {
                borderOverlay
                    .allowsHitTesting(false)
            }
    }

    @ViewBuilder
    private var borderOverlay: some View {
        if isDropTargeted {
            backgroundShape
                .strokeBorder(Color.accentColor, lineWidth: 2.5)
        } else if showEmptyState, isEmpty {
            backgroundShape
                .strokeBorder(
                    .secondary.opacity(0.55),
                    style: StrokeStyle(lineWidth: 1.5, dash: [6, 4])
                )
        } else {
            backgroundShape
                .strokeBorder(.quaternary)
        }
    }

    @ViewBuilder
    private var mainContent: some View {
        if imageCache.cacheFailed(for: section) {
            Text("Unable to display menu bar items")
                .font(.body)
        } else {
            Representable(appState: appState, section: section) { targeted in
                if isDropTargeted != targeted {
                    isDropTargeted = targeted
                }
            }
        }
    }
}
