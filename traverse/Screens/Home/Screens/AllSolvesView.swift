import SwiftUI

/// The full solve list — the destination behind "View All" on the home feed.
///
/// It is also how a profile renders someone else's history, which is why it
/// takes a `title` and an optional paging callback: a friend's feed is
/// cursor-paginated on the server, so the list has to be able to pull the next
/// page rather than assume it holds everything.
///
/// Top area follows the app-wide language: a sticky title + quick-glance cards
/// (Total, This Week with a 7-day sparkline, Avg/Day, Best Day) over a
/// progressive backdrop blur. Search and topic filters are content — they
/// scroll away beneath the blur.
struct AllSolvesView: View {
    let solves: [Solve]
    var title: String = "All Solves"
    /// Invoked when the end of the list is reached and the server reported more
    /// rows. The caller is responsible for ignoring repeat calls.
    var onLoadMore: (() async -> Void)?

    @ObservedObject var paletteManager = ColorPaletteManager.shared
    @State private var searchText = ""
    @State private var selectedTopic: String? = nil
    @State private var isLoadingMore = false

    var availableTopics: [String] {
        let allTopics = solves.compactMap { $0.problem.topic }
        return Array(Set(allTopics)).filter { !$0.isEmpty }.sorted()
    }

    var filteredSolves: [Solve] {
        solves.filter { solve in
            let matchesSearch = searchText.isEmpty ||
                solve.problem.title.localizedCaseInsensitiveContains(searchText) ||
                solve.problem.slug.localizedCaseInsensitiveContains(searchText) ||
                (solve.problem.topic ?? "").localizedCaseInsensitiveContains(searchText) ||
                (solve.problem.subtopic ?? "").localizedCaseInsensitiveContains(searchText)

            let matchesTopic = selectedTopic == nil || solve.problem.topic == selectedTopic

            return matchesSearch && matchesTopic
        }
    }

    /// Only page while the user is looking at the unfiltered list — pulling more
    /// rows behind an active search would grow the list under a filter that
    /// cannot use them.
    private var canLoadMore: Bool {
        onLoadMore != nil && searchText.isEmpty && selectedTopic == nil
    }

    // MARK: - Quick-glance stats

    private func parseSolveDate(_ string: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: string) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: string)
    }

    /// Solves per calendar day for the last 7 days, oldest first.
    private var last7DaysCounts: [Double] {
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
        return counts
    }

    private var weekTotal: Int {
        Int(last7DaysCounts.reduce(0, +))
    }

    private var avgPerDay: String {
        String(format: "%.1f", Double(weekTotal) / 7.0)
    }

    /// The single most productive calendar day across the whole history.
    private var bestDayCount: Int {
        let calendar = Calendar.current
        var counts: [Date: Int] = [:]
        for solve in solves {
            guard let date = parseSolveDate(solve.solvedAt) else { continue }
            counts[calendar.startOfDay(for: date), default: 0] += 1
        }
        return counts.values.max() ?? 0
    }

    private var glanceItems: [QuickGlanceItem] {
        [
            QuickGlanceItem(
                id: "total",
                systemImage: "checkmark.seal.fill",
                value: "\(solves.count)",
                label: "Total",
                tintIndex: 1
            ),
            QuickGlanceItem(
                id: "week",
                systemImage: "calendar",
                value: "\(weekTotal)",
                label: "This Week",
                tintIndex: 2,
                sparkline: last7DaysCounts
            ),
            QuickGlanceItem(
                id: "avg",
                systemImage: "chart.bar.fill",
                value: avgPerDay,
                label: "Avg / Day",
                tintIndex: 3
            ),
            QuickGlanceItem(
                id: "best",
                systemImage: "flame.fill",
                value: "\(bestDayCount)",
                label: "Best Day",
                tintIndex: 0
            )
        ]
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 16, pinnedViews: [.sectionHeaders]) {
                Section {
                    Group {
                        // Search — content, not chrome: scrolls away under the
                        // pinned header, like the action bars on the main screens.
                        searchBar

                        if !availableTopics.isEmpty {
                            topicFilter
                        }

                        if filteredSolves.isEmpty {
                    // Two different nothings: no solves at all is a new account,
                    // while an empty result on a non-empty list is a filter that
                    // excluded everything. Saying "no solves match your
                    // criteria" to someone who has never solved anything sends
                    // them looking for a filter to clear.
                    if solves.isEmpty {
                        GettingStartedEmptyState(
                            title: "No solves yet",
                            message: "This is where your solve history lives. It fills in from the browser extension as you practise."
                        )
                    } else {
                        EmptyStateView(
                            icon: "magnifyingglass",
                            title: "No solves match your criteria",
                            message: "Try a different search term, or clear the topic filter.",
                            actionTitle: "Clear Filters",
                            action: {
                                HapticManager.shared.selection()
                                searchText = ""
                                selectedTopic = nil
                            }
                        )
                    }
                } else {
                    LazyVStack(spacing: 12) {
                        ForEach(filteredSolves) { solve in
                            SolveRow(solve: solve, paletteManager: paletteManager)
                        }

                        if canLoadMore {
                            HStack {
                                Spacer()
                                ProgressView()
                                Spacer()
                            }
                            .padding(.vertical, 12)
                            // Fires when the footer scrolls into view, which is
                            // when the next page is actually wanted.
                            .task {
                                guard !isLoadingMore else { return }
                                isLoadingMore = true
                                await onLoadMore?()
                                isLoadingMore = false
                            }
                        }
                    }
                    .padding(.horizontal)
                    .padding(.bottom, 16)
                }
                    }
                    .padding(.top, 8)
                } header: {
                    // Sticky header pins once the search/filters scroll away.
                    StickyQuickGlanceHeader(
                        title: title,
                        items: glanceItems,
                        showsBackButton: true
                    )
                }
            }
        }
        .ignoresSafeArea(edges: .top)
        .background(Color.black.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
    }

    // MARK: - Filters

    private var searchBar: some View {
        HStack {
            Image(systemName: "magnifyingglass")
                .foregroundColor(.secondary)
            TextField("Search problems, topics, subtopics...", text: $searchText)
                .textFieldStyle(PlainTextFieldStyle())
                .autocorrectionDisabled()
            if !searchText.isEmpty {
                Button(action: { searchText = "" }) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(.secondary)
                }
            }
        }
        .padding(10)
        .background(Color.white.opacity(0.1))
        .cornerRadius(10)
        .padding(.horizontal)
    }

    private var topicFilter: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Button(action: {
                    withAnimation {
                        selectedTopic = nil
                    }
                }) {
                    Text("All Topics")
                        .font(.caption)
                        .fontWeight(.medium)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(selectedTopic == nil ? paletteManager.selectedPalette.primary : Color.white.opacity(0.1))
                        .foregroundColor(selectedTopic == nil ? .black : .white)
                        .cornerRadius(12)
                }

                ForEach(availableTopics, id: \.self) { topic in
                    Button(action: {
                        withAnimation {
                            if selectedTopic == topic {
                                selectedTopic = nil
                            } else {
                                selectedTopic = topic
                            }
                        }
                    }) {
                        Text(topic)
                            .font(.caption)
                            .fontWeight(.medium)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(selectedTopic == topic ? paletteManager.selectedPalette.primary : Color.white.opacity(0.1))
                            .foregroundColor(selectedTopic == topic ? .black : .white)
                            .cornerRadius(12)
                    }
                }
            }
            .padding(.horizontal)
        }
    }
}
