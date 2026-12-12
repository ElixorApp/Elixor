<div align="center">

# Elixor

**A cinematic streaming app for iOS.**

Discover movies and series, organize a personal watchlist, and bring supported streaming sources together in one player experience.

[Latest Release](https://github.com/ElixorApp/Project000001/releases/latest) · [Report a Bug](https://github.com/ElixorApp/Project000001/issues/new?template=bug_report.yml) · [Request a Feature](https://github.com/ElixorApp/Project000001/issues/new?template=feature_request.yml)

</div>

---

## About

Elixor is an independent iOS project focused on a polished discovery and playback experience. The project brings together a cinematic interface, metadata-powered browsing, configurable stream providers, and a custom playback stack.

The repository contains the app source, build automation, and supporting native-framework work. Some integrations are actively evolving; see [project status](Documentation/ROADMAP.md) before relying on an in-progress feature.

## Highlights

- **Discovery:** browse movie and television catalogs with artwork-led collections.
- **Personal library:** keep a watchlist and track viewing activity.
- **Provider flexibility:** configure supported stream-provider manifests and services.
- **Playback:** a custom MPV-based playback stack, with audio and subtitle controls.
- **Diagnostics:** playback diagnostics to help investigate device- and stream-specific issues.
- **Native build pipeline:** automated iOS builds and separately maintained media-framework workflows.

Feature availability can vary by release, provider, device, and configuration. The release notes are the source of truth for what is included in each build.

## Get Elixor

Download the latest release from **[GitHub Releases](https://github.com/ElixorApp/Project000001/releases/latest)**.

The published package is an **unsigned IPA distributed inside a ZIP archive**. It is not an App Store release.

1. Download the release ZIP.
2. Extract the archive.
3. Install the IPA with a compatible sideloading tool.
4. Follow the installer’s instructions for your device and signing method.

Only install builds you trust. Unsigned sideloaded apps may need to be re-signed periodically, depending on the installation method.

## Development status

Elixor is actively developed. The stable release and experimental work are not always at the same feature level. In particular, native peer-to-peer playback is being developed separately and should not be considered available in a release unless its release notes explicitly say so.

See:
- [Roadmap and feature status](Documentation/ROADMAP.md)
- [Architecture overview](Documentation/ARCHITECTURE.md)
- [Build guide](Documentation/BUILDING.md)
- [Third-party dependencies](Documentation/DEPENDENCIES.md)

## Contributing

Bug reports, reproducible diagnostics, and constructive feature proposals are welcome. Please read [CONTRIBUTING.md](CONTRIBUTING.md) before opening an issue or pull request.

When reporting a playback issue, include the Elixor version, iOS version, device model, relevant playback diagnostics, and steps to reproduce. Remove API keys, account details, private URLs, and other sensitive information before sharing logs.

## Legal and responsible use

Elixor is a media player and source-integration project. Users are responsible for ensuring they have the rights and permissions to access, download, or stream any content they choose to use. Provider availability and terms are controlled by the respective third parties.

Third-party components remain subject to their own licenses. See [DEPENDENCIES.md](Documentation/DEPENDENCIES.md) and the notices distributed with those components.

## Project links

- [Releases](https://github.com/ElixorApp/Project000001/releases)
- [Issues](https://github.com/ElixorApp/Project000001/issues)
- [Source tree](https://github.com/ElixorApp/Project000001/tree/main)
