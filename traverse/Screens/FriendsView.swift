//
//  FriendsView.swift
//  traverse
//

import SwiftUI
import Combine

@MainActor
class FriendsViewModel: ObservableObject {
    @Published var friends: [Friend] = []
    @Published var receivedRequests: [FriendRequest] = []
    @Published var sentRequests: [FriendRequest] = []
    @Published var friendStreaks: [FriendStreak] = []
    @Published var isLoading = false
    @Published var errorMessage: String?
    
    private var hasLoadedFriends = false
    private var hasLoadedRequests = false
    private var hasLoadedStreaks = false
    
    /// Get the friend streak for a specific friend by username
    func getStreakForFriend(_ username: String) -> FriendStreak? {
        friendStreaks.first { $0.friend.username == username }
    }
    
    func loadFriends(force: Bool = false) async {
        // Use cached data from DataManager if available and not forcing refresh
        if !force && DataManager.shared.hasData {
            friends = DataManager.shared.friends
            hasLoadedFriends = true
            return
        }
        
        guard !hasLoadedFriends || force else { return }
        
        isLoading = true
        errorMessage = nil
        
        do {
            friends = try await NetworkService.shared.getFriends()
            DataManager.shared.friends = friends
            hasLoadedFriends = true
        } catch is CancellationError {
            // Ignore - user released pull-to-refresh
        } catch let error as NSError where error.domain == NSURLErrorDomain && error.code == NSURLErrorCancelled {
            // Ignore - request was cancelled
        } catch {
            errorMessage = error.localizedDescription
        }
        
        isLoading = false
    }
    
    func loadRequests(force: Bool = false) async {
        // Use cached data from DataManager if available and not forcing refresh
        if !force && DataManager.shared.hasData {
            receivedRequests = DataManager.shared.receivedRequests
            sentRequests = DataManager.shared.sentRequests
            hasLoadedRequests = true
            return
        }
        
        guard !hasLoadedRequests || force else { return }
        
        do {
            async let received = NetworkService.shared.getReceivedFriendRequests()
            async let sent = NetworkService.shared.getSentFriendRequests()
            
            receivedRequests = try await received
            sentRequests = try await sent
            
            DataManager.shared.receivedRequests = receivedRequests
            DataManager.shared.sentRequests = sentRequests
            
            AchievementToastManager.shared.checkFriendRequests(receivedRequests)
            
            hasLoadedRequests = true
        } catch is CancellationError {
            // Ignore - user released pull-to-refresh
        } catch let error as NSError where error.domain == NSURLErrorDomain && error.code == NSURLErrorCancelled {
            // Ignore - request was cancelled
        } catch {
            errorMessage = error.localizedDescription
        }
    }
    
    func loadFriendStreaks(force: Bool = false) async {
        // Use cached data from DataManager if available and not forcing refresh
        if !force && !DataManager.shared.friendStreaks.isEmpty {
            friendStreaks = DataManager.shared.friendStreaks
            hasLoadedStreaks = true
            print("[FriendsViewModel] Loaded \(friendStreaks.count) friend streaks from cache")
            return
        }
        
        guard !hasLoadedStreaks || force else { 
            print("[FriendsViewModel] Skipping streak load - already loaded")
            return 
        }
        
        do {
            friendStreaks = try await NetworkService.shared.getFriendStreaks()
            DataManager.shared.friendStreaks = friendStreaks
            DataManager.shared.persistData()
            hasLoadedStreaks = true
            print("[FriendsViewModel] Loaded \(friendStreaks.count) friend streaks from network")
            for streak in friendStreaks {
                print("[FriendsViewModel] Streak with \(streak.friend.username): current=\(streak.currentStreak)")
            }
        } catch {
            // Silently fail for friend streaks - not critical
            print("[FriendsViewModel] Failed to load friend streaks: \(error)")
        }
    }
    
