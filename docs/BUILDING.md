# Build and test

## Supported build path

GitHub Actions is the reproducible path for assembling the custom media dependencies and building the unsigned iOS app.

### 1. Build MPVKit and FFmpeg

Run **Build Custom MPVKit for iOS** from the Actions tab. The workflow produces the custom MPVKit/FFmpeg XCFramework artifact consumed by the app workflow.

### 2. Build libtorrent (P2P development branch)

On `feature/p2p-libtorrent`, run **Build libtorrent for iOS**. The workflow builds the pinned upstream libtorrent source for:

- iOS device, arm64
- iOS simulator, arm64

It packages and uploads `Elixor-libtorrent-ios-xcframework`. The app workflow validates the required slices before linking the framework.

This step is only needed on the branch that includes the P2P integration.

### 3. Build Elixor

Run **Build Elixor for iOS**. The workflow:

- checks out the selected branch;
- prepares the subtitle-probe source in the MPVKit package;
- downloads and stages the successful MPVKit/FFmpeg artifact;
- downloads and validates libtorrent when the branch requires it;
- generates the Xcode project with XcodeGen;
- builds the iOS app without code signing;
- validates selected runtime symbols and packages an unsigned IPA.

The resulting IPA is intended for compatible sideloading workflows. It is not an App Store distribution build.

## Local build notes

A local build requires macOS, Xcode, XcodeGen, and the same framework inputs used by CI. The repository intentionally does not store generated XCFrameworks in Git.

After placing the required dependency inputs in the expected `Vendor/` locations, generate the project:

```sh
xcodegen generate
```

Then build for a connected-device SDK:

```sh
xcodebuild \
  -project Elixor.xcodeproj \
  -scheme Elixor \
  -configuration Release \
  -sdk iphoneos \
  -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO
```

A successful local compile is not a substitute for testing on a physical iPhone. Hardware decoding, audio output, network behavior, and torrent streaming require device validation.

## Codemagic status

The checked-in `codemagic.yaml` currently generates the Xcode project and packages an unsigned IPA, but it does not download or stage the custom MPVKit/FFmpeg and libtorrent framework artifacts used by the GitHub Actions pipeline. Treat it as a legacy/manual build recipe until dependency staging is added and the workflow is validated end to end.

## Troubleshooting

- **Missing MPVKit package or frameworks:** run the MPVKit workflow and verify its artifact completed successfully.
- **Missing libtorrent XCFramework:** run the libtorrent workflow on the P2P branch and verify the device and simulator slices were uploaded.
- **XcodeGen cannot resolve a dependency:** check that the framework/package staging steps completed before project generation.
- **Build succeeds but playback fails:** collect Elixor playback diagnostics and test the affected source, codec, audio route, subtitle track, and device separately.
