import SwiftUI
import Combine
import WidgetKit

@MainActor
class HomeViewModel: ObservableObject {
    @Published var userStats: UserStats?
    @Published var submissionStats: SubmissionStats?
    @Published var solveStats: SolveStats?
    @Published var achievementStats: AchievementStats?
    @Published var recentSolves: [Solve]?
    @Published var todayRevisions: [Revision] = []
    @Published var completedRevisions: [Revision] = []  // Completed revisions for last 7 days
    @Published var revisionScore: RevisionScoreResponse?
    @Published var revisionLoad: RevisionLoadBreakdown?
    @Published var frozenDates: Set<String> = []  // YYYY-MM-DD format for reliable comparison
    @Published var isLoading = false
    @Published var errorMessage: String?

    /// Every revision the server returned, unfiltered. The load card needs a
    /// 28-day window, while the weekly-activity card only needs 7 days, so the
    /// two views filter the same list differently rather than each keeping
    /// their own copy.
    private var successfulLoads = 0
    private var allRevisions: [Revision] = []

    /// How many solves the *home feed* pulls on refresh.
    ///
    /// This used to be 200, and it was the single heaviest call in the refresh:
    /// each row carries an AI analysis blob, a mistake-tag array and the full
    /// attempt history. Recent Solves and Mistake Analysis were the only cards
    /// that genuinely needed that depth, and they now live on the Problems tab,
    /// which owns its own deeper fetch. The home charts (heatmap, hours, time,
    /// attempts) only need enough history to fill their x-axes, so they ask for
    /// far less — and because every fetch merges into the shared persisted
    /// cache, opening Problems once tops the home charts up for good.
    static let homeSolveLimit = 60

    init() {
        // Load persisted data immediately if available
        do {
            self.userStats = DataManager.shared.userStats
            self.submissionStats = DataManager.shared.submissionStats
            self.solveStats = DataManager.shared.solveStats
            self.achievementStats = DataManager.shared.achievementStats
            self.recentSolves = DataManager.shared.recentSolves
            self.todayRevisions = DataManager.shared.todayRevisions
            self.completedRevisions = DataManager.shared.completedRevisions
            self.revisionScore = DataManager.shared.revisionScore
            self.frozenDates = DataManager.shared.frozenDates
        }
    }

    func loadData(username: String = "", forceRefresh: Bool = false) async {
        guard !isLoading else { return }
        if !forceRefresh && DataManager.shared.isCacheFresh {
            rebuildLoadBreakdown()
            return
        }
        isLoading = true
        successfulLoads = 0
        errorMessage = nil
        defer { isLoading = false }
        // Every section publishes its own result. A profile or optional section
        // failing cannot discard successful stats, revisions or solve history.
        async let user: Void = loadUserStats(username: username)
        async let submissions: Void = loadSubmissionStats()
        async let solves: Void = loadSolves()
        async let achievements: Void = loadAchievements()
        async let revisions: Void = loadTodayRevisions()
        async let history: Void = loadRevisionHistory()
        async let freezes: Void = loadFreezes()
        async let score: Void = loadScore()
        _ = await (user, submissions, solves, achievements, revisions, history, freezes, score)
        guard !Task.isCancelled else { return }
        if userStats == nil && solveStats == nil && recentSolves == nil && submissionStats == nil && achievementStats == nil && revisionScore == nil {
            errorMessage = "Couldn't load your activity. Pull down to try again."
        }
        if successfulLoads == 9 {
            DataManager.shared.lastFetchTimestamp = Date()
        }
        DataManager.shared.persistData()
        if let stats = userStats?.stats {
            updateWidgets(userStats: stats, recentSolve: recentSolves?.first, revisions: todayRevisions)
        }
        DataManager.shared.checkSolvedTodayAndEndActivity()
    }

    private func loadUserStats(username: String) async {
        guard let data = try? await NetworkService.shared.getUserStats(username: username), !Task.isCancelled else { return }
        successfulLoads += 1
        userStats = data
        DataManager.shared.userStats = data
    }

    private func loadSubmissionStats() async {
        guard let data = try? await NetworkService.shared.getSubmissionStats(), !Task.isCancelled else { return }
        successfulLoads += 1
        submissionStats = data
        DataManager.shared.submissionStats = data
    }

    private func loadSolves() async {
        async let stats = try? NetworkService.shared.getSolveStats()
        let limit = DataManager.shared.recentSolves?.isEmpty == false ? 15 : Self.homeSolveLimit
        if let data = try? await NetworkService.shared.getSolves(limit: limit), !Task.isCancelled {
            successfulLoads += 1
            recentSolves = DataManager.shared.mergeAndPersistSolves(data.solves)
            rebuildLoadBreakdown()
        }
        if let data = await stats, !Task.isCancelled {
            successfulLoads += 1
            solveStats = data
            DataManager.shared.solveStats = data
        }
    }

