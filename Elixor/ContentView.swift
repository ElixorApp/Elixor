import SwiftUI
import PhotosUI
import UIKit

struct ContentView: View {
    @State private var selectedTab = "Home"
    @State private var tabBeforeSearch = "Home"
    @State private var isVioletRailOpen = false
    @State private var homeResetToken = 0
    @State private var discoveryIsForYou = true
    @State private var isHomeTransitioning = false
    @Namespace private var navNamespace
    @State private var showingProfileChooser = false
    @State private var showingGuideOverlay = false
    @State private var isGuideComposerFocused = false
    @State private var newProfileName = ""
    @State private var profileStatus = ""
    @State private var globalSearchText = ""
    @FocusState private var isGlobalSearchFocused: Bool
    @State private var selectedProfileForAction: UUID?
    @State private var editingProfileName = ""
    @State private var showingEditProfile = false
    @State private var showingDeleteProfileConfirmation = false
    @State private var selectedAvatarItem: PhotosPickerItem?
    @State private var selectedAvatarProfileID: UUID?
    @State private var newProfileIsKids = false
    @ObservedObject private var profiles = ProfileManager.shared
    @ObservedObject private var watchHistory = WatchHistoryStore.shared
    @ObservedObject private var myListStore = MyListStore.shared

    @ObservedObject private var theme = ElixorThemeManager.shared
    private var background: Color { theme.palette.background }
    private var surface: Color { theme.palette.surface }
    private var accent: Color { theme.palette.accent }
    private var isVioletCinema: Bool { theme.composition == .amethyst }

    private var selectedScreen: AnyView {
        switch selectedTab {
        case "Settings":
            return AnyView(settingsScreen)
        case "Library":
            return AnyView(MyListView())
        case "Movies":
            return AnyView(ElixorDiscoveryView(searchMode: false, initialFilter: "Movies", onNavigate: { selectedTab = $0 }, kidsMode: profiles.activeProfile.isKidsProfile))
        case "Shows":
            return AnyView(ElixorDiscoveryView(searchMode: false, initialFilter: "Shows", onNavigate: { selectedTab = $0 }, kidsMode: profiles.activeProfile.isKidsProfile))
        case "Anime":
            return AnyView(ElixorDiscoveryView(searchMode: false, initialFilter: "Anime", onNavigate: { selectedTab = $0 }, kidsMode: profiles.activeProfile.isKidsProfile))
        case "Collections":
            return AnyView(ElixorFranchiseCentralView())
        case "Assistant":
            return AnyView(ElixorGuideView())
        case "Profile":
            return AnyView(profileHub)
        case "Search":
            return AnyView(ElixorDiscoveryView(
                searchMode: true,
                onSearchBack: { selectedTab = tabBeforeSearch; isGlobalSearchFocused = false },
                externalSearchText: globalSearchText,
                kidsMode: profiles.activeProfile.isKidsProfile
            ))
        default:
            return AnyView(
                ElixorDiscoveryView(
                    searchMode: false,
                    homeResetToken: homeResetToken,
                    onDiscoveryFilterChange: { isForYou in
                        discoveryIsForYou = isForYou
                    },
                    onNavigate: { destination in
                        selectedTab = destination
                    },
                    kidsMode: profiles.activeProfile.isKidsProfile
                )
            )
        }
    }

