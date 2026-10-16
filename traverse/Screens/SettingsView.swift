import SwiftUI
import Glur

/// Settings, reorganized. It left the tab bar (reached from Home's toolbar
/// avatar now) and is grouped by what the user is trying to do rather than by
/// where the feature happened to grow:
///
/// - **Account & Security** — who you are and who is allowed in.
/// - **Personalization** — how the app looks. All of the theme controls live
///   here, including the vibrancy ("Pastel ↔ Bright") slider that used to be
///   buried inside the profile editor.
/// - **App** — how the app behaves day to day.
///
/// Freeze Shop moved to the Revisions tab (it protects scheduled revisions)
/// and Shader Demos were dropped — a dev tool, not a user setting.
struct SettingsView: View {
    @EnvironmentObject var authViewModel: AuthViewModel
    @ObservedObject var paletteManager = ColorPaletteManager.shared
    @State private var subscriptionActive: Bool?
    private var isPro: Bool { subscriptionActive ?? (authViewModel.currentUser?.isSubscriptionActive == true) }
    @State private var showingEditProfile = false
    @State private var showingChangePassword = false
    @State private var showingDeleteAccount = false
    @State private var showingLogoutConfirmation = false
    @State private var showingImportPalette = false
    @State private var paletteInput = ""
    @State private var importError: String?
    @State private var isLoading = false
    @State private var showingDreamPicker = false
    @State private var showingNotificationSettings = false
    @State private var showingActiveSessions = false

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                // Profile header — tap to edit your details.
                if let user = authViewModel.currentUser {
                    profileHeader(user)
                }

                // MARK: Account & Security
                settingsSection("Account & Security") {
                    settingsRow(
                        icon: "person.circle.fill",
                        title: "Edit Profile",
                        subtitle: "Email and visibility",
                        tint: paletteManager.color(at: 3)
                    ) { showingEditProfile = true }

                    Divider().background(.white.opacity(0.08))

                    settingsRow(
                        icon: "lock.fill",
                        title: "Change Password",
                        subtitle: "Update your password",
                        tint: paletteManager.color(at: 4)
                    ) { showingChangePassword = true }

                    Divider().background(.white.opacity(0.08))

                    settingsRow(
                        icon: "laptopcomputer.and.iphone",
                        title: "Active Sessions",
                        subtitle: "Manage signed-in devices",
                        tint: paletteManager.color(at: 1)
                    ) { showingActiveSessions = true }

                    Divider().background(.white.opacity(0.08))

                    NavigationLink {
                        BillingView()
                    } label: {
                        settingsRowLabel(
                            icon: "creditcard",
                            title: "Billing",
                            subtitle: "Plan and payments",
                            tint: paletteManager.color(at: 2)
                        )
                    }
                    .buttonStyle(SettingsRowButtonStyle())

                    Divider().background(.white.opacity(0.08))

                    settingsRow(
                        icon: "rectangle.portrait.and.arrow.right.fill",
                        title: "Logout",
                        subtitle: "Sign out of this device",
                        tint: .red
                    ) { showingLogoutConfirmation = true }

                    Divider().background(.white.opacity(0.08))

                    settingsRow(
                        icon: "trash.fill",
                        title: "Delete Account",
                        subtitle: "Permanently remove your account",
                        tint: .red
                    ) { showingDeleteAccount = true }
                }

