# Elixor

![Elixor wordmark](Elixor/174FF2A0-F62A-4E4B-B0F1-AF1B96E2D74F.png)

**A personal cinema for iOS.**

Elixor brings movie and television discovery, streaming sources, and playback controls together in a single iPhone app. The interface is built around a dark, cinematic presentation with a restrained gold accent.

> Elixor is an independently developed project. It is not affiliated with, endorsed by, or sponsored by Apple, TMDB, TorBox, or the maintainers of any third-party libraries it uses.

## What it does

- **Discover** movies and television with TMDB-powered feeds, featured collections, trending titles, and Top 10 lists.
- **Find streams** through TorBox and configured external JSON/Stremio-compatible add-ons.
- **Watch** through the MPV-based playback stack, with audio and subtitle track selection and playback preferences.
- **Keep your place** with watch history, continue-watching progress, profiles, and personal lists.
- **Manage offline items** through the downloads experience.
- **Troubleshoot** with playback diagnostics designed to help identify source, startup, and track-selection issues.

The exact sources and playback options available depend on the services and add-ons configured by the user.

## Project status

Elixor is under active development. The primary iOS app and its discovery and playback workflows are being refined ahead of a wider release.

The `feature/p2p-libtorrent` branch contains an experimental native libtorrent integration. It is not considered a production-ready playback path until the framework build, app integration, and real-device streaming tests have all passed. The existing debrid-based playback path remains separate.

## Requirements

- macOS with a supported Xcode installation
- XcodeGen
- The custom MPVKit/FFmpeg frameworks produced by the repository's build workflow
- The libtorrent XCFramework when building the P2P development branch

The project targets **iOS 16.0 and later**. See [Build and test](docs/BUILDING.md) for the repository's build process.

## Repository layout

```text
Elixor/
  ...                 SwiftUI app, services, models, and playback integration
  FFmpegProbe/        C subtitle-probe and SUP validation sources
  ElixorP2P/          Native libtorrent bridge and Swift engine (experimental)
BuildSupport/
  libtorrent/         Notes for the pinned libtorrent build
Tests/                Native SUP validator tests
.github/workflows/    Framework and app CI workflows
project.yml           XcodeGen project definition
codemagic.yaml        Codemagic build configuration
docs/                 Architecture and build notes
```

See [Architecture](docs/ARCHITECTURE.md) for the main subsystem boundaries.

## Build

The supported CI path is GitHub Actions:

1. Build the custom MPVKit/FFmpeg frameworks with **Build Custom MPVKit for iOS**.
2. On the P2P development branch, build **libtorrent for iOS**.
3. Run **Build Elixor for iOS**. The app workflow retrieves the required framework artifacts, generates the Xcode project, builds the unsigned app, and packages the IPA.

Detailed steps and local build notes are in [docs/BUILDING.md](docs/BUILDING.md).

## Configuration and credentials

Elixor may require credentials for third-party services. Supply them through the app's connection settings or the documented CI secret configuration. Do not commit API keys, access tokens, private manifests, or personal service URLs.

## Development

Please read [CONTRIBUTING.md](CONTRIBUTING.md) before changing shared playback, provider, or build code. Keep changes focused, preserve existing behavior unless a change is intentional, and validate the affected workflow before calling a change complete.

## Third-party software

Elixor relies on external projects, including MPVKit/FFmpeg and libtorrent in the experimental P2P branch. Their licenses and notices remain applicable to the components distributed with the app. Keep upstream license files with any vendored or packaged dependency; see the relevant upstream project for its current terms.

---

Elixor is a software project, not a content provider. Users are responsible for ensuring that their use of configured sources and services complies with applicable law and the terms of those services.