    func acceptRequest(_ request: FriendRequest) async {
        do {
            _ = try await NetworkService.shared.acceptFriendRequest(requestId: request.id)
            await loadRequests(force: true)
            await loadFriends(force: true)
            HapticManager.shared.success()
        } catch {
            errorMessage = error.localizedDescription
            HapticManager.shared.error()
        }
    }
    
    func rejectRequest(_ request: FriendRequest) async {
        do {
            try await NetworkService.shared.rejectFriendRequest(requestId: request.id)
            await loadRequests(force: true)
            HapticManager.shared.success()
        } catch {
            errorMessage = error.localizedDescription
            HapticManager.shared.error()
        }
    }
    
    func cancelRequest(_ request: FriendRequest) async {
        do {
            try await NetworkService.shared.cancelFriendRequest(requestId: request.id)
            await loadRequests(force: true)
            HapticManager.shared.success()
        } catch {
            errorMessage = error.localizedDescription
            HapticManager.shared.error()
        }
    }
    
    func removeFriend(_ friend: Friend) async {
        do {
            try await NetworkService.shared.removeFriend(username: friend.username)
            await loadFriends(force: true)
            HapticManager.shared.success()
        } catch {
            errorMessage = error.localizedDescription
            HapticManager.shared.error()
        }
    }
}

struct FriendsView: View {
    @StateObject private var viewModel = FriendsViewModel()
    @StateObject private var streakRequestsViewModel = FriendStreakRequestsViewModel()
    @StateObject private var paletteManager = ColorPaletteManager.shared
    @EnvironmentObject var authViewModel: AuthViewModel
    @State private var showingRequests = false
    @State private var showingSearch = false
    @State private var showingQRSheet = false
    @State private var showingQRScanner = false

    /// Everything waiting on an answer, both kinds. Drives the single toolbar badge.
    private var pendingRequestCount: Int {
        viewModel.receivedRequests.count + streakRequestsViewModel.receivedRequests.count
    }
    
