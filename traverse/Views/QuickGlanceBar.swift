//
//  QuickGlanceBar.swift
//
//  The sticky top header shared by the main screens: a title row (with the
//  screen's actions) above a row of wide, short glass cards that surface one
//  number each. Tapping a card pushes the full detail page for it.
//
//  The header pins to the very top of the screen and the feed scrolls beneath
//  it, fading out under a progressive backdrop blur (GlurBackdrop's `GlurView`
//  — it blurs live content behind the header, strongest at the top and fading
//  to nothing at the bottom edge).
//
//  Cards can carry one mini-visualization, matched to the metric:
//    - `weekDots`  — a 7-dot week strip (streak: solved / frozen / missed days)
//    - `sparkline` — tiny bars for a 7-day trend (solves per day)
//    - `progress`  — a mini ring for anything that is a percentage (load)
//

import SwiftUI

import Glur
import GlurBackdrop

// MARK: - Screen insets

/// The status-bar inset, read once.
///
/// The screens let their ScrollView ignore the top safe area (so the header's
/// blur can reach the very top edge instead of stopping below the status bar,
/// where iOS would otherwise show its own background). The headers then add
/// this inset as padding themselves, so their content still clears the status
/// bar.
enum ScreenInsets {
    static var top: CGFloat {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first(where: { $0.activationState == .foregroundActive })?
            .windows.first(where: { $0.isKeyWindow })?
            .safeAreaInsets.top ?? 47
    }
}

/// Height of a quick-glance header's own content (title row + cards), not
/// counting the status bar. Used to place things just below a pinned header —
/// the refresh loader, for instance.
let quickGlanceHeaderHeight: CGFloat = 40 + 8 + 64 + 10

// MARK: - Progressive header blur

/// The header backdrop: Glur's backdrop blur (it blurs the live content
/// passing *behind* the header) over a gentle dark gradient that gives it
/// something to read against at rest.
///
/// Two bugs made the earlier version look broken, both fixed here:
///  1. The ramp stopped mid-header, leaving a hard edge ("cut off"). The masks
///     now run the full height of each segment, reaching zero only at the very
///     bottom edge of the header.
///  2. With no tint, the blur was invisible against the app's black
///     background. A subtle gradient (never harsh) keeps it visible.
///
/// `segment` matters when two pinned headers stack (heading above, glance
/// cards below): each takes its own slice of one continuous ramp, so the pair
/// reads as a single dissolve with no band between them.
struct ProgressiveBlur: View {
    enum Segment {
        /// Heading row: strongest blur and darkest tint.
        case top
        /// Cards row: continues the heading's ramp down to zero.
        case bottom
        /// Whole header in one view (Friends, All Solves, Mistake Analysis).
        case single
    }

    var segment: Segment = .single

    private var blurMask: GlurMask {
        switch segment {
        case .top:
            // Full strength at the top edge, still strong at the bottom edge —
            // the cards segment picks up from here.
            return .linear(
                stops: [.init(intensity: 1.0, location: 0),
                        .init(intensity: 0.65, location: 1.0)],
                startPoint: .top, endPoint: .bottom
            )
        case .bottom:
            // Continues from the heading and eases all the way to zero.
            return .linear(
                stops: [.init(intensity: 0.65, location: 0),
                        .init(intensity: 0.3, location: 0.5),
                        .init(intensity: 0.0, location: 1.0)],
                startPoint: .top, endPoint: .bottom
            )
        case .single:
            // One header, one long ramp to zero — no hard edge anywhere.
            return .linear(
                stops: [.init(intensity: 1.0, location: 0),
                        .init(intensity: 0.6, location: 0.45),
                        .init(intensity: 0.25, location: 0.8),
                        .init(intensity: 0.0, location: 1.0)],
                startPoint: .top, endPoint: .bottom
            )
        }
    }

    private var tintStops: [Gradient.Stop] {
        switch segment {
        case .top:
            return [.init(color: .black.opacity(0.5), location: 0),
                    .init(color: .black.opacity(0.32), location: 1)]
        case .bottom:
            return [.init(color: .black.opacity(0.32), location: 0),
                    .init(color: .black.opacity(0.14), location: 0.5),
                    .init(color: .clear, location: 1)]
        case .single:
            return [.init(color: .black.opacity(0.5), location: 0),
                    .init(color: .black.opacity(0.28), location: 0.45),
                    .init(color: .black.opacity(0.1), location: 0.8),
                    .init(color: .clear, location: 1)]
        }
    }

    var body: some View {
        ZStack {
            // Subtle tint — enough to read against black, never a hard bar.
            LinearGradient(stops: tintStops, startPoint: .top, endPoint: .bottom)

            // The blur itself: GlurView blurs the content scrolling behind the
            // header, shaped by the same ramp as the tint. It is inset from the
            // header's bottom edge so the blurred band stays shorter than the
            // header and the fade finishes well before the content below.
            GlurView(radius: 16, mask: blurMask)
                .padding(.bottom, 20)
                .frame(maxHeight: .infinity, alignment: .top)
        }
        // Pure decoration — never intercept the feed's gestures.
        .allowsHitTesting(false)
    }
}

