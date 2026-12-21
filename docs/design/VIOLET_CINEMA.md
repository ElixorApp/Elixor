# Violet Cinema — Design & Engineering Specification

Status: In development  
Theme ID: `violet-cinema`  
Protected release baseline: `stable/v1.1-build-812`  
Working branch: `feature/violet-cinema`

## Product intent

Violet Cinema is a complete alternative Elixor visual identity. It is not a recolor of Original. It will have its own screen composition, content hierarchy, typography, navigation presentation, spacing, component treatment, and motion language while retaining Elixor's existing application capabilities.

## Creative direction

- Deep aubergine, plum, midnight and near-black foundations.
- Restrained electric-violet primary accent and soft-magenta secondary accent.
- Cool white primary typography and muted lavender secondary typography.
- Cinematic artwork and editorial content composition.
- Purposeful transitions and restrained motion.
- Avoid excessive gradients, neon glow, decorative blobs, slogans, and generic template-like layouts.

## Non-negotiable engineering boundaries

1. Original remains the default and must remain visually and functionally unchanged.
2. Violet Cinema must not modify playback, MPV, FFmpeg, P2P/libtorrent, source discovery, buffering, audio, subtitle, or episode-progression behavior.
3. Theme selection must persist across launches and switch immediately once Violet Cinema is approved for release.
4. Unknown, unavailable, or invalid theme IDs must safely fall back to Original.
5. Violet Cinema remains unavailable in the selector until all required screens pass regression testing.
6. Keep shared data, services, and playback logic separate from theme-specific presentation.
7. Work only on `feature/violet-cinema`; do not push theme experiments to the stable v1.1 branch.

## Screen coverage checklist

- [ ] App shell, status/navigation presentation, top bar and bottom navigation
- [ ] Home / Discovery and all content rails
- [ ] Search, filters, results, and empty/loading states
- [ ] Library / My List and collection management
- [ ] Movie and series detail pages
- [ ] Episode and season selection
- [ ] Profile hub, profile chooser, and profile editing
- [ ] Settings landing page and every settings subsection
- [ ] Appearance selector and genuine theme preview thumbnail
- [ ] Now Playing, playback controls, source selection, audio/subtitle menus
- [ ] Loading, buffering, error, confirmation, and modal overlays
- [ ] Onboarding and secondary navigation states

## Theme selector requirements

- Replace placeholder color blocks with real miniature screen previews.
- Keep Original marked as the current/default theme.
- Keep Violet Cinema locked until the complete design and regression gate passes.
- Preview art must reflect the actual implemented screen, not a generic swatch or unrelated concept image.

## Delivery sequence

1. Theme architecture and semantic token registry.
2. Violet Cinema design system and component primitives.
3. Signature Home / Discovery and navigation.
4. Search, Library, details, and episode browsing.
5. Profile, Settings, dialogs, and secondary screens.
6. Now Playing and playback-control presentation only; no playback-engine changes.
7. Real preview capture, accessibility review, performance review, and regression testing.
8. Unlock the theme and prepare a dedicated test build only after approval gates pass.

## Acceptance gates

- Original is still the default after clean install and upgrade.
- Invalid or unavailable persisted theme IDs fall back to Original.
- Switching between released themes updates the entire interface immediately.
- Theme choice survives app restart.
- No screen falls back to Original styling unintentionally.
- Existing account/profile data and library state are preserved.
- TorBox, other configured providers, discovery, P2P, MPV, audio, subtitles, seeking, buffering, and next-episode behavior pass regression tests.
- No theme work changes playback or torrent-streaming implementation.
