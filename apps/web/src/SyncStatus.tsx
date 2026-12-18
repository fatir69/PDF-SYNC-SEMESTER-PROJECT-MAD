import { useEffect, useState } from 'react';
import { sync, useSyncState } from './sync.ts';
import { Icon } from './icons.tsx';

const ago = (t: number) => {
  const min = Math.round((Date.now() - t) / 60_000);
  return min < 1 ? 'just now' : min < 60 ? `${min} min ago` : new Date(t).toLocaleString();
};

export function SyncStatus() {
  const { running, lastSynced, error } = useSyncState();
  const [, tick] = useState(0);
  useEffect(() => { const t = setInterval(() => tick((n) => n + 1), 30_000); return () => clearInterval(t); }, []);
  return (
    <div className="sync-status">
      <span className={error ? 'muted error' : 'muted'} role="status" title={error}>
        {running ? 'Syncing…' : error ?? (lastSynced ? `Last synced ${ago(lastSynced)}` : 'Not synced yet')}
      </span>
      <button className="icon" onClick={() => sync()} disabled={running} aria-label="Sync now"><Icon name="sync" /></button>
    </div>
  );
}
