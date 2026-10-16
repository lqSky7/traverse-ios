//
//  TraverseRefreshLoader.swift
//  traverse
//
//  The app's own pull-to-refresh indicator.
//
//  The system spinner is drawn at the very top of the scroll view — which is
//  exactly where the sticky header and its progressive scrim sit, so it was
//  effectively invisible. The refresh gesture itself works fine, so screens
//  keep `.refreshable` and show this instead while a refresh is in flight:
//  a palette-coloured ring in a small glass capsule, right below the header.
//

import SwiftUI

struct TraverseRefreshLoader: View {
    @ObservedObject private var paletteManager = ColorPaletteManager.shared
    @State private var spin = false

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .trim(from: 0, to: 0.72)
                .stroke(
                    AngularGradient(
                        colors: paletteManager.selectedPalette.swiftUIColors
                            + [paletteManager.selectedPalette.primary],
                        center: .center
                    ),
                    style: StrokeStyle(lineWidth: 2.5, lineCap: .round)
                )
                .frame(width: 16, height: 16)
                .rotationEffect(.degrees(spin ? 360 : 0))
                .animation(
                    .linear(duration: 0.9).repeatForever(autoreverses: false),
                    value: spin
                )

            Text("Refreshing")
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .quickGlanceGlass()
        .onAppear { spin = true }
    }
}

extension View {
    /// Shows the themed refresh loader just below a pinned header.
    ///
    /// - Parameter topInset: how far down the loader sits — pass the header's
    ///   height so it clears the pinned cards.
    func traverseRefreshLoader(isRefreshing: Bool, topInset: CGFloat) -> some View {
        overlay(alignment: .top) {
            if isRefreshing {
                TraverseRefreshLoader()
                    .padding(.top, topInset)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: isRefreshing)
    }
}

#Preview {
    ZStack {
        Color.black.ignoresSafeArea()
        TraverseRefreshLoader()
    }
    .preferredColorScheme(.dark)
}
