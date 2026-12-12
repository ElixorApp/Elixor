# Architecture

This document describes the current repository structure. It is intentionally a practical map of the code rather than a proposed rewrite.

## Application

The app is a SwiftUI iOS application generated from `project.yml` with XcodeGen. The app target includes the Swift sources under `Elixor/`, the app's asset inputs, and the native probe sources exposed through the MPVKit package integration.

The main areas are:

| Area | Responsibility |
| --- | --- |
| App entry and root navigation | App lifecycle, top-level navigation, and presentation of the main sections |
| Discovery and TMDB service | Movie/TV metadata, discovery feeds, title details, and collection data |
| Stream provider service | Add-on manifests, provider configuration, and source candidate parsing |
| Playback service and player view | Selecting a playable source and coordinating the MPV-based player experience |
| TorBox services and views | TorBox API operations, cached library, and connection settings |
| Downloads and library stores | Offline-download state, watch history, and personal lists |
| Subtitle and diagnostics components | Subtitle preferences, probe support, and playback troubleshooting |
| Profile manager | Active profile and profile-specific viewing state |

The table is a responsibility guide, not a claim that every area is currently isolated into a separate module. Some screens and services remain large and are candidates for incremental extraction.

## Playback path

At a high level:

1. Discovery supplies a title and its metadata.
2. The playback service requests candidates from the configured providers.
3. The selected candidate is handed to the MPV-based player.
4. The player coordinates playback state, track selection, subtitle behavior, and playback history.
5. Diagnostics record operational events used to troubleshoot failures.

Provider-specific behavior should stay in provider services. UI views should not need to understand provider response formats.

## Media runtime

The app uses a custom MPVKit/FFmpeg build assembled by GitHub Actions. The app workflow downloads the framework artifact and prepares the Swift package before generating the Xcode project.

The subtitle-probe C sources live under `Elixor/FFmpegProbe/`. The build workflow stages these sources and their required FFmpeg headers into the generated MPVKit package. This staging happens in the CI workspace; it does not require committing generated framework binaries to the repository.

## Experimental P2P subsystem

The `Elixor/ElixorP2P/` directory contains the Objective-C++ bridge to libtorrent and the Swift-facing engine contract/adapter. It is a separate subsystem from the debrid provider path.

The libtorrent workflow builds an XCFramework for iOS device and simulator architectures. The app workflow downloads and validates that artifact before linking it into the app target.

The presence of the bridge and a successful framework build does not, by itself, establish production readiness. Real-device tests are still required for metadata resolution, file selection, buffering, seeking, pause/resume, cancellation, storage cleanup, and MPV handoff.

## Build configuration

- `project.yml` is the source of truth for XcodeGen project generation.
- `codemagic.yaml` defines the Codemagic build workflow.
- `.github/workflows/` contains GitHub Actions workflows for native dependencies and the app.
- `Vendor/` is a generated/local dependency staging area and should not be committed.

When changing build configuration, keep these entry points aligned and document any intentional difference between local, GitHub Actions, and Codemagic builds.
