import { useEffect, useRef } from 'react';
import { sync } from './sync.ts';

/** Native <dialog>: focus trapping and Escape-to-close come for free. */
export function Settings({ open, onClose }: { open: boolean; onClose: () => void }) {
  const ref = useRef<HTMLDialogElement>(null);
  useEffect(() => { if (open) ref.current?.showModal(); else ref.current?.close(); }, [open]);

  function onSubmit(e: React.FormEvent<HTMLFormElement>) {
    const f = new FormData(e.currentTarget);
    localStorage.serverUrl = String(f.get('serverUrl')).trim();
    localStorage.token = String(f.get('token')).trim();
    localStorage.deviceName = String(f.get('deviceName')).trim() || 'laptop';
    localStorage.cellularLimitMB = String(f.get('cellularLimitMB'));
    if ('Notification' in window && Notification.permission === 'default') Notification.requestPermission();
    sync();
  }

  return (
    <dialog ref={ref} className="settings" onClose={onClose} aria-labelledby="settings-title">
      <form method="dialog" onSubmit={onSubmit}>
        <h2 id="settings-title">Settings</h2>
        <label htmlFor="serverUrl">Server address</label>
        <input id="serverUrl" name="serverUrl" type="url" defaultValue={localStorage.serverUrl ?? ''} placeholder="Leave empty to use this site" />
        <label htmlFor="token">Access token</label>
        <input id="token" name="token" type="password" defaultValue={localStorage.token ?? ''} autoComplete="off" required />
        <label htmlFor="deviceName">This device’s name</label>
        <input id="deviceName" name="deviceName" type="text" defaultValue={localStorage.deviceName ?? 'laptop'} />
        <label htmlFor="cellularLimitMB">On mobile data, wait for Wi-Fi for PDFs larger than (MB)</label>
        <input id="cellularLimitMB" name="cellularLimitMB" type="number" min="0" defaultValue={localStorage.cellularLimitMB ?? 20} />
        <div className="dialog-actions">
          <button type="button" onClick={onClose}>Cancel</button>
          <button type="submit" className="primary">Save</button>
        </div>
      </form>
    </dialog>
  );
}
