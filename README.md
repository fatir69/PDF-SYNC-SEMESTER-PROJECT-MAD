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
pnpm install                                  # web + server dependencies
cp apps/server/.env.example apps/server/.env  # then set TOKEN (openssl rand -hex 32)
pnpm --filter server dev                      # API on http://localhost:3000 (GET /api/health)
pnpm --filter web dev                         # web app on http://localhost:5173, /api proxied to the server
pnpm test                                     # protocol, server and web tests
cd apps/android && flutter run                # Android app (phone connected via wireless adb)
```

In the web app, open **Settings**, leave the server address empty and paste the same token.

Deploying to the free Oracle VM: see [docs/DEPLOY.md](docs/DEPLOY.md).

## Git workflow

- `main` always works. Each milestone gets its own branch (`feature/...`), merged with `--no-ff`, then tagged.
- Commits follow [Conventional Commits](https://www.conventionalcommits.org/) (`feat:`, `fix:`, `docs:`, `chore:`, `refactor:`).