                // MARK: Personalization
                settingsSection("Personalization") {
                    // Palette chooser stays a menu — every option is one tap
                    // deep, no navigation needed.
                    Menu {
                        ForEach(paletteManager.allAvailablePalettes) { palette in
                            Button {
                                paletteManager.selectPalette(palette)
                            } label: {
                                HStack {
                                    Text(palette.name)
                                    if palette.id == paletteManager.selectedPalette.id {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }
                    } label: {
                        settingsRowLabel(
                            icon: "paintpalette.fill",
                            title: "Palette",
                            subtitle: paletteManager.selectedPalette.name,
                            tint: paletteManager.color(at: 0),
                            trailing: AnyView(
                                HStack(spacing: 5) {
                                    ForEach(paletteManager.selectedPalette.swiftUIColors.prefix(4), id: \.self) { color in
                                        Circle()
                                            .fill(color)
                                            .frame(width: 16, height: 16)
                                            .overlay(Circle().stroke(.white.opacity(0.2), lineWidth: 1))
                                    }
                                }
                            )
                        )
                    }
                    .buttonStyle(SettingsRowButtonStyle())

                    Divider().background(.white.opacity(0.08))

                    settingsRow(
                        icon: "circle.lefthalf.filled",
                        title: "Hue Picker",
                        subtitle: "Pick a vibe",
                        tint: paletteManager.color(at: 1)
                    ) { showingDreamPicker = true }

                    Divider().background(.white.opacity(0.08))

                    // The vibrancy slider used to live in the profile editor's
                    // "Theme Preferences" — it is a theme control, so it belongs
                    // here with the rest of them.
                    vibrancyRow

                    Divider().background(.white.opacity(0.08))

                    settingsRow(
                        icon: "arrow.down.circle.fill",
                        title: "Import Palette",
                        subtitle: "From coolors.co or SCSS",
                        tint: paletteManager.color(at: 2)
                    ) { showingImportPalette = true }
                }

                // MARK: App
                settingsSection("App") {
                    settingsRow(
                        icon: "bell.badge",
                        title: "Notifications",
                        subtitle: "Alerts and quiet hours",
                        tint: paletteManager.color(at: 1)
                    ) { showingNotificationSettings = true }

                    Divider().background(.white.opacity(0.08))

                    settingsRow(
                        icon: "calendar.badge.plus",
                        title: "Calendar Sync",
                        subtitle: "Add revisions to your calendar",
                        tint: paletteManager.color(at: 1),
                        action: subscribeToCalendar
                    )
                }
            }
            .padding(.horizontal)
            .padding(.vertical)
        }
        .background(Color.black)
        .navigationTitle("Settings")
        .task(id: authViewModel.currentUser?.id) {
            subscriptionActive = nil
            if let status = try? await NetworkService.shared.getSubscriptionStatus(), !Task.isCancelled {
                subscriptionActive = status.isSubscriptionActive
            }
        }
        .toolbarScrollMinimization()
        .sheet(isPresented: $showingEditProfile) {
            ProfileEditView()
                .environmentObject(authViewModel)
        }
        .sheet(isPresented: $showingChangePassword) {
            ChangePasswordView()
                .environmentObject(authViewModel)
        }
        .sheet(isPresented: $showingDeleteAccount) {
            DeleteAccountView()
                .environmentObject(authViewModel)
        }
        .sheet(isPresented: $showingImportPalette) {
            ImportPaletteView(paletteInput: $paletteInput, importError: $importError, onImport: {
                if paletteManager.importPalette(from: paletteInput) {
                    showingImportPalette = false
                    paletteInput = ""
                    importError = nil
                } else {
                    importError = "Invalid palette format. Please provide a coolors.co URL or SCSS colors."
                }
            })
        }
        .sheet(isPresented: $showingDreamPicker) {
            HuePicker()
                .presentationDetents([.fraction(0.72)])
                .presentationBackground(.background)
        }
        .sheet(isPresented: $showingNotificationSettings) {
            NotificationSettingsView()
        }
        .sheet(isPresented: $showingActiveSessions) {
            ActiveSessionsView()
        }
        .alert("Logout", isPresented: $showingLogoutConfirmation) {
            Button("Cancel", role: .cancel) { }
            Button("Logout", role: .destructive) {
                Task {
                    await handleLogout()
                }
            }
        } message: {
            Text("Are you sure you want to logout?")
        }
        .disabled(isLoading)
    }

    // MARK: - Profile Header

    @ViewBuilder
    private func profileHeader(_ user: User) -> some View {
        Button {
            showingEditProfile = true
        } label: {
            ZStack {
                // Blurred profile photo background
                GeometryReader { geometry in
                    Group {
                        if let imageUrl = user.profileImageURL, let url = URL(string: imageUrl) {
                            AsyncImage(url: url) { phase in
                                switch phase {
                                case .success(let image):
                                    image
                                        .resizable()
                                        .scaledToFill()
                                default:
                                    Image("def_user")
                                        .resizable()
                                        .scaledToFill()
                                }
                            }
                        } else {
                            Image("def_user")
                                .resizable()
                                .scaledToFill()
                        }
                    }
                    .frame(width: geometry.size.width, height: 180)
                    .clipped()
                }
                .frame(height: 180)
                .glur(radius: 12.0, offset: 0.2, interpolation: 0.5, direction: .down)
                .clipShape(RoundedRectangle(cornerRadius: 24))

                // Dark overlay for legibility
                RoundedRectangle(cornerRadius: 24)
                    .fill(Color.black.opacity(0.4))

                // Content
                VStack(spacing: 0) {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(user.username)
                                .font(.title)
                                .fontWeight(.bold)
                                .foregroundStyle(.white)
                                .opacity(0.9)

                            Text(user.email ?? "No email")
                                .font(.subheadline)
                                .foregroundStyle(.white)
                                .opacity(0.75)
                        }

                        Spacer()

                        Image(systemName: "pencil")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.8))
                            .padding(8)
                            .background(Circle().fill(.white.opacity(0.15)))
                    }
                    .padding(.trailing, isPro ? 96 : 0)
                    .padding(.bottom, 12)

                    Spacer()

