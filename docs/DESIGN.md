# Design system

Generated with the ui-ux-pro-max skill (`--design-system`, query "reading productivity tool document reader minimal calm dark mode", variance 2, motion 2, density 5). Both apps use these tokens: CSS variables on the web, `ThemeData` in Flutter.

**Style:** Minimalism / Swiss. Clean, functional, high contrast, lots of whitespace. The PDF is the content and the UI stays out of the way.

## Color tokens

The dark values come from the skill's palette. Light values are the same hues adjusted to reach 4.5:1 text contrast (the skill's #0D9488 teal is only 3.7:1 on white, so light mode uses #0F766E).

| Token | Light | Dark |
|---|---|---|
| `--color-background` | `#F8FAFC` | `#0F172A` |
| `--color-foreground` | `#0F172A` | `#F8FAFC` |
| `--color-card` | `#FFFFFF` | `#111827` |
| `--color-muted` | `#F1F5F9` | `#1E293B` |
| `--color-muted-foreground` | `#475569` | `#CBD5E1` |
| `--color-border` | `#E2E8F0` | `#334155` |
| `--color-primary` | `#0F766E` | `#0D9488` |
| `--color-on-primary` | `#FFFFFF` | `#000000` |
| `--color-accent` | `#C2410C` | `#EA580C` |
| `--color-destructive` | `#DC2626` | `#DC2626` |
| `--color-ring` | `#0F766E` | `#2DD4BF` |

## Highlight colors

Drawn as translucent overlays (alpha 0.35, `mix-blend-mode: multiply` in light mode) so the text stays readable. Each color also has a name, so meaning never depends on color alone.

| Name | Hex |
|---|---|
| yellow | `#FACC15` |
| green | `#4ADE80` |
| blue | `#60A5FA` |
| pink | `#F472B6` |
| orange | `#FB923C` |

## Night reading

Dark mode inverts the PDF page canvas (`filter: invert(1) hue-rotate(180deg)`), so white pages turn dark while images keep roughly their hue. Highlight overlays aren't inverted. Dark mode follows the system theme by default, and a toggle overrides it.

## Typography

The skill recommends Inter. The UI uses the system stack with Inter first (`Inter, system-ui, sans-serif`), because the app must work offline and a remote font would break that. Base size 16px, line-height 1.5, minimum 12px for labels.

## Spacing and shape

Spacing scale 4 / 8 / 12 / 16 / 24 / 32 px. Radius 6px. Borders are 1px `--color-border`. No heavy shadows.

## Motion

Subtle only: 150–250 ms ease-out on hover and state changes, and none at all under `prefers-reduced-motion`.

## Rules (from the skill's pre-delivery checklist)

- SVG icons only, no emoji. Icon-only buttons have `aria-label`.
- Visible focus ring: 2px solid `--color-ring`, offset 2px.
- Touch targets at least 44×44 px, with 8 px between them.
- `cursor: pointer` on everything clickable.
- Test responsive layouts at 375, 768, 1024 and 1440 px.
