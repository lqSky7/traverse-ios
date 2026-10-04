import SwiftUI
import Glur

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
    @State private var showingFreezeShop = false
    @State private var showingShaderDemos = false
    @State private var showingNotificationSettings = false
    @State private var showingActiveSessions = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    // User Profile Section with Blurred Background
                    if let user = authViewModel.currentUser {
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
                                // User Info - Left + Top aligned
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
                        .padding(.horizontal)
                    }
                    
                    // Bento Settings Grid
                    BentoSettingsGrid(
                        paletteManager: paletteManager,
                        showingEditProfile: $showingEditProfile,
                        showingChangePassword: $showingChangePassword,
                        showingDeleteAccount: $showingDeleteAccount,
                        showingLogoutConfirmation: $showingLogoutConfirmation,
                        showingImportPalette: $showingImportPalette,
                        showingDreamPicker: $showingDreamPicker,
                        showingFreezeShop: $showingFreezeShop,
                        showingShaderDemos: $showingShaderDemos,
                        showingNotificationSettings: $showingNotificationSettings,
                        showingActiveSessions: $showingActiveSessions
                    )
                }
                .padding(.vertical)
            }
            .navigationTitle("User")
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
            .sheet(isPresented: $showingFreezeShop) {
                FreezeShopSheet()
                    .environmentObject(authViewModel)
                    .presentationDetents([.large])
            }
            .sheet(isPresented: $showingShaderDemos) {
                ShaderDemosView()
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
