# Contributing

Thanks for taking the time to help improve Elixor.

## Before opening an issue

- Search existing issues for the same problem.
- Use the bug report or feature request template.
- Include the Elixor version, device model, iOS version, and clear reproduction steps.
- For playback issues, include relevant sanitized diagnostics and describe the source type and media format when known.
- Remove API keys, tokens, account identifiers, private URLs, and personal information from logs and screenshots.

## Pull requests

- Keep changes focused and explain the user-visible or engineering reason for the change.
- Avoid unrelated formatting or large generated-file changes.
- Include tests or repeatable validation steps when practical.
- Update documentation when behavior, dependencies, build steps, or supported platforms change.
- Do not commit secrets, signing assets, private certificates, or user data.
- Preserve third-party license notices.

## Build and test notes

Build instructions are maintained in [Documentation/BUILDING.md](Documentation/BUILDING.md). Native framework changes should identify the upstream revision, build configuration, target architectures, and validation performed.

## Scope

Elixor is an independent project. A contribution may be declined if it introduces unmaintainable complexity, violates a dependency's license, exposes credentials, or cannot be validated safely.
