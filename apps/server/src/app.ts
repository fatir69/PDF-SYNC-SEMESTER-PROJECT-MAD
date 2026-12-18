import Fastify from 'fastify';
import { createHash, randomUUID, timingSafeEqual } from 'node:crypto';
import { createReadStream } from 'node:fs';
import { access, mkdir, rename, writeFile } from 'node:fs/promises';
import { join } from 'node:path';
import { DatabaseSync } from 'node:sqlite';
import { isNewer, type SyncRecord } from '@pdf-sync/protocol';

const SHA256 = /^[0-9a-f]{64}$/;
const PAGE = 1000;

const recordSchema = {
  type: 'object',
  required: ['kind', 'id', 'updatedAt', 'deviceId', 'data'],
  properties: {
    kind: { enum: ['pdf', 'position', 'highlight'] },
    id: { type: 'string', minLength: 1, maxLength: 100 },
    updatedAt: { type: 'integer', minimum: 0 },
    deviceId: { type: 'string', minLength: 1, maxLength: 100 },
    data: { type: 'object' },
  },
};

export async function buildApp({ dataDir, token, logger = false }: { dataDir: string; token: string; logger?: boolean }) {
  if (token.length < 16) throw new Error('TOKEN must be set to at least 16 characters');
  const pdfDir = join(dataDir, 'pdfs');
  await mkdir(pdfDir, { recursive: true });

  const db = new DatabaseSync(join(dataDir, 'sync.sqlite'));
  db.exec(`
    CREATE TABLE IF NOT EXISTS records (
      kind TEXT NOT NULL, id TEXT NOT NULL, updatedAt INTEGER NOT NULL, deviceId TEXT NOT NULL,
      data TEXT NOT NULL, seq INTEGER NOT NULL, PRIMARY KEY (kind, id));
    CREATE INDEX IF NOT EXISTS records_seq ON records (seq);`);
  const current = db.prepare('SELECT updatedAt, deviceId FROM records WHERE kind = ? AND id = ?');
  const upsert = db.prepare(`
    INSERT INTO records (kind, id, updatedAt, deviceId, data, seq)
    VALUES (?, ?, ?, ?, ?, (SELECT COALESCE(MAX(seq), 0) + 1 FROM records))
    ON CONFLICT (kind, id) DO UPDATE SET updatedAt = excluded.updatedAt,
      deviceId = excluded.deviceId, data = excluded.data, seq = excluded.seq`);
  const changesSince = db.prepare('SELECT kind, id, updatedAt, deviceId, data, seq FROM records WHERE seq > ? ORDER BY seq LIMIT ?');

  const app = Fastify({ logger, bodyLimit: 10 * 1024 * 1024 });
  app.addHook('onClose', async () => db.close());

  const expected = Buffer.from(`Bearer ${token}`);
  app.addHook('onRequest', async (req, reply) => {
    if (req.url === '/api/health') return;
    const got = Buffer.from(req.headers.authorization ?? '');
    if (got.length !== expected.length || !timingSafeEqual(got, expected)) {
      reply.code(401).send({ error: 'unauthorized' });
      return reply;
    }
  });

  app.get('/api/health', async () => ({ ok: true }));

  app.addContentTypeParser(['application/octet-stream', 'application/pdf'], { parseAs: 'buffer', bodyLimit: 500 * 1024 * 1024 },
    (_req, body, done) => done(null, body));

  app.put<{ Params: { sha: string }; Body: Buffer }>('/api/pdfs/:sha', async (req, reply) => {
    const { sha } = req.params;
    if (!SHA256.test(sha) || !Buffer.isBuffer(req.body)) return reply.code(400).send({ error: 'bad request' });
    if (createHash('sha256').update(req.body).digest('hex') !== sha) return reply.code(400).send({ error: 'hash mismatch' });
    const file = join(pdfDir, `${sha}.pdf`);
    const tmp = `${file}.${randomUUID()}.tmp`; // unique, so two devices uploading the same PDF at once can't collide
    await writeFile(tmp, req.body);
    await rename(tmp, file); // atomic: a crash never leaves a half-written PDF under its real name
    return reply.code(204).send();
  });

  app.get<{ Params: { sha: string } }>('/api/pdfs/:sha', async (req, reply) => {
    const { sha } = req.params;
    if (!SHA256.test(sha)) return reply.code(400).send({ error: 'bad hash' });
    const file = join(pdfDir, `${sha}.pdf`);
    try { await access(file); } catch { return reply.code(404).send({ error: 'not found' }); }
    return reply.type('application/pdf').send(createReadStream(file));
  });

  app.post<{ Body: { records: SyncRecord[] } }>('/api/changes', {
    schema: { body: { type: 'object', required: ['records'], properties: { records: { type: 'array', items: recordSchema } } } },
  }, async (req) => {
    let accepted = 0;
    db.exec('BEGIN');
    try {
      for (const r of req.body.records) {
        if (!isNewer(r, current.get(r.kind, r.id) as Pick<SyncRecord, 'updatedAt' | 'deviceId'> | undefined)) continue;
        upsert.run(r.kind, r.id, r.updatedAt, r.deviceId, JSON.stringify(r.data));
        accepted++;
      }
      db.exec('COMMIT');
    } catch (e) {
      db.exec('ROLLBACK');
      throw e;
    }
    return { accepted };
  });

  app.get<{ Querystring: { since: number } }>('/api/changes', {
    schema: { querystring: { type: 'object', properties: { since: { type: 'integer', minimum: 0, default: 0 } } } },
  }, async (req) => {
    const rows = changesSince.all(req.query.since, PAGE) as (Omit<SyncRecord, 'data'> & { data: string; seq: number })[];
    const records = rows.map((r) => ({ ...r, data: JSON.parse(r.data) }));
    return { records, cursor: records.at(-1)?.seq ?? req.query.since };
  });

  return app;
}
