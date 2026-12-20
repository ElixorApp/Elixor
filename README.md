<div align="center">

# ELIXOR

### Your next favorite starts here.

**A cinematic media discovery and playback experience for iPhone.**

Discover films and series, explore curated collections, keep your viewing life organized, and bring supported playback sources into one focused experience.

[**Download Elixor**](https://github.com/ElixorApp/Elixor/releases/latest) · [Releases](https://github.com/ElixorApp/Elixor/releases) · [Report an issue](https://github.com/ElixorApp/Elixor/issues/new/choose)

</div>

---

## The idea

Elixor is an independent iOS project built around a simple idea: finding something worth watching should feel just as good as watching it.

The app combines a cinematic discovery interface with a personal library and a configurable playback experience. It is designed as a cohesive product—not just a list of links or a video-player wrapper.

## What you can do

### Discover

- Browse separate movie and television experiences.
- Explore featured collections, trending titles, and Top 10 rankings.
- Find titles through artwork-led discovery and genre exploration.
- View title information, cast and crew, trailers, and related recommendations.
- Get recommendations informed by viewing activity.

### Keep your library

- Continue watching from where you left off.
- Review watch history and manage viewing activity.
- Create personal lists and organize titles.
- Use profiles to keep viewing spaces separate.

### Make playback yours

- Connect supported services and configure external JSON source manifests.
- Choose from available playback sources.
- Use the MPV-based playback stack with in-player audio and subtitle controls.
- Adjust subtitle appearance, position, and synchronization.
- Access playback diagnostics when something does not behave as expected.

> Availability depends on the app release, configured providers, media format, and device. Experimental features are identified separately and are not implied to be part of the current public release.

## The interface

Elixor uses a dark, cinematic visual language with warm gold accents, artwork-forward layouts, and compact navigation. Discovery, the personal library, profiles, settings, and title details are designed to feel like parts of the same product.

## Download and install

Elixor is distributed through GitHub Releases as an **unsigned IPA inside a ZIP archive**. It is not an App Store release.

1. Open [the latest release](https://github.com/ElixorApp/Elixor/releases/latest).
2. Download the release ZIP.
3. Extract the archive to access the IPA.
4. Install the IPA using a compatible sideloading tool and follow that tool's signing instructions.

Unsigned distribution requires a compatible installation method. Signing requirements, expiration, and installation steps depend on the tool and account used. Only install software from sources you trust.

## Project status

Elixor is actively developed. The public release, the main development branch, and experimental native-framework work may not contain the same features.

Current engineering priorities include:

- Maintaining and validating the custom MPVKit / FFmpeg playback stack.
- Improving source discovery and playback reliability.
- Keeping diagnostics useful while protecting credentials and private URLs.
- Developing a native libtorrent integration behind a separate P2P engine boundary.
- Validating device and platform behavior before making compatibility claims.

**Peer-to-peer playback is included as an experimental capability in v1.1.** Availability and reliability depend on the bundled native framework, device, network, and source. Treat it as experimental rather than a guaranteed playback path.

For the current engineering direction, see the [roadmap](Documentation/ROADMAP.md).

## How the project is put together

The app separates the main responsibilities so that discovery, provider integrations, playback, and user state do not become one tangled subsystem.

| Area | Responsibility |
| --- | --- |
| Discovery and metadata | Presents movie and television catalog information from external metadata services. |
| Provider integration | Resolves configured provider results and supported source manifests. |
| Playback | Coordinates source selection and the MPV-based playback stack. |
| Persistence | Keeps library and viewing state separate from transient playback state. |
| Diagnostics | Helps make playback issues reproducible without exposing credentials. |
| Native media builds | Maintains the custom media frameworks and their build workflows. |

External provider responses, manifests, URLs, and identifiers are untrusted input and must be validated before use. See the [architecture notes](Documentation/ARCHITECTURE.md) for the current design boundaries.

## Building from source

The project uses XcodeGen and a workflow-managed native media stack. A local build requires macOS, a compatible Xcode installation, the iOS SDK, XcodeGen, Git, and any build artifacts or secrets required by the selected branch.

```sh
git clone https://github.com/ElixorApp/Elixor.git
cd Elixor
xcodegen generate
```

Open the generated `Elixor.xcodeproj` in Xcode, or build the Elixor scheme with `xcodebuild`.

Build configuration and unsigned IPA packaging details are documented in [Building Elixor](Documentation/BUILDING.md). Always check the workflow files on the branch you intend to build; app and native-framework workflows are separate.

## Documentation

| Document | What it covers |
| --- | --- |
| [Architecture](Documentation/ARCHITECTURE.md) | Application boundaries, provider flow, playback, and P2P isolation. |
| [Building](Documentation/BUILDING.md) | Local setup, CI workflows, unsigned packaging, and release validation. |
| [Dependencies](Documentation/DEPENDENCIES.md) | Native components, version policy, and third-party license considerations. |
| [Roadmap](Documentation/ROADMAP.md) | Active engineering areas and the P2P release gate. |
| [Contributing](CONTRIBUTING.md) | Bug reports, pull requests, and development expectations. |
| [Security](SECURITY.md) | Responsible disclosure and handling sensitive information. |

## Reporting a problem

Useful bug reports are specific and reproducible. When reporting an issue, include:

- Elixor version or release build.
- Device model and iOS version.
- The screen or action where the issue occurred.
- Steps to reproduce and what you expected to happen.
- Relevant playback diagnostics, if applicable.

Before sharing logs or screenshots, remove API keys, account tokens, private stream URLs, and personal information.

Use the [issue tracker](https://github.com/ElixorApp/Elixor/issues) to report bugs or propose improvements.

## Responsible use

Elixor is a client application. It does not grant rights to media or override the terms of services that users choose to connect. You are responsible for ensuring that your access, playback, and any downloads comply with applicable laws and the terms of the services and content providers you use.

Third-party services are independently operated and may change availability, behavior, or terms without notice. Third-party components remain subject to their own licenses; preserve their notices and review the [dependency documentation](Documentation/DEPENDENCIES.md) before redistribution.

---

<div align="center">

**ELIXOR**  
*Your next favorite starts here.*

[Releases](https://github.com/ElixorApp/Elixor/releases) · [Source](https://github.com/ElixorApp/Elixor) · [Issues](https://github.com/ElixorApp/Elixor/issues)

</div>
