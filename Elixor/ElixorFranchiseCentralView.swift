import SwiftUI

/// Franchise Central is a metadata-led destination. Franchise membership is
/// seeded from Elixor's curated catalog; title results are fetched from TMDB.
struct ElixorFranchiseCentralView: View {
    @ObservedObject private var theme = ElixorThemeManager.shared
    @State private var selected: ElixorFranchise?
    @State private var titles: [TMDBTitle] = []
    @State private var loading = false
    @State private var errorMessage: String?

    private var palette: ElixorThemePalette { theme.palette }

    var body: some View {
        ZStack {
            palette.background.ignoresSafeArea()
            if let selected {
                franchiseDetail(selected)
            } else {
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 22) {
                        VStack(alignment: .leading, spacing: 7) {
                            Text("THE UNIVERSES YOU LOVE")
                                .font(.system(size: 9, weight: .bold)).tracking(2.4)
                                .foregroundStyle(palette.accent)
                            Text("Collections")
                                .font(.system(size: 34, weight: .semibold, design: .serif))
                                .foregroundStyle(palette.primaryText)
                            Text("Explore connected movies and series, gathered into franchise hubs.")
                                .font(.system(size: 13)).foregroundStyle(palette.secondaryText)
                        }
                        if !TMDBService.shared.hasSavedAccessToken {
                            contentNotice("Connect TMDB in Settings to populate franchise titles.")
                        }
                        LazyVStack(spacing: 12) {
                            ForEach(ElixorFranchiseCatalog.featured) { franchise in
                                Button { open(franchise) } label: {
                                    HStack(spacing: 15) {
                                        ZStack {
                                            RoundedRectangle(cornerRadius: 15).fill(palette.accent.opacity(0.16))
                                            Image(systemName: icon(for: franchise.id))
                                                .font(.system(size: 25, weight: .medium))
                                                .foregroundStyle(palette.accent)
                                        }.frame(width: 64, height: 64)
                                        VStack(alignment: .leading, spacing: 5) {
                                            Text(franchise.name).font(.system(size: 17, weight: .semibold))
                                                .foregroundStyle(palette.primaryText)
                                            Text(franchise.summary).font(.system(size: 11))
                                                .foregroundStyle(palette.secondaryText).lineLimit(2)
                                            Text("EXPLORE UNIVERSE  ›")
                                                .font(.system(size: 8, weight: .bold)).tracking(1.3)
                                                .foregroundStyle(palette.accent)
                                        }
                                        Spacer(minLength: 0)
                                        Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold))
                                            .foregroundStyle(palette.secondaryText)
                                    }
                                    .padding(14)
                                    .background(palette.surface, in: RoundedRectangle(cornerRadius: 19))
                                    .overlay(RoundedRectangle(cornerRadius: 19).stroke(palette.separator, lineWidth: 1))
                                }.buttonStyle(.plain)
                            }
                        }
                    }.padding(.horizontal, 18).padding(.top, 20).padding(.bottom, 40)
                }
            }
        }
    }

    private func franchiseDetail(_ franchise: ElixorFranchise) -> some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 18) {
                Button { selected = nil; titles = []; errorMessage = nil } label: {
                    Label("All Collections", systemImage: "chevron.left")
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(palette.accent)
                }.buttonStyle(.plain)
                Text(franchise.name).font(.system(size: 32, weight: .semibold, design: .serif))
                    .foregroundStyle(palette.primaryText)
                Text(franchise.summary).font(.system(size: 13)).foregroundStyle(palette.secondaryText)
                HStack {
                    Text("FRANCHISE LIBRARY").font(.system(size: 9, weight: .bold)).tracking(1.8)
                    Spacer()
                    if loading { ProgressView().tint(palette.accent) }
                }.foregroundStyle(palette.accent)
                if let errorMessage { contentNotice(errorMessage) }
                if titles.isEmpty && !loading {
                    contentNotice(TMDBService.shared.hasSavedAccessToken
                        ? "No matching titles were returned. Try again when your TMDB connection is available."
                        : "Add your TMDB Read Access Token in Settings to load this franchise.")
                }
                LazyVStack(spacing: 10) {
                    ForEach(titles) { title in
                        HStack(spacing: 12) {
                            AsyncImage(url: title.posterURL) { image in image.resizable().scaledToFill() }
                                placeholder: { RoundedRectangle(cornerRadius: 8).fill(palette.elevatedSurface) }
                                .frame(width: 62, height: 92).clipShape(RoundedRectangle(cornerRadius: 8))
                            VStack(alignment: .leading, spacing: 5) {
                                Text(title.displayTitle).font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(palette.primaryText)
                                Text("\(title.isTV ? "TV SERIES" : "MOVIE")  ·  \(title.releaseYear)")
                                    .font(.system(size: 8, weight: .bold)).tracking(1)
                                    .foregroundStyle(palette.secondaryText)
                                if !title.rating.isEmpty {
                                    Label(title.rating, systemImage: "star.fill")
                                        .font(.system(size: 10)).foregroundStyle(palette.accent)
                                }
                                Text(title.overview ?? "").font(.system(size: 10))
                                    .foregroundStyle(palette.secondaryText).lineLimit(2)
                            }
                            Spacer(minLength: 0)
                        }.padding(10).background(palette.surface, in: RoundedRectangle(cornerRadius: 13))
                    }
                }
            }.padding(18)
        }.task(id: franchise.id) { await load(franchise) }
    }

    private func open(_ franchise: ElixorFranchise) { selected = franchise }

    @MainActor private func load(_ franchise: ElixorFranchise) async {
        guard TMDBService.shared.hasSavedAccessToken else { return }
        loading = true; errorMessage = nil
        defer { loading = false }
        do {
            var found: [TMDBTitle] = []
            for alias in franchise.searchAliases.prefix(3) {
                found.append(contentsOf: try await TMDBService.shared.searchTitles(alias))
            }
            var seen = Set<String>()
            titles = found.filter { seen.insert("\($0.mediaType):\($0.id)").inserted }
                .sorted { ($0.popularity ?? 0) > ($1.popularity ?? 0) }
        } catch { errorMessage = error.localizedDescription }
    }

    private func contentNotice(_ message: String) -> some View {
        Text(message).font(.system(size: 11)).foregroundStyle(palette.secondaryText)
            .padding(13).frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.elevatedSurface, in: RoundedRectangle(cornerRadius: 12))
    }

    private func icon(for id: String) -> String {
        switch id {
        case "marvel": return "shield.lefthalf.filled"
        case "dc": return "bolt.fill"
        case "star-wars": return "sparkles"
        case "wizarding-world": return "wand.and.stars"
        case "middle-earth": return "mountain.2.fill"
        case "jurassic": return "pawprint.fill"
        case "fast-saga": return "car.fill"
        case "transformers": return "gearshape.2.fill"
        case "mission-impossible": return "scope"
        default: return "globe.americas.fill"
        }
    }
}
