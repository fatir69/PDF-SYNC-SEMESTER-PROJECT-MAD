import { buildApp } from './app.ts';

const app = await buildApp({ dataDir: process.env.DATA_DIR ?? 'data', token: process.env.TOKEN ?? '', logger: true });
await app.listen({ port: Number(process.env.PORT ?? 3000), host: process.env.HOST ?? '0.0.0.0' });