    // Leaderboard: Top 3 by weighted score (streak has more weight)
    private var leaderboard: [Friend] {
        viewModel.friends
            .sorted { friend1, friend2 in
                let score1 = friend1.currentStreak * 10 + friend1.totalXp / 100
                let score2 = friend2.currentStreak * 10 + friend2.totalXp / 100
                return score1 > score2
            }
            .prefix(3)
            .map { $0 }
    }
    
    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                Group {
                    if viewModel.errorMessage != nil {
                        VStack(spacing: 0) {
                            friendsFallbackHeader
                            errorContent
                        }
                        .ignoresSafeArea(edges: .top)
                    } else if viewModel.friends.isEmpty {
                        VStack(spacing: 0) {
                            friendsFallbackHeader
                            EmptyFriendsView()
                        }
                        .ignoresSafeArea(edges: .top)
                    } else {
                        friendsList(proxy)
                    }
                }
                // The list case pins its header INSIDE the scroll view (see
                // friendsList) so the feed scrolls beneath the blur. The
                // fallback states above carry a static header instead.
                .toolbar(.hidden, for: .navigationBar)
                // The search and QR entry points belong to the list, not to the tab.
                // As a bottom inset they push the list up instead of floating over
                // the last row, and because they are attached here they vanish the
                // moment you push into a profile — previously they hovered above
                // every screen in the tab, including ones they have nothing to do
                // with.
                .safeAreaInset(edge: .bottom) {
                    searchBar
                }
                .refreshable {
                // Use Task to prevent early cancellation from pull-to-refresh gesture
                await Task {
                    await viewModel.loadFriends(force: true)
                    await viewModel.loadRequests(force: true)
                    await viewModel.loadFriendStreaks(force: true)
                }.value
            }
            // The system spinner sits behind the sticky header; show ours.
            .traverseRefreshLoader(
                isRefreshing: viewModel.isLoading,
                topInset: ScreenInsets.top + quickGlanceHeaderHeight
            )
            .sheet(isPresented: $showingRequests) {
                RequestsView(
                    friendsViewModel: viewModel,
                    streakViewModel: streakRequestsViewModel,
                    paletteManager: paletteManager
                )
            }
            .sheet(isPresented: $showingSearch) {
                UserSearchView()
            }
            .sheet(isPresented: $showingQRSheet) {
                QRCodeSheetView()
            }
            .fullScreenCover(isPresented: $showingQRScanner) {
                QRScannerView()
            }
            .task {
                // Load friends and streaks in parallel for faster display
                async let friendsTask: () = viewModel.loadFriends()
                async let streaksTask: () = viewModel.loadFriendStreaks()
                async let requestsTask: () = viewModel.loadRequests()
                async let streakRequestsTask: () = streakRequestsViewModel.loadRequests()
                _ = await (friendsTask, streaksTask, requestsTask, streakRequestsTask)
            }
            .onReceive(NotificationCenter.default.publisher(for: .socialRequestsChanged)) { _ in
                Task {
                    async let friends: Void = viewModel.loadFriends(force: true)
                    async let requests: Void = viewModel.loadRequests(force: true)
                    async let streaks: Void = viewModel.loadFriendStreaks(force: true)
                    async let streakRequests: Void = streakRequestsViewModel.loadRequests(force: true)
                    _ = await (friends, requests, streaks, streakRequests)
                }
            }
            .alert("Error", isPresented: .constant(viewModel.errorMessage != nil)) {
                Button("OK") {
                    viewModel.errorMessage = nil
                }
            } message: {
                if let error = viewModel.errorMessage {
                    Text(error)
                }
            }
            }
        }
        .preferredColorScheme(.dark)
    }
    
    private var searchBar: some View {
        HStack(spacing: 10) {
            Button {
                showingSearch = true
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.subheadline.weight(.medium))
                    Text("Search friends")
                        .font(.subheadline)
                    Spacer(minLength: 0)
                }
                .foregroundStyle(.secondary)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity)
            }
            .glassEffect(in: Capsule())
            
            Menu {
                Button {
                    showingQRSheet = true
                } label: {
                    Label("Show My QR Code", systemImage: "qrcode")
                }
                
                Button {
                    showingQRScanner = true
                } label: {
                    Label("Scan QR Code", systemImage: "qrcode.viewfinder")
                }
            } label: {
                Image(systemName: "qrcode")
                    .font(.body.weight(.medium))
                    .foregroundStyle(.primary)
                    .frame(width: 46, height: 46)
            }
            .glassEffect(in: Circle())
        }
        .padding(.horizontal)
        .padding(.bottom, 8)
    }
    
    private func friendsList(_ proxy: ScrollViewProxy) -> some View {
        ScrollView {
            LazyVStack(spacing: 20, pinnedViews: [.sectionHeaders]) {
                Section {
                    Group {
                        // Leaderboard Section
                        if !leaderboard.isEmpty {
                            LeaderboardSection(leaderboard: leaderboard, paletteManager: paletteManager)
                                .id(leaderboardAnchor)
                        }
                
                // All Friends Section Header
                HStack {
                    Text("ALL FRIENDS")
                        .font(.caption)
                        .fontWeight(.bold)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(viewModel.friends.count)")
                        .font(.caption)
                        .fontWeight(.bold)
                        .foregroundStyle(paletteManager.color(at: 3))
                }
                .padding(.horizontal, 4)
                
                // Friends List
                LazyVStack(spacing: 16) {
                    ForEach(Array(viewModel.friends.enumerated()), id: \.element.id) { index, friend in
                        NavigationLink(value: friend.username) {
                            FriendRow(
                                friend: friend,
                                paletteManager: paletteManager,
                                friendStreak: viewModel.getStreakForFriend(friend.username)
                            )
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button(role: .destructive) {
                                Task {
                                    await viewModel.removeFriend(friend)
                                }
                            } label: {
                                Label("Remove Friend", systemImage: "person.fill.xmark")
                            }
                        }
                    }
                }
                    }
                    .padding(.horizontal)
                } header: {
                    friendsHeader(proxy)
                }
            }
            .padding(.bottom, 16)
        }
        // Reach the very top edge so the header's blur covers the status bar
        // strip instead of leaving a gap for iOS's own background.
        .ignoresSafeArea(edges: .top)
        .navigationDestination(for: String.self) { username in
            UserProfileView(username: username)
        }
    }

    /// Static title row for the states without a list (error / no friends):
    /// just the title and the requests button, no cards to pin.
    private var friendsFallbackHeader: some View {
        StickyQuickGlanceHeader(
            title: "Friends",
            items: [],
            actions: {
                Button {
                    showingRequests = true
                } label: {
                    Image(systemName: "person.crop.circle.badge.clock")
                        .font(.system(size: 19, weight: .medium))
                }
                .accessibilityLabel(
                    pendingRequestCount > 0
                        ? "Requests, \(pendingRequestCount) waiting"
                        : "Requests"
                )
            }
        )
    }

    private var errorContent: some View {
        VStack(spacing: 16) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 48))
                .foregroundStyle(.secondary)
            if let error = viewModel.errorMessage {
                Text(error)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            Button("Retry") {
                Task {
                    await viewModel.loadFriends()
                    await viewModel.loadRequests()
                }
            }
            .buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }

    // MARK: - Sticky header

    private let leaderboardAnchor = "friends-leaderboard"

    /// Title row + the four quick-glance cards, pinned. The ScrollViewReader
    /// proxy lives in the body, so the rank card can scroll the list to the
    /// leaderboard section.
    private func friendsHeader(_ proxy: ScrollViewProxy) -> some View {
        StickyQuickGlanceHeader(
            title: "Friends",
            items: viewModel.friends.isEmpty ? [] : friendsGlanceItems,
            onTap: { item in
                switch item.id {
                case "requests":
                    showingRequests = true
                case "rank":
                    withAnimation {
                        proxy.scrollTo(leaderboardAnchor, anchor: .top)
                    }
                case "add":
                    showingSearch = true
                case "qr":
                    showingQRSheet = true
                default:
                    break
                }
            },
            actions: {
                // With no friends there are no cards, so requests keep a
                // tappable entry point in the title row.
                if viewModel.friends.isEmpty {
                    Button {
                        showingRequests = true
                    } label: {
                        Image(systemName: "person.crop.circle.badge.clock")
                            .font(.system(size: 19, weight: .medium))
                    }
                    .accessibilityLabel(
                        pendingRequestCount > 0
                            ? "Requests, \(pendingRequestCount) waiting"
                            : "Requests"
                    )
                }
            }
        )
    }

    private var friendsGlanceItems: [QuickGlanceItem] {
        [
            QuickGlanceItem(
                id: "requests",
                systemImage: "person.crop.circle.badge.clock",
                value: "\(pendingRequestCount)",
                label: "Requests",
                tintIndex: 1,
                badge: pendingRequestCount
            ),
            QuickGlanceItem(
                id: "rank",
                systemImage: "trophy.fill",
                value: myRank.map { "#\($0)" } ?? "—",
                label: "Your Rank",
                tintIndex: 0
            ),
            QuickGlanceItem(
                id: "add",
                systemImage: "person.badge.plus",
                value: "Add",
                label: "Find Friends",
                tintIndex: 2
            ),
            QuickGlanceItem(
                id: "qr",
                systemImage: "qrcode",
                value: "QR",
                label: "My Code",
                tintIndex: 3
            )
        ]
    }

    /// Where the signed-in user sits in the friends ranking, using the same
    /// weighted score the leaderboard section uses (streak weighs more).
    private var myRank: Int? {
        guard let username = authViewModel.currentUser?.username else { return nil }
        let sorted = viewModel.friends.sorted {
            ($0.currentStreak * 10 + $0.totalXp / 100) > ($1.currentStreak * 10 + $1.totalXp / 100)
        }
        return sorted.firstIndex { $0.username == username }.map { $0 + 1 }
    }
}