    private func loadAchievements() async {
        guard let data = try? await NetworkService.shared.getAchievementStats(), !Task.isCancelled else { return }
        successfulLoads += 1
        achievementStats = data
        DataManager.shared.achievementStats = data
    }

    private func loadTodayRevisions() async {
        guard let data = try? await NetworkService.shared.getRevisions(upcoming: true, limit: 50), !Task.isCancelled else { return }
        let today = Calendar.current.startOfDay(for: Date())
        successfulLoads += 1
        todayRevisions = data.revisions.filter { Calendar.current.startOfDay(for: $0.scheduledDate) <= today }
        DataManager.shared.todayRevisions = todayRevisions
    }

    private func loadRevisionHistory() async {
        guard let data = try? await NetworkService.shared.getGroupedRevisions(includeCompleted: true), !Task.isCancelled else { return }
        successfulLoads += 1
        allRevisions = data.groups.flatMap { $0.revisions }
        let cutoff = Calendar.current.date(byAdding: .day, value: -7, to: Calendar.current.startOfDay(for: Date())) ?? Date()
        completedRevisions = allRevisions.filter { ($0.completedDate ?? .distantPast) >= cutoff }
        DataManager.shared.completedRevisions = completedRevisions
        rebuildLoadBreakdown()
    }

    private func loadFreezes() async {
        guard let data = try? await NetworkService.shared.getUsedFreezeDates(), !Task.isCancelled else { return }
        successfulLoads += 1
        frozenDates = Set(data.freezeDates)
        DataManager.shared.frozenDates = frozenDates
    }

    private func loadScore() async {
        guard let data = try? await NetworkService.shared.getRevisionScore(), !Task.isCancelled else { return }
        successfulLoads += 1
        revisionScore = data
        DataManager.shared.revisionScore = data
    }

    /// Recomputes the training-load card from whatever revisions and solves are
    /// currently in memory. Cheap enough to call after either wave lands.
    private func rebuildLoadBreakdown() {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let windowStart = calendar.date(byAdding: .day, value: -ActivityMetrics.loadBaselineDays, to: today) ?? today

        let recentRevisions = allRevisions.filter { revision in
            guard let completed = ActivityTimestamp.date(from: revision.completedAt) else { return false }
            return completed >= windowStart
        }

        revisionLoad = RevisionLoadBreakdown.build(
            revisions: recentRevisions,
            solves: recentSolves ?? []
        )
    }

    private func hasSolvedToday(recentSolves: [Solve]?) -> Bool {
        guard let solves = recentSolves else { return false }

        let calendar = Calendar.current
        let now = Date()

        return solves.contains { solve in
            guard let solveDate = solve.activityDate else { return false }
            return calendar.isDate(solveDate, inSameDayAs: now)
        }
    }

    private func updateWidgets(userStats: UserStatsData, recentSolve: Solve?, revisions: [Revision]) {
        // Update streak widget
        let solvedToday = hasSolvedToday(recentSolves: self.recentSolves)
        WidgetDataUpdater.shared.updateStreakStatus(
            solvedToday: solvedToday,
            currentStreak: userStats.currentStreak,
            totalXp: userStats.totalXp,
            totalSolves: userStats.totalSolves
        )

        // Update all widgets with complete data
        WidgetDataUpdater.shared.updateWidgetData(
            userStats: userStats,
            recentSolve: recentSolve,
            revisions: revisions,
            achievementStats: self.achievementStats?.stats,
            solvedToday: solvedToday
        )
    }

    func refreshWidgets() {
        // Refresh widgets with current cached data when app is opened
        guard let userStats = self.userStats?.stats else { return }

        // Recalculate solvedToday in case it changed
        let solvedToday = hasSolvedToday(recentSolves: self.recentSolves)

        WidgetDataUpdater.shared.updateStreakStatus(
            solvedToday: solvedToday,
            currentStreak: userStats.currentStreak,
            totalXp: userStats.totalXp,
            totalSolves: userStats.totalSolves
        )

        WidgetDataUpdater.shared.updateWidgetData(
            userStats: userStats,
            recentSolve: self.recentSolves?.first,
            revisions: self.todayRevisions,
            achievementStats: self.achievementStats?.stats,
            solvedToday: solvedToday
        )
    }
}

#Preview {
    HomeView()
        .environmentObject(AuthViewModel())
}