    var body: some View {
        // A parent screen must never size itself from an unbounded child. The
        // Amethyst header contains flexible controls, so pin the complete app
        // composition to the actual safe-area viewport before laying out screens.
        GeometryReader { viewport in
            ZStack(alignment: .leading) {
                background.ignoresSafeArea()

                Group {
                    if isVioletCinema && selectedTab == "Home" {
                        // Amethyst Discovery scrolls behind the fixed search bar.
                        // The transparent header reveals the hero artwork beneath it.
                        ZStack(alignment: .top) {
                            selectedScreen
                                .id(selectedTab)
                                .frame(width: viewport.size.width, height: viewport.size.height, alignment: .topLeading)
                                // Let the Discovery hero's artwork and top fade
                                // continue behind the iOS status-bar safe area.
                                .ignoresSafeArea(edges: .top)
                                .frame(maxHeight: .infinity, alignment: .topLeading)
                            topBar
                                .frame(width: viewport.size.width, alignment: .leading)
                                .zIndex(2)
                        }
                    } else {
                        VStack(spacing: 0) {
                            topBar
                                .frame(width: viewport.size.width, alignment: .leading)
                            selectedScreen
                                .id(selectedTab)
                                .frame(width: viewport.size.width, alignment: .topLeading)
                                .frame(maxHeight: .infinity, alignment: .topLeading)
                            if !isVioletCinema {
                                bottomNavigation
                                    .frame(width: viewport.size.width, alignment: .leading)
                            }
                        }
                    }
                }
                .frame(width: viewport.size.width, height: viewport.size.height, alignment: .topLeading)
                .offset(x: isVioletCinema && isVioletRailOpen ? min(viewport.size.width * 0.68, 270) : 0)
                .scaleEffect(isVioletCinema && isVioletRailOpen ? 0.965 : 1, anchor: .trailing)
                // Avoid a moving drop shadow: it creates a dark vertical seam
                // where the scaled content meets the navigation rail.
                .zIndex(1)
                .animation(.spring(response: 0.38, dampingFraction: 0.88), value: isVioletRailOpen)

                if showingGuideOverlay {
                    Color.black.opacity(0.48)
                        .ignoresSafeArea()
                        .contentShape(Rectangle())
                        .onTapGesture {
                            if !isGuideComposerFocused {
                                withAnimation(.spring(response: 0.34, dampingFraction: 0.88)) {
                                    showingGuideOverlay = false
                                }
                            }
                        }
                        .zIndex(4)

                    VStack(spacing: 0) {
                        Spacer(minLength: 0)
                        ElixorGuideView(
                            compactPresentation: true,
                            onComposerFocusChange: { focused in
                                isGuideComposerFocused = focused
                            },
                            onClose: {
                                isGuideComposerFocused = false
                                withAnimation(.spring(response: 0.34, dampingFraction: 0.88)) {
                                    showingGuideOverlay = false
                                }
                            }
                        )
                        .frame(maxWidth: .infinity)
                        .frame(height: isGuideComposerFocused ? 390 : 565)
                        .background(Color.black)
                        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                    }
                    .frame(width: viewport.size.width, height: viewport.size.height)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .zIndex(5)
                }

                if isVioletCinema && isVioletRailOpen {
                    let railWidth = min(viewport.size.width * 0.68, 270)
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0),
                            .init(color: .black.opacity(0.20), location: 0.10),
                            .init(color: .black.opacity(0.48), location: 1)
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(width: max(0, viewport.size.width - railWidth))
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        withAnimation(.spring(response: 0.38, dampingFraction: 0.88)) { isVioletRailOpen = false }
                    }
                    .offset(x: railWidth)
                    .zIndex(2)

                    violetNavigationRail
                        .frame(maxHeight: .infinity, alignment: .topLeading)
                        .zIndex(3)
                        .transition(.move(edge: .leading).combined(with: .opacity))
                }
            }
            .frame(width: viewport.size.width, height: viewport.size.height, alignment: .topLeading)
        }
        // Paint the root window's bottom safe-area region with the active theme.
        // Keep this outside the clipped GeometryReader/ZStack so the background
        // reaches behind the iOS home indicator instead of exposing black.
        .background(background.ignoresSafeArea())
        .tint(accent)
        .fullScreenCover(isPresented: $showingProfileChooser) {
            profileChooser
        }
        .onChange(of: profiles.activeProfileID) { _ in
            WatchHistoryStore.shared.syncProfile()
            MyListStore.shared.syncProfile()
        }
        .onChange(of: isGlobalSearchFocused) { focused in
            guard focused else { return }
            if selectedTab != "Search" { tabBeforeSearch = selectedTab; selectedTab = "Search" }
            isVioletRailOpen = false
        }
        .onChange(of: selectedAvatarItem) { item in
            guard let item else { return }
            let profileID = selectedAvatarProfileID ?? profiles.activeProfileID
            Task {
                if let data = try? await item.loadTransferable(type: Data.self),
                   let sourceImage = UIImage(data: data) {
                    let longestSide = max(sourceImage.size.width, sourceImage.size.height)
                    let scale = min(1, 512 / max(longestSide, 1))
                    let targetSize = CGSize(
                        width: sourceImage.size.width * scale,
                        height: sourceImage.size.height * scale
                    )
                    let renderer = UIGraphicsImageRenderer(size: targetSize)
                    let thumbnail = renderer.image { _ in
                        sourceImage.draw(in: CGRect(origin: .zero, size: targetSize))
                    }
                    if let optimizedData = thumbnail.jpegData(compressionQuality: 0.82) {
                        profiles.updateAvatar(optimizedData, for: profileID)
                    }
                }
                selectedAvatarItem = nil
                selectedAvatarProfileID = nil
            }
        }
        .alert("Edit profile name", isPresented: $showingEditProfile) {
            TextField("Profile name", text: $editingProfileName)
            Button("Save") {
                if let id = selectedProfileForAction,
                   !profiles.renameProfile(id, to: editingProfileName) {
                    profileStatus = "Choose a unique name with 1–24 characters."
                }
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("Choose a name up to 24 characters. Names must be unique.")
        }
        .alert("Delete this profile?", isPresented: $showingDeleteProfileConfirmation) {
            Button("Delete", role: .destructive) {
                if let id = selectedProfileForAction {
                    _ = profiles.deleteProfile(id)
                }
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("This removes the profile and its saved TorBox key from this device. Your other profiles will stay untouched.")
        }
        .preferredColorScheme(theme.palette.preferredColorScheme)
    }

    private var topBar: some View {
        Group {
            if isVioletCinema {
                HStack(spacing: 7) {
                    Button {
                        withAnimation(.spring(response: 0.38, dampingFraction: 0.88)) { isVioletRailOpen.toggle() }
                    } label: {
                        Image(systemName: "rectangle.split.3x1").font(.system(size: 16, weight: .medium))
                            .foregroundStyle(theme.palette.primaryText).frame(width: 36, height: 36)
                            .background(theme.palette.surface, in: Circle())
                            .overlay(Circle().stroke(theme.palette.separator, lineWidth: 1))
                    }.buttonStyle(.plain).accessibilityLabel("Open navigation menu")
                    Button {
                        isVioletRailOpen = false; showingGuideOverlay = true
                    } label: {
                        Image(systemName: "sparkles").font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(theme.palette.accent).frame(width: 36, height: 36)
                            .background(theme.palette.elevatedSurface, in: Circle())
                            .overlay(Circle().stroke(theme.palette.accent.opacity(0.30), lineWidth: 1))
                    }.buttonStyle(.plain).accessibilityLabel("Open Elixor Assistant")
                    HStack(spacing: 7) {
                        Image(systemName: "magnifyingglass").font(.system(size: 13, weight: .medium))
                            .foregroundStyle(theme.palette.secondaryText)
                        TextField("Search movies, shows...", text: $globalSearchText)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(theme.palette.primaryText)
                            .tint(theme.palette.accent)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .submitLabel(.search)
                            .focused($isGlobalSearchFocused)
                        if !globalSearchText.isEmpty {
                            Button { globalSearchText = "" } label: {
                                Image(systemName: "xmark.circle.fill").foregroundStyle(theme.palette.secondaryText)
                            }.buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 11)
                    .frame(height: 36)
                    // Solid deep-amethyst search surface, not a translucent overlay.
                    .background(theme.palette.elevatedSurface, in: Capsule())
                    .overlay(Capsule().stroke(theme.palette.accent.opacity(0.24), lineWidth: 1))
                    .frame(maxWidth: .infinity)
                    Menu {
                        Section("Switch profile") {
                            ForEach(profiles.profiles) { profile in
                                Button { profiles.selectProfile(profile.id); selectedTab = "Home" } label: {
                                    if profile.id == profiles.activeProfileID { Label(profile.name, systemImage: "checkmark") }
                                    else { Text(profile.name) }
                                }
                            }
                        }
                        Divider()
                        Button { withAnimation { selectedTab = "Profile"; isVioletRailOpen = false } } label: {
                            Label("Manage profiles", systemImage: "person.crop.circle")
                        }
                    } label: { profileAvatar(for: profiles.activeProfile, size: 30).frame(width: 34, height: 34) }
                    .accessibilityLabel("Switch profile")
                    Button { withAnimation { selectedTab = "Settings"; isVioletRailOpen = false } } label: {
                        Image(systemName: "gearshape").font(.system(size: 16, weight: .medium))
                            .foregroundStyle(theme.palette.secondaryText).frame(width: 32, height: 36)
                    }.buttonStyle(.plain).accessibilityLabel("Settings")
                }
                .padding(.horizontal, 12).padding(.top, 7).padding(.bottom, 9)
                .background(alignment: .top) {
                    if isVioletCinema && selectedTab == "Home" {
                        // Fixed black-to-clear scrim: the top remains black while
                        // Discovery artwork scrolls naturally underneath it.
                        LinearGradient(
                            stops: [
                                .init(color: .black, location: 0),
                                .init(color: .black, location: 0.28),
                                .init(color: .black.opacity(0.94), location: 0.48),
                                .init(color: .black.opacity(0.72), location: 0.70),
                                .init(color: .black.opacity(0.30), location: 0.90),
                                .init(color: .clear, location: 1)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .frame(height: 210)
                        .offset(y: -60)
                        .ignoresSafeArea(edges: .top)
                        .allowsHitTesting(false)
                    } else {
                        background
                    }
                }
            } else {
                HStack(spacing: 10) {
                    Image("ElixorWordmark").resizable().scaledToFit()
                        .frame(maxWidth: 205, maxHeight: 48, alignment: .leading)
                        .accessibilityLabel("Elixor — Your Personal Cinema")
                    Spacer(minLength: 8)
                    Menu {
                        Section("Switch profile") {
                            ForEach(profiles.profiles) { profile in
                                Button { profiles.selectProfile(profile.id); selectedTab = "Home" } label: {
                                    if profile.id == profiles.activeProfileID { Label(profile.name, systemImage: "checkmark") }
                                    else { Text(profile.name) }
                                }
                            }
                        }
                        Divider()
                        Button { withAnimation { selectedTab = "Profile" } } label: { Label("Manage profiles", systemImage: "person.crop.circle") }
                    } label: {
                        HStack(spacing: 7) {
                            profileAvatar(for: profiles.activeProfile, size: 30)
                            Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(.white.opacity(0.65))
                        }.padding(.horizontal, 6).padding(.vertical, 5).background(surface).clipShape(Capsule())
                    }
                    Button { showingGuideOverlay = true } label: {
                        Image(systemName: "sparkles").font(.system(size: 17, weight: .medium))
                            .foregroundStyle(accent).frame(width: 37, height: 37).background(surface, in: Circle())
                    }.buttonStyle(.plain)
                    Button { withAnimation { selectedTab = "Settings" } } label: {
                        Image(systemName: "gearshape").font(.system(size: 18, weight: .medium))
                            .foregroundStyle(.white.opacity(0.88)).frame(width: 37, height: 37).background(surface).clipShape(Circle())
                    }.buttonStyle(.plain)
                }.padding(.horizontal, 18).padding(.top, 8).padding(.bottom, 12).background(background)
            }
        }
        // Do not clip the Amethyst toolbar to its own safe-area height.
        // Its fixed top gradient intentionally extends above the toolbar and
        // behind the status bar; clipping here creates the visible horizontal
        // seam and exposes the scrolling hero through the status-bar region.
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var violetNavigationRail: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 5) {
                    if let logoPath = Bundle.main.path(forResource: "ElixorAmethystLogo", ofType: "jpg"),
                       let logoImage = UIImage(contentsOfFile: logoPath) {
                        Image(uiImage: logoImage)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 54, height: 54)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .accessibilityLabel("Elixor Amethyst app icon")
                    } else {
                        Image(systemName: "sparkles")
                            .font(.system(size: 25, weight: .medium))
                            .foregroundStyle(theme.palette.accent)
                            .frame(width: 54, height: 54)
                            .background(theme.palette.elevatedSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    Text("ELIXOR").font(.system(size: 11, weight: .bold)).tracking(2.4).foregroundStyle(theme.palette.primaryText)
                    Text("AMETHYST").font(.system(size: 7, weight: .bold)).tracking(1.1).foregroundStyle(theme.palette.accent)
                }
                Spacer()
                Button {
                    withAnimation(.spring(response: 0.38, dampingFraction: 0.88)) { isVioletRailOpen = false }
                } label: {
                    Image(systemName: "xmark").font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(theme.palette.secondaryText)
                        .frame(width: 34, height: 34)
                        .background(theme.palette.elevatedSurface, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close navigation")
            }
            .padding(.top, 58).padding(.bottom, 32).padding(.horizontal, 20)

            railItem("Home", icon: "house")
            // Movies, TV Shows, and Categories live in Discovery beneath the hero.
            railItem("Collections", icon: "square.stack.3d.up")
            railItem("Assistant", icon: "sparkles")
            railItem("Library", icon: "books.vertical")
            railItem("Profile", icon: "person.crop.circle")
            railItem("Settings", icon: "gearshape")
            Spacer()
        }
        .frame(width: min(UIScreen.main.bounds.width * 0.68, 270), alignment: .leading)
        .frame(maxHeight: .infinity)
        .background(theme.palette.surface.ignoresSafeArea())
        // Keep the rail edge clean; the content/dimming gradient handles separation.
    }

    private func railItem(_ title: String, icon: String, destination: String? = nil) -> some View {
        let target = destination ?? title
        let active = selectedTab == target
        return Button {
            withAnimation(.spring(response: 0.38, dampingFraction: 0.88)) {
                if target == "Home" {
                    homeResetToken &+= 1
                    discoveryIsForYou = true
                }
                selectedTab = target
                isVioletRailOpen = false
            }
        } label: {
            HStack(spacing: 13) {
                Image(systemName: icon).font(.system(size: 18, weight: .medium)).frame(width: 24)
                Text(title).font(.system(size: 14, weight: active ? .semibold : .regular))
                Spacer(minLength: 0)
            }.foregroundStyle(active ? theme.palette.primaryText : theme.palette.secondaryText).padding(.horizontal, 15).frame(height: 48)
                .background { if active { RoundedRectangle(cornerRadius: 13).fill(theme.palette.accent.opacity(0.17)).overlay(RoundedRectangle(cornerRadius: 13).stroke(theme.palette.accent.opacity(0.5), lineWidth: 1)) } }
        }.buttonStyle(.plain).padding(.horizontal, 10).padding(.bottom, 7)
    }

    private var settingsScreen: some View {
        TorBoxSettingsView()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var profileHub: some View {
        Group {
            if isVioletCinema { violetProfileHub } else { originalProfileHub }
        }
    }

    private var violetProfileHub: some View {
        let active = profiles.activeProfile
        return ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 25) {
                Text("Profiles")
                    .font(.system(size: 34, weight: .medium, design: .serif))
                    .foregroundStyle(theme.palette.primaryText)

                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 16) {
                        PhotosPicker(selection: $selectedAvatarItem, matching: .images, photoLibrary: .shared()) {
                            profileAvatar(for: active, size: 88)
                                .overlay(alignment: .bottomTrailing) {
                                    Image(systemName: "camera.fill")
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundStyle(theme.palette.background)
                                        .frame(width: 27, height: 27)
                                        .background(accent, in: Circle())
                                        .overlay(Circle().stroke(theme.palette.surface, lineWidth: 2))
                                }
                        }
                        .simultaneousGesture(TapGesture().onEnded { selectedAvatarProfileID = active.id })
                        .accessibilityLabel("Edit profile photo")
                        VStack(alignment: .leading, spacing: 7) {
                            Text(active.isKidsProfile ? "KIDS PROFILE" : "CURRENT PROFILE")
                                .font(.system(size: 9, weight: .bold)).tracking(1.7).foregroundStyle(accent)
                            Text(active.name)
                                .font(.system(size: 25, weight: .medium, design: .serif))
                                .foregroundStyle(theme.palette.primaryText)
                            Text(active.isKidsProfile ? "Kids experience · PG and below" : "Personal viewing profile")
                                .font(.system(size: 11)).foregroundStyle(theme.palette.secondaryText)
                        }
                        Spacer(minLength: 0)
                    }
                    HStack {
                        Label("Edit photo", systemImage: "camera")
                        Spacer()
                        if active.isKidsProfile {
                            Label("Kids Mode", systemImage: "figure.child").foregroundStyle(accent)
                        }
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(theme.palette.secondaryText)
                }
                .padding(19)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(theme.palette.surface, in: RoundedRectangle(cornerRadius: 23, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 23).stroke(theme.palette.separator, lineWidth: 1))

                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text("Household Profiles")
                            .font(.system(size: 20, weight: .medium, design: .serif))
                            .foregroundStyle(theme.palette.primaryText)
                        Spacer()
                        Text("\(profiles.profiles.count) PROFILES")
                            .font(.system(size: 8, weight: .bold)).tracking(1.2)
                            .foregroundStyle(theme.palette.secondaryText)
                    }
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                        ForEach(profiles.profiles) { profile in
                            VStack(spacing: 9) {
                                HStack {
                                    Spacer()
                                    Menu {
                                        Button {
                                            selectedProfileForAction = profile.id
                                            editingProfileName = profile.name
                                            showingEditProfile = true
                                        } label: { Label("Rename", systemImage: "pencil") }
                                        Button {
                                            profiles.setKidsMode(!profile.isKidsProfile, for: profile.id)
                                        } label: {
                                            Label(profile.isKidsProfile ? "Turn off Kids Mode" : "Make Kids Profile", systemImage: "figure.child")
                                        }
                                        Button(role: .destructive) {
                                            selectedProfileForAction = profile.id
                                            showingDeleteProfileConfirmation = true
                                        } label: { Label("Delete Profile", systemImage: "trash") }
                                            .disabled(profiles.profiles.count <= 1)
                                    } label: {
                                        Image(systemName: "ellipsis")
                                            .font(.system(size: 14, weight: .semibold))
                                            .foregroundStyle(theme.palette.secondaryText)
                                            .frame(width: 30, height: 24)
                                    }
                                }
                                Button {
                                    profiles.selectProfile(profile.id)
                                    selectedTab = "Home"
                                } label: {
                                    VStack(spacing: 9) {
                                        profileAvatar(for: profile, size: 76)
                                            .overlay(alignment: .bottomTrailing) {
                                                if profile.id == profiles.activeProfileID {
                                                    Image(systemName: "checkmark.circle.fill")
                                                        .font(.system(size: 19)).foregroundStyle(accent)
                                                        .background(theme.palette.surface, in: Circle())
                                                }
                                            }
                                        Text(profile.name)
                                            .font(.system(size: 15, weight: .medium, design: .serif))
                                            .foregroundStyle(theme.palette.primaryText).lineLimit(1)
                                        Text(profile.isKidsProfile ? "KIDS PROFILE" : (profile.id == profiles.activeProfileID ? "ACTIVE" : "SWITCH"))
                                            .font(.system(size: 8, weight: .bold)).tracking(1.2)
                                            .foregroundStyle(profile.isKidsProfile ? accent : theme.palette.secondaryText)
                                    }
                                    .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(13)
                            .background(theme.palette.surface, in: RoundedRectangle(cornerRadius: 19, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 19).stroke(
                                profile.id == profiles.activeProfileID ? accent.opacity(0.65) : theme.palette.separator, lineWidth: 1
                            ))
                        }
                        Button { showingProfileChooser = true } label: {
                            VStack(spacing: 11) {
                                Image(systemName: "plus")
                                    .font(.system(size: 22, weight: .medium)).foregroundStyle(accent)
                                    .frame(width: 76, height: 76)
                                    .background(theme.palette.elevatedSurface, in: Circle())
                                    .overlay(Circle().strokeBorder(theme.palette.separator, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                                Text("Add Profile")
                                    .font(.system(size: 15, weight: .medium, design: .serif))
                                    .foregroundStyle(theme.palette.primaryText)
                                Text("NEW MEMBER")
                                    .font(.system(size: 8, weight: .bold)).tracking(1.2)
                                    .foregroundStyle(theme.palette.secondaryText)
                            }
                            .frame(maxWidth: .infinity).frame(minHeight: 164)
                            .background(theme.palette.elevatedSurface.opacity(0.55), in: RoundedRectangle(cornerRadius: 19))
                            .overlay(RoundedRectangle(cornerRadius: 19).strokeBorder(theme.palette.separator, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 20).padding(.top, 22).padding(.bottom, 35)
        }
        .background(background)
    }

    private var originalProfileHub: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 23) {
                pageHeading("Your Cinema", subtitle: "Your profiles, your taste, your personal cinema.")

                VStack(alignment: .leading, spacing: 15) {
                    HStack(spacing: 14) {
                        PhotosPicker(selection: $selectedAvatarItem, matching: .images, photoLibrary: .shared()) {
                            profileAvatar(for: profiles.activeProfile, size: 62)
                                .overlay(alignment: .bottomTrailing) {
                                    Image(systemName: "camera.fill")
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundStyle(.black)
                                        .frame(width: 23, height: 23)
                                        .background(accent, in: Circle())
                                        .overlay(Circle().stroke(background, lineWidth: 2))
                                }
                        }
                        .accessibilityLabel("Change profile picture")
                        VStack(alignment: .leading, spacing: 4) {
                            Text("CURRENT PROFILE")
                                .font(.system(size: 9, weight: .bold))
                                .tracking(1.8)
                                .foregroundStyle(accent)
                            Text(profiles.activeProfile.name)
                                .font(.system(size: 21, weight: .bold))
                                .foregroundStyle(.white)
                        }
                        Spacer()
                        Image(systemName: "checkmark.seal.fill")
                            .font(.system(size: 20))
                            .foregroundStyle(accent)
                    }

                    Button {
                        showingProfileChooser = true
                    } label: {
                        HStack {
                            Image(systemName: "person.2.fill")
                            Text("Switch profile")
                            Spacer()
                            Image(systemName: "arrow.right")
                        }
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(15)
                        .background(accent.opacity(0.22))
                        .clipShape(RoundedRectangle(cornerRadius: 13))
                    }
                    .buttonStyle(.plain)
                }
                .padding(17)
                .background(
                    LinearGradient(
                        colors: isVioletCinema
                            ? [theme.palette.elevatedSurface, theme.palette.surface, background]
                            : [Color(red: 0.20, green: 0.16, blue: 0.10), Color(red: 0.075, green: 0.086, blue: 0.125), background],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(RoundedRectangle(cornerRadius: 20).stroke(accent.opacity(0.18), lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 20))

                HStack(spacing: 10) {
                    profileStat(value: "\(watchHistory.recentlyWatched.count)", label: "WATCHED", icon: "play.rectangle")
                    profileStat(value: "\(watchHistory.continueWatching.count)", label: "IN PROGRESS", icon: "clock")
                    profileStat(value: "\(myListStore.titles.count)", label: "SAVED", icon: "bookmark")
                }

                VStack(alignment: .leading, spacing: 13) {
                    sectionHeading("YOUR PROFILES")
                    Text("Use the ••• menu on any profile to edit its name or delete it.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                        ForEach(profiles.profiles) { profile in
                            HStack(spacing: 7) {
                                Button {
                                    profiles.selectProfile(profile.id)
                                    selectedTab = "Home"
                                } label: {
                                    HStack(spacing: 10) {
                                        profileAvatar(for: profile, size: 42)
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(profile.name)
                                                .font(.system(size: 13, weight: .semibold))
                                                .foregroundStyle(.white)
                                                .lineLimit(1)
                                            Text(profile.id == profiles.activeProfileID ? "Active" : "Profile")
                                                .font(.system(size: 10))
                                                .foregroundStyle(profile.id == profiles.activeProfileID ? accent : .secondary)
                                        }
                                        Spacer(minLength: 0)
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)

                                Menu {
                                    Button {
                                        selectedProfileForAction = profile.id
                                        editingProfileName = profile.name
                                        showingEditProfile = true
                                    } label: {
                                        Label("Edit name", systemImage: "pencil")
                                    }
                                    Button(role: .destructive) {
                                        selectedProfileForAction = profile.id
                                        showingDeleteProfileConfirmation = true
                                    } label: {
                                        Label("Delete profile", systemImage: "trash")
                                    }
                                    .disabled(profiles.profiles.count <= 1)
                                } label: {
                                    Image(systemName: "ellipsis")
                                        .font(.system(size: 15, weight: .bold))
                                        .foregroundStyle(.white.opacity(0.75))
                                        .frame(width: 30, height: 42)
                                        .contentShape(Rectangle())
                                }
                                .accessibilityLabel("Manage \(profile.name)")
                            }
                            .padding(11)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(surface)
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                            .overlay {
                                RoundedRectangle(cornerRadius: 14)
                                    .stroke(profile.id == profiles.activeProfileID ? accent.opacity(0.65) : .clear, lineWidth: 1)
                            }
                        }
                    }
                    Button {
                        showingProfileChooser = true
                    } label: {
                        Label("Add another profile", systemImage: "plus.circle")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(accent)
                            .padding(.top, 3)
                    }
                    .buttonStyle(.plain)
                }


            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 35)
        }
    }

    private func profileStat(value: String, label: String, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(theme.palette.accent)
            Text(value)
                .font(.system(size: 20, weight: .medium, design: .serif))
                .foregroundStyle(theme.palette.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .contentTransition(.numericText())
            Text(label)
                .font(.system(size: 7, weight: .bold))
                .tracking(0.9)
                .foregroundStyle(theme.palette.secondaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, minHeight: 72, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 11)
        .background(theme.palette.surface)
        .clipShape(RoundedRectangle(cornerRadius: 13))
        .overlay(RoundedRectangle(cornerRadius: 13).stroke(theme.palette.separator, lineWidth: 1))
    }

    private var profileChooser: some View {
        NavigationStack {
            ZStack {
                background.ignoresSafeArea()
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 22) {
                        VStack(spacing: 8) {
                            Text("Who's watching?")
                                .font(.system(size: 27, weight: .bold))
                                .foregroundStyle(.white)
                            Text("Choose a profile to make Elixor yours.")
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.top, 25)

                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 20) {
                            ForEach(profiles.profiles) { profile in
                                Button {
                                    profiles.selectProfile(profile.id)
                                    showingProfileChooser = false
                                    selectedTab = "Home"
                                } label: {
                                    VStack(spacing: 10) {
                                        profileAvatar(for: profile, size: 82)
                                            .overlay(alignment: .bottomTrailing) {
                                                if profile.id == profiles.activeProfileID {
                                                    Image(systemName: "checkmark.circle.fill")
                                                        .font(.system(size: 21))
                                                        .foregroundStyle(accent)
                                                        .background(background, in: Circle())
                                                }
                                            }
                                        Text(profile.name)
                                            .font(.system(size: 14, weight: .semibold))
                                            .foregroundStyle(.white)
                                            .lineLimit(1)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 13)
                                    .background(Color.white.opacity(0.035))
                                    .clipShape(RoundedRectangle(cornerRadius: 17))
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        VStack(alignment: .leading, spacing: 11) {
                            Text("CREATE A PROFILE")
                                .font(.system(size: 10, weight: .bold))
                                .tracking(1.6)
                                .foregroundStyle(accent)
                            Toggle(isOn: $newProfileIsKids) {
                                Label("Kids profile", systemImage: "figure.child")
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(theme.palette.primaryText)
                            }
                            .tint(accent)
                            HStack(spacing: 10) {
                                TextField("Profile name", text: $newProfileName)
                                    .textInputAutocapitalization(.words)
                                    .autocorrectionDisabled()
                                    .padding(14)
                                    .background(surface)
                                    .clipShape(RoundedRectangle(cornerRadius: 12))
                                Button {
                                    if profiles.createProfile(named: newProfileName, isKidsProfile: newProfileIsKids) {
                                        newProfileName = ""
                                        newProfileIsKids = false
                                        profileStatus = ""
                                        showingProfileChooser = false
                                        selectedTab = "Home"
                                    } else {
                                        profileStatus = "Enter a unique profile name."
                                    }
                                } label: {
                                    Image(systemName: "plus")
                                        .font(.system(size: 17, weight: .bold))
                                        .foregroundStyle(.white)
                                        .frame(width: 48, height: 48)
                                        .background(accent)
                                        .clipShape(RoundedRectangle(cornerRadius: 12))
                                }
                                .buttonStyle(.plain)
                            }
                            if !profileStatus.isEmpty {
                                Text(profileStatus).font(.system(size: 12)).foregroundStyle(.orange)
                            }
                        }
                        .padding(.top, 12)
                    }
                    .padding(22)
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { showingProfileChooser = false }
                        .foregroundStyle(accent)
                }
            }
            .toolbarBackground(background, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
        }
        .preferredColorScheme(.dark)
    }

    private var bottomNavigation: some View {
        HStack(spacing: isVioletCinema ? 2 : 5) {
            navigationItem("Home", icon: "house.fill")
            navigationItem("Search", icon: "magnifyingglass")
            navigationItem("Library", icon: "rectangle.stack.fill")
            navigationItem("Profile", icon: "person.crop.circle")
        }
        .padding(.horizontal, isVioletCinema ? 15 : 9)
        .padding(.vertical, isVioletCinema ? 7 : 8)
        .background {
            if isVioletCinema {
                RoundedRectangle(cornerRadius: 21, style: .continuous)
                    .fill(theme.palette.surface.opacity(0.97))
                    .overlay {
                        RoundedRectangle(cornerRadius: 21, style: .continuous)
                            .strokeBorder(theme.palette.separator, lineWidth: 1)
                    }
                    .shadow(color: .black.opacity(0.34), radius: 18, x: 0, y: 7)
            } else {
                Capsule().fill(.ultraThinMaterial)
                    .overlay(Capsule().fill(LinearGradient(colors: [Color(red: 0.10, green: 0.11, blue: 0.15).opacity(0.97), Color(red: 0.035, green: 0.044, blue: 0.070).opacity(0.98)], startPoint: .top, endPoint: .bottom)))
                    .overlay(Capsule().strokeBorder(LinearGradient(colors: [Color.white.opacity(0.22), Color.white.opacity(0.045)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1))
                    .shadow(color: .black.opacity(0.42), radius: 18, x: 0, y: 8)
            }
        }
        .padding(.horizontal, isVioletCinema ? 20 : 16)
        .padding(.top, 8)
        .padding(.bottom, 5)
        .background {
            LinearGradient(colors: [background.opacity(0), background.opacity(0.92), background], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea(edges: .bottom)
        }
    }

    private func navigationItem(_ title: String, icon: String) -> some View {
        let isSelected = selectedTab == title
        return Button {
            guard !isHomeTransitioning else { return }

            if title == "Home" {
                guard selectedTab != "Home" || !discoveryIsForYou else { return }
                isHomeTransitioning = true
                if selectedTab != "Home" {
                    withAnimation(.easeInOut(duration: 0.22)) { selectedTab = "Home" }
                }
                homeResetToken &+= 1
                discoveryIsForYou = true
                Task { @MainActor in
                    do { try await Task.sleep(nanoseconds: 380_000_000) }
                    catch { return }
                    isHomeTransitioning = false
                }
            } else {
                guard selectedTab != title else { return }
                withAnimation(.easeInOut(duration: 0.22)) { selectedTab = title }
            }
        } label: {
            Group {
                if isVioletCinema {
                    VStack(spacing: 5) {
                        Image(systemName: icon)
                            .font(.system(size: 17, weight: isSelected ? .semibold : .regular))
                            .frame(height: 21)
                        Text(title.uppercased())
                            .font(.system(size: 8, weight: isSelected ? .bold : .medium))
                            .tracking(1.05)
                    }
                    .foregroundStyle(isSelected ? theme.palette.primaryText : theme.palette.secondaryText.opacity(0.78))
                    .frame(maxWidth: .infinity)
                    .frame(height: 53)
                    .background(alignment: .bottom) {
                        if isSelected {
                            Capsule()
                                .fill(theme.palette.accent)
                                .frame(width: 19, height: 2)
                                .padding(.bottom, 1)
                        }
                    }
                    .contentShape(Rectangle())
                } else {
                    ZStack {
                        if isSelected {
                            Capsule()
                                .fill(.ultraThinMaterial)
                                .overlay {
                                    Capsule().fill(LinearGradient(colors: [Color(red: 1.0, green: 0.91, blue: 0.70).opacity(0.40), accent.opacity(0.20), Color.white.opacity(0.035)], startPoint: .topLeading, endPoint: .bottomTrailing))
                                }
                                .overlay {
                                    Capsule().strokeBorder(LinearGradient(colors: [Color.white.opacity(0.78), accent.opacity(0.55), Color.white.opacity(0.12)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
                                }
                                .shadow(color: accent.opacity(0.20), radius: 8, x: 0, y: 2)
                                .frame(width: 112, height: 52)
                                .matchedGeometryEffect(id: "bottom-active-pill", in: navNamespace)
                        }
                        VStack(spacing: 4) {
                            Image(systemName: icon)
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(isSelected ? Color.white : Color.white.opacity(0.50))
                                .frame(height: 30)
                            Text(title)
                                .font(.system(size: 9, weight: isSelected ? .bold : .medium))
                                .foregroundStyle(isSelected ? accent : Color.white.opacity(0.48))
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .contentShape(Rectangle())
                }
            }
        }
        .buttonStyle(.plain)
    }

    private func profileAvatar(for profile: ElixorProfile, size: CGFloat) -> some View {
        Group {
            if let data = profile.avatarData, let image = UIImage(data: data) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size, height: size)
                    .clipped()
            } else {
                ZStack {
                    Circle()
                        .fill(LinearGradient(
                            colors: isVioletCinema
                                ? [theme.palette.accent, theme.palette.secondaryAccent]
                                : [accent, Color(red: 0.30, green: 0.22, blue: 0.12)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ))
                    Text(String(profile.name.prefix(1)).uppercased())
                        .font(.system(size: size * 0.48, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
    }

    private func pageHeading(_ title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("ELIXOR · PERSONAL CINEMA")
                .font(.system(size: 9, weight: .bold))
                .tracking(2.2)
                .foregroundStyle(accent)
            Text(title)
                .font(.system(size: 31, weight: .medium, design: .serif))
                .foregroundStyle(Color(red: 0.97, green: 0.96, blue: 0.93))
            Text(subtitle)
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.52))
        }
        .padding(.bottom, 5)
    }

    private func sectionHeading(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 10, weight: .bold))
            .tracking(1.7)
            .foregroundStyle(.white.opacity(0.6))
    }

    private func profileMenuRow(
        _ title: String,
        subtitle: String,
        icon: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 13) {
                Image(systemName: icon)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(accent)
                    .frame(width: 30)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                    Text(subtitle).font(.system(size: 11)).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
            }
            .padding(.vertical, 15)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}


/// Keeps the Assistant surface opaque and edge-to-edge instead of allowing
/// Discovery shelves to show through the native sheet's side gutters.
private struct GuideSheetEdgeToEdgeStyle: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 16.4, *) {
            content
                .presentationBackground(Color.black.opacity(0.98))
                .presentationCornerRadius(24)
                .presentationContentInteraction(.scrolls)
        } else {
            content
        }
    }
}
