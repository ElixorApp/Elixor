# libtorrent iOS framework

The iOS XCFramework is built from upstream libtorrent **v2.0.11**.

The GitHub Actions workflow at `.github/workflows/build-libtorrent-ios.yml` builds static arm64 libraries for iOS device and iOS Simulator, packages them as `libtorrent-rasterbar.xcframework`, validates both platform slices, and uploads the XCFramework as the `Elixor-libtorrent-ios-xcframework` workflow artifact.

The upstream source is fetched at build time from `https://github.com/arvidn/libtorrent.git` using the pinned `v2.0.11` tag. The workflow retries transient upstream fetch failures.