// MARK: - Item model

struct QuickGlanceItem: Identifiable {
    let id: String
    let systemImage: String
    let value: String
    let label: String
    /// Index into the palette's color ramp, so cards stay on-theme.
    let tintIndex: Int
    /// Optional badge count (e.g. pending friend requests).
    var badge: Int? = nil
    /// Seven booleans, oldest → today. Filled dot = good day.
    var weekDots: [Bool]? = nil
    /// Small bars, oldest → newest, normalized against the max.
    var sparkline: [Double]? = nil
    /// 0...1 — draws a mini progress ring next to the value.
    var progress: Double? = nil
}

// MARK: - Single-piece sticky header

/// Title row + quick-glance cards in one pinned header, for screens whose
/// header has no separate action-chip row (Friends, All Solves, Mistake
/// Analysis). Home and Revisions use `StickyTitleRow` + `QuickGlanceBar` as two
/// sections instead, so their action chips can scroll away between them.
struct StickyQuickGlanceHeader<Actions: View>: View {
    let title: String
    let items: [QuickGlanceItem]
    var destination: ((QuickGlanceItem) -> AnyView)? = nil
    var onTap: ((QuickGlanceItem) -> Void)? = nil
    /// Pushed detail views hide the system nav bar, so they need their own
    /// back affordance in the title row.
    var showsBackButton: Bool = false
    @ViewBuilder var actions: () -> Actions

    @Environment(\.dismiss) private var dismiss

    /// Convenience init for headers with no title-row actions.
    init(title: String,
         items: [QuickGlanceItem],
         destination: ((QuickGlanceItem) -> AnyView)? = nil,
         onTap: ((QuickGlanceItem) -> Void)? = nil,
         showsBackButton: Bool = false) where Actions == EmptyView {
        self.title = title
        self.items = items
        self.destination = destination
        self.onTap = onTap
        self.showsBackButton = showsBackButton
        self.actions = { EmptyView() }
    }

    init(title: String,
         items: [QuickGlanceItem],
         destination: ((QuickGlanceItem) -> AnyView)? = nil,
         onTap: ((QuickGlanceItem) -> Void)? = nil,
         showsBackButton: Bool = false,
         @ViewBuilder actions: @escaping () -> Actions) {
        self.title = title
        self.items = items
        self.destination = destination
        self.onTap = onTap
        self.showsBackButton = showsBackButton
        self.actions = actions
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                if showsBackButton {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.primary)
                    }
                    .accessibilityLabel("Back")
                }

                Text(title)
                    .font(.title3.weight(.bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)

                Spacer(minLength: 0)

                actions()
            }
            .padding(.horizontal)

            if !items.isEmpty {
                QuickGlanceBar(items: items, destination: destination, onTap: onTap)
            }
        }
        .padding(.top, ScreenInsets.top + 6)
        .padding(.bottom, 10)
        .background {
            ProgressiveBlur(segment: .single)
        }
    }
}

// MARK: - Sticky title row

/// Just the page heading (title + optional back/actions), pinned over a
/// gentle progressive blur. Used as the FIRST pinned section header so the
/// heading is always the topmost element — action chips and glance cards live
/// in their own sections below it.
struct StickyTitleRow<Actions: View>: View {
    let title: String
    var showsBackButton: Bool = false
    @ViewBuilder var actions: () -> Actions

    @Environment(\.dismiss) private var dismiss

    /// Convenience init for headings with no actions.
    init(title: String, showsBackButton: Bool = false) where Actions == EmptyView {
        self.title = title
        self.showsBackButton = showsBackButton
        self.actions = { EmptyView() }
    }

    init(title: String, showsBackButton: Bool = false, @ViewBuilder actions: @escaping () -> Actions) {
        self.title = title
        self.showsBackButton = showsBackButton
        self.actions = actions
    }

    var body: some View {
        HStack(spacing: 10) {
            if showsBackButton {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.primary)
                }
                .accessibilityLabel("Back")
            }

            Text(title)
                .font(.title3.weight(.bold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)

            Spacer(minLength: 0)

            actions()
        }
        .padding(.horizontal)
        .padding(.top, ScreenInsets.top + 6)
        .padding(.bottom, 10)
        .background {
            ProgressiveBlur(segment: .top)
        }
    }
}

// MARK: - Action chips

