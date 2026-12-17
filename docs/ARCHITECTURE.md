# Architecture

Single user, two devices (Windows laptop browser + Android phone), offline-first, with a free self-hosted sync server.

## Components

| Part | Stack | Local storage |
|---|---|---|
| Web app (`apps/web`) | React + Vite + TypeScript, pdf.js (`pdfjs-dist`) | IndexedDB via Dexie (PDFs as blobs). Asks for `navigator.storage.persist()` |
| Android app (`apps/android`) | Flutter, pdfrx (PDFium) | drift (SQLite + FTS5), PDFs as files in app storage |
| Server (`apps/server`) | Node + TypeScript, Fastify, better-sqlite3 | SQLite for metadata, PDFs on disk as `<sha256>.pdf` |
| Contract (`packages/protocol`) | `openapi.yaml` + JSON fixtures | — |

The server runs on an Oracle Cloud Always Free ARM VM behind Caddy (HTTPS) with a free DuckDNS hostname. Auth is one long random bearer token from the server's `.env`, entered once on each device.

The two apps share **only** the protocol. TS types come from `openapi-typescript`. Dart models are hand-written and tested against the same fixtures.

## Data model

- **Pdf**: `id` = SHA-256 of the file bytes (a rename keeps the identity), `title`, `size`, `folder?`, `tags[]`, `updatedAt`, `deviceId`.
- **ReadingPosition**: `pdfId`, `page`, `offset`, `updatedAt`, `deviceId`.
- **Highlight**: `id` (UUID), `pdfId`, `page`, `rects[]` in **PDF user-space points** (renderer-neutral, so pdf.js and PDFium agree), `text` (quoted), `color`, `note?`, `deleted`, `updatedAt`, `deviceId`.
- **Local-only per-device state** for each PDF: `available` | `not-downloaded` | `removed-here`.

## Sync rules

- **Conflicts:** newest edit wins per record, by `updatedAt`, then `deviceId` as a tie-break. Deletes are tombstones (`deleted: true`), so they sync too.
- **Push:** changes go into a local outbox. They're pushed when a PDF is closed, when a PDF is added (the upload starts right away), and on "Sync now".
- **Pull:** `GET /changes?since=<cursor>` on app start and when a PDF is opened. The server cursor is a monotonically increasing sequence number.
- **Crash safety:** the position and edits are written locally as they happen. Anything left in the outbox is pushed on the next start.
- **Continue prompt:** on open, if the server position is newer and came from the other device, the app asks "Continue from page X on your phone?"
- **Delete on one device:** sets the local state to `removed-here` and deletes the local file. Nothing is sent to the server, and highlights stay but are hidden. A `removed-here` PDF is never auto-downloaded. It can be restored from the "Hidden" list.
- **Not downloaded vs removed:** a PDF the server knows about but the device has never had is `not-downloaded`, and gets auto-downloaded subject to the size rule.
- **Cellular:** PDFs larger than the setting (default 20 MB) wait for Wi-Fi or a manual download. Metadata and annotations always sync.
- **Failures:** retry with backoff. The UI shows "last synced" and a "Sync now" button. Android also shows a local notification when sync fails.

## API sketch

| Method | Path | Purpose |
|---|---|---|
| GET | `/health` | Liveness |
| PUT | `/pdfs/:sha256` | Upload file bytes (the server checks the hash) |
| GET | `/pdfs/:sha256` | Download file bytes |
| POST | `/changes` | Push records. The server keeps the newer version of each |
| GET | `/changes?since=n` | Pull records changed after cursor `n` |

## Search

Done locally on each device over PDF text + highlights + notes. Web: pdf.js text extraction + MiniSearch. Android: pdfrx text + FTS5.
