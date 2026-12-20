# Dependencies and notices

Elixor combines application code with third-party services and native media components. Each dependency remains governed by its own license and terms.

## Known build components

| Component | Role | Source / version policy |
|---|---|---|
| MPVKit | iOS playback integration | Built from the upstream MPVKit source branch referenced by the build workflow; record the resolved commit for each release. |
| FFmpeg | Media demuxing, decoding, and filtering | Built as part of the custom media stack; consult the MPVKit build workflow for enabled configuration. |
| XcodeGen | Generates the Xcode project from project configuration | Installed by the app build workflow or locally. |
| libtorrent | Optional native BitTorrent engine | Included as an experimental capability in v1.1; pinned to upstream v2.0.11 in the dedicated workflow. Framework availability remains build- and target-dependent. |

This table is not an exhaustive software bill of materials. Confirm the exact contents of a release artifact and the licenses shipped with it before redistribution.

## External services

Elixor may communicate with metadata services, configured stream providers, and debrid services. These services are independently operated and may change availability, API behavior, or terms without notice.

Users should review each service's terms and configure their own credentials where required. Never commit API keys or account tokens.

## License handling

- Preserve upstream copyright notices and license files.
- Do not assume that one license covers the entire application or its bundled frameworks.
- Include the applicable notices with redistributed third-party binaries.
- Before publishing a release, verify that the licenses permit the intended form of distribution.

## Updating this document

When adding or changing a native dependency, record its upstream URL, exact tag or commit, license, build options, supported architectures, and whether it is included in the public release.