/// One action chip — an individual Liquid Glass container (the same language
/// as the glance cards below, just non-sticky), with an icon, a label, and an
/// optional badge.
struct ActionChip: Identifiable {
    let id: String
    let systemImage: String
    let title: String
    var tintIndex: Int = 1
    var badge: Int? = nil
    /// Optional avatar image (the Profile chip) — shown in a circle instead of
    /// the symbol.
    var avatarURL: URL? = nil
    /// If set, the chip pushes this view; otherwise `action` runs on tap.
    var destination: AnyView? = nil
    var action: (() -> Void)? = nil
}

/// A horizontally-scrollable row of individual glass chips, all NORMALIZED to
/// one uniform size — no content-driven sizing, so every container renders
/// identically. Runs edge-to-edge. Non-sticky: screens place it in scroll
/// content between the pinned heading and the pinned glance cards, so it
/// scrolls away and the cards slide up into the freed space.
struct ActionChipRow: View {
    let chips: [ActionChip]

    @ObservedObject private var paletteManager = ColorPaletteManager.shared
    private let lightFeedback = UIImpactFeedbackGenerator(style: .light)

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(chips) { chip in
                    chipView(chip)
                }
            }
            .padding(.horizontal, 12)
        }
        .frame(height: 46)
        .scrollBounceBehavior(.basedOnSize)
        .clipped()
        // The chips row carries its own vertical breathing room so the two
        // pinned headers around it can stack flush (spacing 0) and still read
        // as one continuous blurred header.
        .padding(.vertical, 6)
        .onAppear { lightFeedback.prepare() }
    }

    @ViewBuilder
    private func chipView(_ chip: ActionChip) -> some View {
        let tint = paletteManager.color(at: chip.tintIndex)

        if let destination = chip.destination {
            NavigationLink(destination: destination) {
                chipLabel(chip, tint: tint)
            }
            .buttonStyle(PlainButtonStyle())
        } else {
            Button {
                lightFeedback.impactOccurred()
                chip.action?()
            } label: {
                chipLabel(chip, tint: tint)
            }
            .buttonStyle(PlainButtonStyle())
        }
    }

    private func chipLabel(_ chip: ActionChip, tint: Color) -> some View {
        HStack(spacing: 7) {
            if let avatarURL = chip.avatarURL {
                // Profile photo in a circle, same footprint as the symbol.
                AsyncImage(url: avatarURL) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        Image("def_user").resizable().scaledToFill()
                    }
                }
                .frame(width: 22, height: 22)
                .clipShape(Circle())
                .overlay(Circle().strokeBorder(.white.opacity(0.2), lineWidth: 0.5))
            } else {
                Image(systemName: chip.systemImage)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(tint)
            }

            Text(chip.title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)

            if let badge = chip.badge, badge > 0 {
                Text(badge > 9 ? "9+" : "\(badge)")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 4.5)
                    .padding(.vertical, 1.5)
                    .background(Capsule().fill(tint))
            }
        }
        // Normalized: every chip is identical — sized for the biggest label.
        .frame(width: 118, height: 44)
        .quickGlanceGlass()
    }
}

// MARK: - Bar

struct QuickGlanceBar: View {
    let items: [QuickGlanceItem]

    /// Return the push destination for an item, or `nil` to get a plain tap
    /// (button) instead of a NavigationLink — screens that present sheets or
    /// switch sections return nil and handle `onTap` themselves.
    var destination: ((QuickGlanceItem) -> AnyView)? = nil
    var onTap: ((QuickGlanceItem) -> Void)? = nil
    /// True when the bar is a standalone pinned header (Home, Revisions) and
    /// needs its own progressive blur behind it.
    var showsBlurBackground: Bool = false

    private let lightFeedback = UIImpactFeedbackGenerator(style: .light)

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(items) { item in
                    card(for: item)
                }
            }
            // Inset from the screen edges, like the rest of the content.
            .padding(.horizontal, 16)
        }
        // Locked height + size-based bouncing + hard clip: the row can never
        // stretch, bounce vertically, bleed past its bounds, or fight the
        // screen's pull-to-refresh.
        .frame(height: 64)
        .scrollBounceBehavior(.basedOnSize)
        .clipped()
        .background {
            if showsBlurBackground {
                // Cards row of a two-part header — the lower slice of one
                // continuous gradient shared with the heading above it.
                ProgressiveBlur(segment: .bottom)
            }
        }
        .onAppear { lightFeedback.prepare() }
    }

    @ViewBuilder
    private func card(for item: QuickGlanceItem) -> some View {
        // NavigationLink when a destination exists (keeps the normal push
        // animation and back-swipe); plain Button otherwise.
        if let destination {
            NavigationLink(destination: destination(item)) {
                QuickGlanceCardContent(item: item)
            }
            .buttonStyle(PlainButtonStyle())
        } else {
            Button {
                lightFeedback.impactOccurred()
                onTap?(item)
            } label: {
                QuickGlanceCardContent(item: item)
            }
            .buttonStyle(PlainButtonStyle())
        }
    }
}

