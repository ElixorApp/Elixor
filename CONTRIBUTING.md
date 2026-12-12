# Contributing to Elixor

Thanks for taking an interest in Elixor. The project is actively developed, and playback, source discovery, and build configuration are tightly connected. Small, well-scoped changes are easier to review and safer to ship.

## Before changing code

1. Check the current branch and the latest successful app build.
2. Read the surrounding implementation before introducing a new abstraction or service.
3. Identify the user-visible behavior the change is meant to affect.
4. Check whether an existing model, service, diagnostic event, or test already covers the same responsibility.

## Swift and SwiftUI conventions

- Follow the style already used in the surrounding file; avoid unrelated formatting churn.
- Use names that describe domain behavior rather than implementation details.
- Keep networking and provider parsing out of view bodies.
- Keep view state local when it is only presentation state; move shared or persistent state into the appropriate store or service.
- Prefer explicit error handling over silent fallbacks.
- Avoid force unwraps, force casts, and force-try in production paths.
- Use structured concurrency and make actor isolation explicit when state crosses tasks.
- Add comments when they explain a non-obvious constraint or decision. Do not narrate every line.
- Use the existing diagnostics facility for actionable playback events. Never log credentials, authorization headers, or full private URLs.

## Changes to playback and providers

Playback changes should account for source selection, startup, seeking, track changes, end-of-file handling, and teardown. Provider changes should preserve the existing service boundaries and handle malformed or unavailable remote data without crashing the app.

When a change affects a user-visible playback path, include a concise manual test note in the pull request or commit description. Do not claim a codec or streaming mode is supported based only on a successful compile.

## Build and validation

- Run the relevant GitHub Actions workflow for the changed subsystem.
- For app changes, validate the unsigned IPA workflow as well as compilation.
- For native framework changes, validate both device and simulator slices.
- For playback changes, test on a real device where hardware decoding, audio routing, and network behavior matter.
- If a test cannot be run, say so explicitly.

## Commits and pull requests

Use short, specific commit messages that describe the change (for example, `Fix subtitle track selection after source switch`). Avoid vague messages such as `updates`, `fix stuff`, or `final changes`.

A useful pull request description includes:
- **Why:** the behavior or defect being addressed.
- **What changed:** the relevant files or subsystem.
- **Validation:** exact build/test results, including anything not tested.
- **Risk:** any known behavior that needs extra device testing.

Keep pull requests focused. Do not combine unrelated UI polish, provider changes, and native build-system work into one change.