// MARK: - Leaderboard (Elegant Gradient Design)
struct LeaderboardSection: View {
    let leaderboard: [Friend]
    @ObservedObject var paletteManager: ColorPaletteManager
    
    var body: some View {
        VStack(spacing: 0) {
            if leaderboard.isEmpty {
                // Empty state
                VStack(spacing: 12) {
                    Image(systemName: "person.2.slash")
                        .font(.system(size: 32))
                        .foregroundStyle(.secondary)
                    Text("Add friends to see the leaderboard")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 40)
                .background(Color(UIColor.systemGray6))
                .cornerRadius(16)
            } else {
                // Elegant gradient leaderboard card
                ZStack {
                    // Gradient background
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    paletteManager.color(at: 0).opacity(0.4),
                                    paletteManager.color(at: 1).opacity(0.3),
                                    paletteManager.color(at: 2).opacity(0.2)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    
                    // Content
                    VStack(spacing: 12) {
                        // Header
                        HStack {
                            Image(systemName: "trophy.fill")
                                .foregroundStyle(.yellow)
                            Text("LEADERBOARD")
                                .font(.caption)
                                .fontWeight(.bold)
                                .foregroundStyle(.white.opacity(0.8))
                            Spacer()
                        }
                        
                        // Divider after header
                        Rectangle()
                            .fill(.white.opacity(0.1))
                            .frame(height: 1)
                        
                        // Top 3 Names
                        VStack(spacing: 0) {
                            ForEach(Array(leaderboard.prefix(3).enumerated()), id: \.element.id) { index, friend in
                                LeaderboardNameRow(
                                    rank: index + 1,
                                    friend: friend,
                                    paletteManager: paletteManager
                                )
                                
                                // Separator between rows (not after last)
                                if index < min(leaderboard.count, 3) - 1 {
                                    Rectangle()
                                        .fill(.white.opacity(0.08))
                                        .frame(height: 1)
                                        .padding(.leading, 52)
                                }
                            }
                        }
                    }
                    .padding(16)
                }
            }
        }
    }
}