                    // Stats Row
                    HStack(spacing: 32) {
                        VStack(spacing: 4) {
                            Text("\(user.currentStreak)")
                                .font(.title3)
                                .fontWeight(.bold)
                                .foregroundStyle(paletteManager.color(at: 0))
                            Text("Day Streak")
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.7))
                        }

                        Divider()
                            .frame(height: 30)
                            .background(Color.white.opacity(0.3))

                        VStack(spacing: 4) {
                            Text("\(user.totalXp)")
                                .font(.title3)
                                .fontWeight(.bold)
                                .foregroundStyle(paletteManager.color(at: 1))
                            Text("Total XP")
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.7))
                        }
                    }
                }
                .padding(16)
            }
            .frame(maxWidth: .infinity)
            .overlay(alignment: .topTrailing) {
                if isPro {
                    Text("PRO")
                        .font(.system(size: 44, weight: .black, design: .rounded))
                        .italic()
                        .foregroundStyle(paletteManager.selectedPalette.primary)
                        .rotationEffect(.degrees(12))
                        .padding(.trailing, 18)
                        .padding(.top, 12)
                        .allowsHitTesting(false)
                }
            }
        }
        .buttonStyle(SettingsRowButtonStyle())
    }

    // MARK: - Section + Row Building Blocks

    private func settingsSection<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.footnote)
                .fontWeight(.semibold)
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
                .padding(.leading, 6)

            VStack(spacing: 0) {
                content()
            }
            .background(RoundedRectangle(cornerRadius: 20).fill(.ultraThinMaterial))
            .overlay(RoundedRectangle(cornerRadius: 20).stroke(.white.opacity(0.1), lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 20))
        }
    }

    private func settingsRow(
        icon: String,
        title: String,
        subtitle: String,
        tint: Color,
        trailing: AnyView? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            action()
        } label: {
            settingsRowLabel(icon: icon, title: title, subtitle: subtitle, tint: tint, trailing: trailing)
        }
        .buttonStyle(SettingsRowButtonStyle())
    }

    private func settingsRowLabel(
        icon: String,
        title: String,
        subtitle: String,
        tint: Color,
        trailing: AnyView? = nil
    ) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(tint)
                .frame(width: 30)

            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            if let trailing { trailing }

            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white.opacity(0.3))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
    }

    /// Pastel ↔ Bright vibrancy control. Moved here from ProfileEditView.
    private var vibrancyRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "wand.and.stars")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(paletteManager.color(at: 3))
                    .frame(width: 30)

                Text("Vibrancy")
                    .font(.subheadline)
                    .fontWeight(.semibold)

                Spacer()

                Text(vibrancyLabel)
                    .font(.subheadline)
                    .fontWeight(.bold)
                    .foregroundStyle(paletteManager.selectedPalette.primary)
            }

            HStack(spacing: 12) {
                Text("Pastel")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Slider(value: $paletteManager.vibrancy, in: 0.0...1.0)
                    .tint(paletteManager.selectedPalette.primary)

                Text("Bright")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var vibrancyLabel: String {
        switch paletteManager.vibrancy {
        case ..<0.25: return "Pastel"
        case ..<0.75: return "Balanced"
        default: return "Bright"
        }
    }

    private func subscribeToCalendar() {
        guard let user = authViewModel.currentUser else { return }
        let username = user.username
        let token = user.calendarToken ?? ""
        guard let url = NetworkService.shared.calendarFeedURL(username: username, token: token) else { return }
        UIApplication.shared.open(url, options: [:], completionHandler: nil)
    }

    private func handleLogout() async {
        isLoading = true
        do {
            try await authViewModel.logout()
        } catch {
            // Error handled in view model
        }
        isLoading = false
    }
}

// MARK: - Row press style
//
// One shared press style for every row in Settings (buttons and navigation
// links alike) so they all highlight identically.
struct SettingsRowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? Color.white.opacity(0.06) : Color.clear)
            .animation(.easeInOut(duration: 0.12), value: configuration.isPressed)
    }
}

// MARK: - Import Palette View
struct ImportPaletteView: View {
    @Binding var paletteInput: String
    @Binding var importError: String?
    let onImport: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("Import a custom color palette from coolors.co or paste SCSS color variables.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Section("Palette Input") {
                    TextEditor(text: $paletteInput)
                        .frame(minHeight: 150)
                        .font(.system(.body, design: .monospaced))

                    if let error = importError {
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }

                Section("Examples") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Coolors.co URL:")
                            .font(.caption)
                            .fontWeight(.semibold)
                        Text("https://coolors.co/ff6ad5-c774e8-ad8cff-8795e8-94d0ff")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)

                        Divider()
                            .padding(.vertical, 4)

                        Text("SCSS Format:")
                            .font(.caption)
                            .fontWeight(.semibold)
                        Text("""
                        $color1: #ff6ad5ff;
                        $color2: #c774e8ff;
                        $color3: #ad8cffff;
                        $color4: #8795e8ff;
                        $color5: #94d0ffff;
                        """)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }
            }
            .navigationTitle("Import Palette")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarScrollMinimization()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Import") {
                        onImport()
                    }
                    .disabled(paletteInput.isEmpty)
                }
            }
        }
    }
}

#Preview {
    NavigationStack {
        SettingsView()
    }
    .environmentObject(AuthViewModel())
    .preferredColorScheme(.dark)
}