// MARK: - Card

private struct QuickGlanceCardContent: View {
    let item: QuickGlanceItem
    @ObservedObject var paletteManager = ColorPaletteManager.shared

    private var tint: Color { paletteManager.color(at: item.tintIndex) }

    var body: some View {
        HStack(spacing: 10) {
            // Icon chip
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(tint.opacity(0.18))
                .frame(width: 38, height: 38)
                .overlay {
                    Image(systemName: item.systemImage)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(tint)
                }

            // Value + label
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    Text(item.value)
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)

                    if let badge = item.badge, badge > 0 {
                        Text(badge > 9 ? "9+" : "\(badge)")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(Capsule().fill(tint))
                    }
                }

                Text(item.label)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            // The text wins the width fight against the mini-visualization,
            // so labels like "Day Streak" compress the viz instead of
            // truncating.
            .layoutPriority(1)

            Spacer(minLength: 0)

            // Metric-matched mini visualization
            if let progress = item.progress {
                MiniProgressRing(progress: min(max(progress, 0), 1), tint: tint)
            } else if let sparkline = item.sparkline, !sparkline.isEmpty {
                MiniSparkline(values: sparkline, tint: tint)
            } else if let weekDots = item.weekDots, weekDots.count == 7 {
                MiniWeekDots(days: weekDots, tint: tint)
            }
        }
        .padding(.horizontal, 12)
        .frame(width: 188, height: 62, alignment: .leading)
        .quickGlanceGlass()
    }
}

// MARK: - Mini visualizations

/// 7-day strip: filled = a good day, faint = missed.
private struct MiniWeekDots: View {
    let days: [Bool]
    let tint: Color

    var body: some View {
        HStack(spacing: 2.5) {
            ForEach(days.indices, id: \.self) { index in
                Circle()
                    .fill(days[index] ? tint : Color.white.opacity(0.15))
                    .frame(width: 5, height: 5)
            }
        }
        .padding(.trailing, 2)
    }
}

/// Tiny bar trend, normalized against the tallest value.
private struct MiniSparkline: View {
    let values: [Double]
    let tint: Color

    private var peak: Double {
        max(values.max() ?? 1, 1)
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: 2.5) {
            ForEach(values.indices, id: \.self) { index in
                let fraction = max(0.12, values[index] / peak)
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(tint.opacity(index == values.count - 1 ? 1.0 : 0.45))
                    .frame(width: 4, height: 22 * fraction)
            }
        }
        .frame(height: 24, alignment: .bottom)
    }
}

/// Mini ring for anything expressed as a percentage.
private struct MiniProgressRing: View {
    let progress: Double
    let tint: Color

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.white.opacity(0.12), lineWidth: 3.5)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(tint, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: 26, height: 26)
        .padding(.trailing, 2)
    }
}

// MARK: - Glass background

/// Liquid Glass on iOS 26+, ultraThinMaterial below.
extension View {
    @ViewBuilder
    func quickGlanceGlass() -> some View {
        Group {
            if #available(iOS 26.0, *) {
                self.glassEffect(.regular, in: .rect(cornerRadius: 18))
            } else {
                self.background(.ultraThinMaterial, in: .rect(cornerRadius: 18))
            }
        }
    }
}

// MARK: - Preview

#Preview {
    ZStack {
        Color.black.ignoresSafeArea()
        VStack(spacing: 24) {
            StickyQuickGlanceHeader(
                title: "Friday, Oct 16",
                items: [
                    QuickGlanceItem(id: "streak", systemImage: "flame.fill", value: "12", label: "Day Streak", tintIndex: 0, weekDots: [true, true, false, true, true, true, true]),
                    QuickGlanceItem(id: "solves", systemImage: "checkmark.seal.fill", value: "348", label: "Solved", tintIndex: 1, sparkline: [2, 5, 3, 8, 6, 4, 9]),
                    QuickGlanceItem(id: "mistakes", systemImage: "tag.fill", value: "DP", label: "Top Mistake", tintIndex: 2),
                    QuickGlanceItem(id: "load", systemImage: "speedometer", value: "84", label: "Revision Score", tintIndex: 3, progress: 0.84)
                ],
                actions: { EmptyView() }
            )
            ActionChipRow(chips: [
                ActionChip(id: "freezes", systemImage: "snowflake", title: "Freezes", tintIndex: 3, badge: 2),
                ActionChip(id: "limit", systemImage: "slider.horizontal.3", title: "Daily Limit", tintIndex: 4),
                ActionChip(id: "exam", systemImage: "graduationcap.fill", title: "Exam Mode", tintIndex: 0),
                ActionChip(id: "ml", systemImage: "brain.head.profile", title: "ML Info", tintIndex: 2)
            ])
            Spacer()
        }
    }
    .preferredColorScheme(.dark)
}