// MARK: - Leaderboard Name Row
struct LeaderboardNameRow: View {
    let rank: Int
    let friend: Friend
    @ObservedObject var paletteManager: ColorPaletteManager
    
    private var rankIcon: String {
        switch rank {
        case 1: return "crown.fill"
        case 2: return "medal.fill"
        case 3: return "medal.fill"
        default: return "circle.fill"
        }
    }
    
    private var rankColor: Color {
        switch rank {
        case 1: return Color(red: 1.0, green: 0.84, blue: 0) // Gold
        case 2: return Color(red: 0.75, green: 0.75, blue: 0.8) // Silver
        case 3: return Color(red: 0.8, green: 0.5, blue: 0.2) // Bronze
        default: return .secondary
        }
    }
    
    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            // Rank Icon
            Image(systemName: rankIcon)
                .font(.system(size: rank == 1 ? 20 : 18))
                .foregroundStyle(rankColor)
                .frame(width: 32, height: 32)
            
            // Name (normal font, not serif)
            Text(friend.username)
                .font(.system(size: rank == 1 ? 22 : 18, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
            
            Spacer()
            
            // XP (aligned to baseline with name)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("\(friend.totalXp)")
                    .font(.system(size: rank == 1 ? 20 : 16, weight: .bold))
                    .foregroundStyle(rankColor)
                Text("XP")
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.6))
            }
        }
        .padding(.vertical, 10)
        .opacity(rank == 1 ? 1.0 : (rank == 2 ? 0.9 : 0.8))
    }
}

