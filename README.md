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

### Android app

```sh
cd apps/android
flutter build apk --debug    # → build/app/outputs/flutter-apk/app-debug.apk
flutter test                 # store, sync, search and highlight-anchor tests
```

`flutter test` builds pdfrx's native helper for Linux, which needs `clang`. Without root, link the Android NDK's copy onto your PATH:

```sh
mkdir -p ~/.local/hostclang && B=$(echo ~/Android/Sdk/ndk/*/toolchains/llvm/prebuilt/linux-x86_64/bin)
for t in clang ld.lld llvm-ar; do ln -sf $B/$t ~/.local/hostclang/$t; done
export PATH=~/.local/hostclang:$PATH
```

To check the Dart sync code against the real server, start one with a fresh `DATA_DIR` and `TOKEN=e2e-token-0123456789abcdef`, then run `PDF_SYNC_SERVER=http://127.0.0.1:3000 flutter test test/sync_test.dart`.

Installing on the phone over Wi-Fi (Android 11+): on the phone, open **Developer options → Wireless debugging → Pair device with pairing code**, then on the laptop run:

```sh
adb pair <phone-ip>:<pairing-port> <6-digit-code>   # numbers shown in the pairing popup
adb connect <phone-ip>:<port>                        # port shown on the Wireless debugging screen
flutter run                                          # or: adb install build/app/outputs/flutter-apk/app-debug.apk
```

In the app, open **Settings** and enter the server address (`https://…`) and the same token.

Deploying to the free Oracle VM: see [docs/DEPLOY.md](docs/DEPLOY.md).

## Git workflow

- `main` always works. Each milestone gets its own branch (`feature/...`), merged with `--no-ff`, then tagged.
- Commits follow [Conventional Commits](https://www.conventionalcommits.org/) (`feat:`, `fix:`, `docs:`, `chore:`, `refactor:`).
