import SwiftUI
import Charts
import Combine
import WidgetKit

struct HomeView: View {
    @EnvironmentObject var authViewModel: AuthViewModel
    @StateObject private var viewModel = HomeViewModel()
    @ObservedObject var paletteManager = ColorPaletteManager.shared
    @ObservedObject private var ringsManager = RingsManager.shared
    @ObservedObject private var inbox = NotificationInboxManager.shared
    @State private var showingNotifications = false

    /// Once-per-visit latch for the feed's chroma sweeps.
    ///
    /// Lives here rather than on the card because the card is inside a `LazyVStack` and is
    /// disposed when it scrolls out of the keep-alive window — a latch on the card would reset on
    /// scroll and the sweep would replay every time the user scrolled back to the top.
    ///
    /// `NavigationStack` keeps this view mounted underneath whatever gets pushed, so `onAppear`
    /// here does *not* reliably fire on the way back. The reset is therefore hung off the pushed
    /// destinations' `onDisappear` — see the `NavigationLink`s in the feed below. That is
    /// deterministic: leaving a detail view clears the gate, so the feed sweeps again when it is
    /// uncovered, and nothing else does.
    @StateObject private var sweepGate = ChromaSweepGate()
    
    private var formattedDate: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "EEEE, MMM d"
        return formatter.string(from: Date())
    }

    
    var body: some View {
        NavigationStack {
            ScrollView {
                // NOTE: These were plain `VStack`s. A plain VStack makes every card
                // (including multiple Charts-framework charts, the activity heatmap
                // grid, and the achievement/insight cards) a permanently-live node in
                // SwiftUI's AttributeGraph the instant HomeView appears, whether it's
                // on screen or not. Since NavigationLink keeps HomeView mounted
                // *underneath* whatever gets pushed, any environment change during a
                // push transition (e.g. safe-area insets shifting as the nav/tab bar
                // chrome animates) forces a full re-validation of that entire giant
                // tree at once — which is what was producing the multi-second
                // "Severe Hang" + 100% CPU right after tapping into a card.
                // `LazyVStack` only keeps children near the visible scroll region as
                // live graph nodes, so a re-validation pass has far less to walk.
                LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                    // ONE pinned header — heading + glance cards together, the
                    // same proven structure as Friends. Splitting it into two
                    // pinned pieces made the blur look broken. The action chips
                    // are the first content row: non-sticky, they scroll away
                    // underneath the header.
                    Section {
                        ActionChipRow(chips: [
                            ActionChip(
                                id: "alerts",
                                systemImage: "bell",
                                title: "Notifications",
                                tintIndex: 1,
                                badge: inbox.unreadCount > 0 ? inbox.unreadCount : nil,
                                action: { showingNotifications = true }
                            ),
                            ActionChip(
                                id: "profile",
                                systemImage: "person.circle.fill",
                                title: "Profile",
                                tintIndex: 3,
                                avatarURL: authViewModel.currentUser?.profileImageURL.flatMap { URL(string: $0) },
                                destination: AnyView(SettingsView())
                            )
                        ])
                        .padding(.top, 10)

                        feedContent
                            .padding(.horizontal)
                            .padding(.top, 12)
                    } header: {
                        StickyQuickGlanceHeader(
                            title: formattedDate,
                            items: hasGlanceData ? quickGlanceItems : [QuickGlanceItem](),
                            destination: quickGlanceDestination
                        )
                    }
                }
            }

            // Reach the very top edge so the header's blur covers the status
            // bar strip (otherwise iOS's safe area leaves a gap there).
            .ignoresSafeArea(edges: .top)
            .background(Color.black)
            // The header pins as a section header — no safeAreaInset — so the
            // scroll gestures never originate on it and pull-to-refresh stays
            // clean.
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showingNotifications) {
                NotificationsView()
            }
            .refreshable {
                async let data: Void = viewModel.loadData(forceRefresh: true)
                async let rings: Void = ringsManager.refresh()
                async let badge: Void = inbox.refreshUnreadCount()
                _ = await (data, rings, badge)
            }
            // The system spinner is hidden behind the sticky header, so show
            // our own themed loader instead.
            .traverseRefreshLoader(
                isRefreshing: viewModel.isLoading,
                topInset: ScreenInsets.top + quickGlanceHeaderHeight
            )
        }
        .task {
            async let data: Void = viewModel.loadData()
            async let rings: Void = ringsManager.refresh()
            async let badge: Void = inbox.refreshUnreadCount()
            _ = await (data, rings, badge)
        }
        .onChange(of: authViewModel.currentUser?.username) { _, username in
            if let username { WidgetDataUpdater.shared.currentUsername = username }
        }
        .onReceive(NotificationCenter.default.publisher(for: .revisionCompleted)) { _ in
            Task {
                await viewModel.loadData(forceRefresh: true)
                await ringsManager.refreshAfterActivity()
            }
        }
        .preferredColorScheme(.dark)
    }


    /// The feed below the pinned glance cards.
    @ViewBuilder
    private var feedContent: some View {
                    if let error = viewModel.errorMessage {
                ErrorView(message: error, retry: {
                    Task {
                        await viewModel.loadData(username: authViewModel.currentUser?.username ?? "", forceRefresh: true)
                    }
                })
            } else if let userStats = viewModel.userStats, userStats.stats.totalSolves == 0 {
                // A brand-new account. Every card below is built from
                // solve history, so without this branch the feed is a
                // blank black screen with a date on it — which reads as
                // a broken app rather than an empty one.
                GettingStartedEmptyState(
                    title: "Your feed fills in from your first solve",
                    message: "Traverse reads your practice from the browser and reports it back here. There is nothing to show until then.",
                    // This sits inside the feed's `LazyVStack`, so without the gate the
                    // headline would re-sweep every time the row is recycled by a scroll.
                    sweepGate: sweepGate
                )
            } else {
                // Streak — full width, with the day's rings on the right.
                // It used to share a row with the revision score card;
                // that card is a full-width training-load tile now, so the
                // streak takes the whole row.
                //
                // `longestStreak` is the real "best" figure. The fallback
                // is only for caches written before the backend started
                // sending it — `totalStreakDays` is a running total, so it
                // is wrong here, just not wrong-by-a-lot.
                //
                // The rings come from `RingsManager` rather than from the
                // stats payload because they answer a different question:
                // the stats say how long you have been consistent, the
                // rings say what you still owe today. Separate endpoints
                // also mean a ring fetch failure cannot blank the streak.
                if let userStats = viewModel.userStats {
                    StreakCard(
                        streak: userStats.stats.currentStreak,
                        maxStreak: userStats.stats.longestStreak ?? userStats.stats.totalStreakDays,
                        rings: ringsManager.progress,
                        // The week strip reads solve history and freeze days. Both are
                        // already on the view model for the heatmap, so this is plumbing
                        // rather than a new fetch.
                        solves: viewModel.recentSolves ?? [],
                        frozenDates: viewModel.frozenDates,
                        sweepGate: sweepGate
                    )
                }

                // Revision Load — full-width tile, taps through to the
                // trend screen.
                //
                // Every destination below carries `.onDisappear { sweepGate.reset() }`.
                // That is what makes the feed's sweep replay when you come back from a
                // detail view, and what keeps it from replaying while you stay put.
                NavigationLink(destination: RevisionLoadDetailView(
                    breakdown: viewModel.revisionLoad ?? .empty,
                    revisionScore: viewModel.revisionScore?.score,
                    paletteManager: paletteManager
                ).onDisappear { sweepGate.reset() }) {
                    RevisionLoadCard(
                        breakdown: viewModel.revisionLoad,
                        revisionScore: viewModel.revisionScore?.score,
                        paletteManager: paletteManager
                    )
                }
                .buttonStyle(PlainButtonStyle())
                
                // Main Stats Cards
                if let solveStats = viewModel.solveStats {
                    MainStatsCard(stats: solveStats.stats, paletteManager: paletteManager)
                }
                
                // Charts Section
                LazyVStack(spacing: 16) {
                    // Achievements and Insights side by side
                    if let achievementStats = viewModel.achievementStats,
                       let solves = viewModel.recentSolves, !solves.isEmpty {
                        HStack(alignment: .top, spacing: 16) {
                            NavigationLink(destination: AllAchievementsView().onDisappear { sweepGate.reset() }) {
                                AchievementStatsCard(stats: achievementStats.stats, paletteManager: paletteManager)
                            }
                            .buttonStyle(PlainButtonStyle())
                            ProductivityInsightsCard(solves: solves, completedRevisions: viewModel.completedRevisions, paletteManager: paletteManager)
                        }
                    } else if let achievementStats = viewModel.achievementStats {
                        NavigationLink(destination: AllAchievementsView().onDisappear { sweepGate.reset() }) {
                            AchievementStatsCard(stats: achievementStats.stats, paletteManager: paletteManager)
                        }
                        .buttonStyle(PlainButtonStyle())
                    }
                    
                    if let solves = viewModel.recentSolves, !solves.isEmpty {
                        // Activity heatmap, full width now that the
                        // difficulty card that shared its row is gone.
                        NavigationLink(destination: ActivityDetailView(solves: solves, frozenDates: viewModel.frozenDates, paletteManager: paletteManager).onDisappear { sweepGate.reset() }) {
                            SolveHeatmapCard(solves: solves, frozenDates: viewModel.frozenDates, paletteManager: paletteManager)
                        }
                        .buttonStyle(PlainButtonStyle())
                        
                        BestSolvingHoursCard(solves: solves, paletteManager: paletteManager)
                        
                        // Time and attempts, as Step Count style tiles.
                        HStack(alignment: .top, spacing: 12) {
                            NavigationLink(destination: MetricDetailView(kind: .time, solves: solves, paletteManager: paletteManager).onDisappear { sweepGate.reset() }) {
                                TimeAnalysisCard(solves: solves, paletteManager: paletteManager)
                            }
                            .buttonStyle(PlainButtonStyle())
                            
                            NavigationLink(destination: MetricDetailView(kind: .attempts, solves: solves, paletteManager: paletteManager).onDisappear { sweepGate.reset() }) {
                                AttemptsAnalysisCard(solves: solves, paletteManager: paletteManager)
                            }
                            .buttonStyle(PlainButtonStyle())
                        }
                    }
                }
    }

    }

    /// Cards only make sense once real stats exist — on a brand-new account
    /// or an error state the header shows just the title.
    private var hasGlanceData: Bool {
        viewModel.errorMessage == nil && (viewModel.userStats?.stats.totalSolves ?? 0) > 0
    }

    /// The four quick-glance cards: streak, solves, mistakes, revision load.
    /// Each carries the mini-visualization that matches its metric — a week
    /// strip for the streak, a 7-day bar trend for solves, a progress ring
    /// for the revision score.
    private var quickGlanceItems: [QuickGlanceItem] {
        let solves = viewModel.recentSolves ?? []
        let stats = viewModel.userStats?.stats
        let week = last7Days(solves: solves)

        return [
            QuickGlanceItem(
                id: "streak",
                systemImage: "flame.fill",
                value: "\(stats?.currentStreak ?? 0)",
                label: "Day Streak",
                tintIndex: 0,
                weekDots: week.dots
            ),
            QuickGlanceItem(
                id: "solves",
                systemImage: "checkmark.seal.fill",
                value: "\(stats?.totalSolves ?? 0)",
                label: "Solved",
                tintIndex: 1,
                sparkline: week.counts
            ),
            QuickGlanceItem(
                id: "mistakes",
                systemImage: "tag.fill",
                value: topMistakeTag(from: solves) ?? "—",
                label: "Top Mistake",
                tintIndex: 2
            ),
            QuickGlanceItem(
                id: "load",
                systemImage: "speedometer",
                value: viewModel.revisionScore.map { "\($0.score)" } ?? "—",
                label: "Revision Score",
                tintIndex: 3,
                progress: viewModel.revisionScore.map { Double($0.score) / 100.0 }
            )
        ]
    }

    /// Push targets for the cards — the same detail views the old feed cards
    /// (and the old Problems tab) pushed to, reused as-is. Destinations carry
    /// `onDisappear { sweepGate.reset() }` like every other push target on
    /// this screen — see the note on `sweepGate` above.
    private func quickGlanceDestination(_ item: QuickGlanceItem) -> AnyView {
        let solves = viewModel.recentSolves ?? []
        switch item.id {
        case "streak":
            return AnyView(ActivityDetailView(
                solves: solves,
                frozenDates: viewModel.frozenDates,
                paletteManager: paletteManager
            ).onDisappear { sweepGate.reset() })
        case "solves":
            return AnyView(AllSolvesView(solves: solves).onDisappear { sweepGate.reset() })
        case "mistakes":
            return AnyView(MistakeTagsDetailView(
                solves: solves,
                paletteManager: paletteManager
            ).onDisappear { sweepGate.reset() })
        case "load":
            return AnyView(RevisionLoadDetailView(
                breakdown: viewModel.revisionLoad ?? .empty,
                revisionScore: viewModel.revisionScore?.score,
                paletteManager: paletteManager
            ).onDisappear { sweepGate.reset() })
        default:
            return AnyView(EmptyView())
        }
    }

    /// Last 7 calendar days, oldest first: whether each day was a "good" day
    /// (solved something, or the streak was frozen) and how many solves it had.
    private func last7Days(solves: [Solve]) -> (dots: [Bool], counts: [Double]) {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        var counts = [Double](repeating: 0, count: 7)

        for solve in solves {
            guard let date = parseSolveDate(solve.solvedAt) else { continue }
            let day = calendar.startOfDay(for: date)
            guard let offset = calendar.dateComponents([.day], from: day, to: today).day,
                  (0..<7).contains(offset) else { continue }
            counts[6 - offset] += 1
        }

        let dayFormatter = DateFormatter()
        dayFormatter.dateFormat = "yyyy-MM-dd"
        let dots: [Bool] = (0..<7).map { offset in
            guard let day = calendar.date(byAdding: .day, value: offset - 6, to: today) else { return false }
            return counts[offset] > 0 || viewModel.frozenDates.contains(dayFormatter.string(from: day))
        }
        return (dots, counts)
    }

    private func parseSolveDate(_ string: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: string) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: string)
    }

    /// Most frequent mistake tag across recent solves — the one number that
    /// tells the user what to drill. Tapping the card opens the full breakdown.
    private func topMistakeTag(from solves: [Solve]) -> String? {
        var counts: [String: Int] = [:]
        for solve in solves {
            for tag in solve.mistakeTags ?? [] {
                counts[tag, default: 0] += 1
            }
        }
        return counts.max { $0.value < $1.value }?.key
    }

    private func hasSolvedToday(recentSolves: [Solve]?) -> Bool {        guard let solves = recentSolves else { return false }
        
        let calendar = Calendar.current
        let now = Date()
        
        // Create ISO8601 formatter that handles optional fractional seconds
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        
        return solves.contains { solve in
            // Try with fractional seconds first, then without
            var date = formatter.date(from: solve.solvedAt)
            if date == nil {
                formatter.formatOptions = [.withInternetDateTime]
                date = formatter.date(from: solve.solvedAt)
            }
            
            if let solveDate = date {
                return calendar.isDate(solveDate, inSameDayAs: now)
            }
            return false
        }
    }
    

}

// MARK: - Streak Card (Half Width)
