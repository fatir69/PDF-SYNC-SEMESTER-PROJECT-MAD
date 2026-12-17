# pdf-sync

A personal, offline-first PDF reader for one user. It runs in the browser on a Windows laptop and as an Android app, with highlights in several colors plus notes, tags and folders, search, and dark mode. PDFs, reading position and annotations sync through a small self-hosted server.

## Layout

| Path | What it is |
|---|---|
| `apps/web` | Laptop web app (React + Vite + TypeScript, pdf.js) |
| `apps/android` | Android app (Flutter) |
| `apps/server` | Sync API (Fastify + SQLite), hosted on an Oracle Always Free VM |
| `packages/protocol` | The sync contract shared by all three (OpenAPI + JSON fixtures) |
| `docs/` | Architecture and design decisions |

## Development

Everything runs inside WSL (Ubuntu). Run commands from `~/pdf-sync`.

```sh
pnpm install                 # web + server dependencies
pnpm --filter server dev     # API on http://localhost:3000 (GET /health)
pnpm --filter web dev        # web app on http://localhost:5173
cd apps/android && flutter run   # Android app (phone connected via wireless adb)
```

## Git workflow

- `main` always works. Each milestone gets its own branch (`feature/...`), merged with `--no-ff`, then tagged.
- Commits follow [Conventional Commits](https://www.conventionalcommits.org/) (`feat:`, `fix:`, `docs:`, `chore:`, `refactor:`).