// MARK: - Friend Row (Compact)
struct FriendRow: View {
    let friend: Friend
    @ObservedObject var paletteManager: ColorPaletteManager
    var friendStreak: FriendStreak?

    private var streakColor: Color {
        paletteManager.color(at: 0)
    }

    var body: some View {
        HStack(spacing: 12) {
            // Avatar
            Circle()
                .fill(paletteManager.color(at: 2).gradient)
                .frame(width: 50, height: 50)
                .overlay {
                    Text(friend.username.prefix(1).uppercased())
                        .font(.title3)
                        .bold()
                        .foregroundStyle(.white)
                }
            
            // Info
            VStack(alignment: .leading, spacing: 4) {
                Text(friend.username)
                    .font(.headline)
                    .fontWeight(.semibold)
                
                HStack(spacing: 12) {
                    HStack(spacing: 4) {
                        Image(systemName: "flame.fill")
                            .font(.caption2)
                            .foregroundStyle(paletteManager.color(at: 0))
                        Text("\(friend.currentStreak)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    
                    HStack(spacing: 4) {
                        Image(systemName: "star.fill")
                            .font(.caption2)
                            .foregroundStyle(paletteManager.color(at: 1))
                        Text("\(friend.totalXp)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            
            Spacer()
        }
        .padding(16)
        .padding(.trailing, 40) // Always have space for text on right
        .background(Color(UIColor.systemGray6))
        .overlay(alignment: .trailing) {
            // Oversized streak number or "Start Streak!" text
            if let streak = friendStreak {
                Text("\(streak.currentStreak)")
                    .font(.system(size: 80, weight: .heavy, design: .rounded))
                    .foregroundStyle(streakColor.opacity(0.25))
                    .offset(x: 10, y: 0)
            } else {
                Text("Start!")
                    .font(.system(size: 32, weight: .heavy, design: .rounded))
                    .foregroundStyle(paletteManager.color(at: 0).opacity(0.3))
                    .offset(x: -8, y: 0)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

struct FriendCard: View {
    let friend: Friend
    @StateObject private var paletteManager = ColorPaletteManager.shared
    
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Circle()
                    .fill(paletteManager.selectedPalette.primary.gradient)
                    .frame(width: 50, height: 50)
                    .overlay {
                        Text(friend.username.prefix(1).uppercased())
                            .font(.title3)
                            .bold()
                            .foregroundStyle(.white)
                    }
                
                VStack(alignment: .leading, spacing: 4) {
                    Text(friend.username)
                        .font(.headline)
                        .foregroundStyle(.primary)
                    
                    Text(friend.visibility.capitalized)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                
                Spacer()
                
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding()
            
            Divider()
            
            HStack(spacing: 0) {
                FriendStatItem(
                    title: "Streak",
                    value: "\(friend.currentStreak)",
                    icon: "flame.fill",
                    color: paletteManager.selectedPalette.secondary
                )
                
                Divider()
                    .frame(height: 60)
                
                FriendStatItem(
                    title: "Total XP",
                    value: "\(friend.totalXp)",
                    icon: "star.fill",
                    color: paletteManager.selectedPalette.primary
                )
            }
            .padding()
        }
        .background(Color(UIColor.systemGray6))
        .cornerRadius(16)
        .shadow(color: .black.opacity(0.1), radius: 10, x: 0, y: 4)
    }
}

struct FriendStatItem: View {
    let title: String
    let value: String
    let icon: String
    let color: Color
    
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(color)
            
            Text(value)
                .font(.title2)
                .bold()
            
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

struct EmptyFriendsView: View {
    var body: some View {
        EmptyStateView(
            icon: "person.2.fill",
            title: "No Friends Yet",
            message: "Search for someone by username, or scan their QR code, to start comparing streaks and progress."
        )
    }
}

#Preview {
    FriendsView()
}
