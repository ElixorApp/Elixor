# Architecture

This document describes the current development direction. It is intentionally a high-level map, not a promise that every experimental component ships in every release.

## Application layers

### Discovery and metadata
The discovery experience presents movie and television information using metadata supplied by external catalog services. Catalog metadata is separate from the media bytes ultimately played.

### Provider integration
Provider integrations retrieve stream descriptions from configured services or supported manifest formats. A result may describe a direct HTTP(S) stream or a torrent-backed candidate. Provider results are treated as untrusted input and must be validated before use.

### Playback
The playback layer coordinates source selection and hands a selected media URL to the MPV-based player stack. Audio, subtitle, seeking, and rendering behavior depend on the media format, the bundled native frameworks, and iOS device capabilities.

### Persistence and diagnostics
User-facing library and viewing state are maintained separately from transient playback state. Playback diagnostics are intended to make failures reproducible without exposing credentials or private account data.

## Native media dependencies

The iOS build uses a custom MPVKit integration with FFmpeg components. The exact framework set and upstream revisions are controlled by the build workflows and should be recorded with each release.

## Peer-to-peer work

The development branch contains a separate P2P engine boundary. Its purpose is to keep torrent lifecycle state separate from debrid-provider and player concerns. The safe fallback explicitly reports that the native engine is unavailable when the libtorrent framework is not included.

**P2P is experimental development work.** Do not describe it as a supported release feature until the native framework is built, integrated, tested on device, and included in release notes.

## Design principles

- Keep provider discovery separate from playback.
- Validate external URLs, manifests, and identifiers before using them.
- Fail explicitly when a native capability is unavailable.
- Keep credentials out of source control, logs, screenshots, and issue reports.
- Pin native dependencies and document the source revision used for a build.
- Prefer reproducible build steps over undocumented local setup.
