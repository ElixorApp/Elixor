# Roadmap and feature status

This roadmap distinguishes shipped product behavior from work that is still being developed. Release notes take precedence over this overview for a particular downloadable build.

## Release baseline

The public v1 release is distributed as an unsigned IPA inside a ZIP archive for sideloading. It is not distributed through the Apple App Store.

## Active engineering areas

- **Playback stack:** maintain the custom MPVKit/FFmpeg build and validate playback behavior across representative media formats and devices.
- **Provider reliability:** improve source discovery, result validation, and playback startup behavior across configured providers.
- **Diagnostics:** make playback failures easier to reproduce while avoiding collection or disclosure of credentials.
- **Native P2P:** build and validate the pinned libtorrent iOS XCFramework, integrate it behind an explicit engine boundary, and test lifecycle, buffering, file selection, cancellation, and device behavior.
- **Platform refinement:** validate layout and playback behavior across supported iPhone and iPad configurations before making compatibility claims.

## P2P release gate

P2P should remain marked experimental until all of the following are true:

1. The libtorrent framework builds for the required device and simulator architectures.
2. The framework is integrated into the app target and packaged correctly.
3. A real-device test confirms start, buffer, stream, pause, resume, stop, and error handling.
4. Network, privacy, and user-facing controls are documented.
5. The release notes clearly explain the feature's availability and limitations.

## How priorities are set

Priorities are based on reproducible user impact, stability, security, and maintainability. Feature requests are welcome, but inclusion in a release is not guaranteed.
