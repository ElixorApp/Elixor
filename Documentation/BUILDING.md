# Building Elixor

Build workflows evolve alongside the native media stack. Always check the workflow files on the branch you are building; do not assume a workflow on one branch is identical to another.

## Requirements

- A Mac capable of running the Xcode version selected by the workflow.
- Xcode and the iOS SDK.
- XcodeGen.
- Git and the command-line build tools.
- Access to any required build artifacts and repository secrets.

The project configuration currently targets iOS 16.0 and declares iPhone and iPad device families. Actual interface support should be validated on the specific device and release rather than inferred from the build target alone.

## Local project generation

The project uses XcodeGen. From the repository root, on a branch containing `project.yml`:

```sh
xcodegen generate
```

Then open the generated `Elixor.xcodeproj` in Xcode or build the Elixor scheme with `xcodebuild`.

## Unsigned IPA packaging

The Codemagic workflow builds the iOS app with code signing disabled and packages the app as an IPA, then places that IPA in a ZIP for distribution.

Unsigned packaging does not make an app installable by itself. Users need a compatible sideloading and signing method. Do not upload signing certificates, provisioning profiles, private keys, or API credentials to the repository.

## GitHub Actions

The repository maintains separate workflows for the app and native media-framework builds. Read the workflow YAML on the exact branch and inspect the run logs when a build fails.

A successful app build does not prove that an optional native framework was built or integrated. Validate framework artifacts independently before enabling code paths that depend on them.

## Release checklist

- [ ] Confirm the intended commit and branch.
- [ ] Build the app from a clean checkout.
- [ ] Confirm required native frameworks and architecture slices are present.
- [ ] Install the IPA on a real device.
- [ ] Smoke-test discovery, source selection, playback, audio, subtitles, seeking, and app relaunch.
- [ ] Confirm no credentials or private diagnostic data are included.
- [ ] Record the exact commit and build number in the release notes.
- [ ] Calculate and publish a SHA-256 checksum for the final downloadable archive.
- [ ] Document known issues and any features that remain experimental.
