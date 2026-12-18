import { useEffect, useState } from 'react';
import { useLiveQuery } from 'dexie-react-hooks';
import { db } from './db.ts';
import { Library } from './Library.tsx';
import { Reader } from './Reader.tsx';
import { Settings } from './Settings.tsx';
import { SyncStatus } from './SyncStatus.tsx';
import { sync } from './sync.ts';
import { useTheme } from './theme.ts';
import { Icon } from './icons.tsx';

const route = () => decodeURIComponent(location.hash.match(/^#\/read\/(.+)$/)?.[1] ?? '');

export default function App() {
  const [openId, setOpenId] = useState(route);
  const [settingsOpen, setSettingsOpen] = useState(false);
  const [theme, toggleTheme] = useTheme();
  const pdf = useLiveQuery(() => (openId ? db.pdfs.get(openId) : undefined), [openId]);

  useEffect(() => {
    const onHash = () => {
      if (!route()) sync(); // closing a PDF pushes its position and highlights
      setOpenId(route());
    };
    // closing the tab or switching away counts as closing the PDF
    const onHide = () => document.visibilityState === 'hidden' && sync();
    addEventListener('hashchange', onHash);
    document.addEventListener('visibilitychange', onHide);
    sync();
    return () => {
      removeEventListener('hashchange', onHash);
      document.removeEventListener('visibilitychange', onHide);
    };
  }, []);

  const toolbarEnd = (
    <>
      <button className="icon" onClick={toggleTheme} aria-label={theme === 'dark' ? 'Switch to light mode' : 'Switch to night mode'}>
        <Icon name={theme === 'dark' ? 'sun' : 'moon'} />
      </button>
      {!openId && <button className="icon" onClick={() => setSettingsOpen(true)} aria-label="Settings"><Icon name="settings" /></button>}
    </>
  );

  return (
    <>
      {openId ? (
        <Reader key={openId} id={openId} title={pdf?.title ?? ''} onClose={() => (location.hash = '')} toolbarEnd={toolbarEnd} />
      ) : (
        <Library onOpen={async (id, page) => { if (page) await db.local.update(id, { page }); location.hash = `#/read/${id}`; }} toolbarEnd={<><SyncStatus />{toolbarEnd}</>} />
      )}
      <Settings open={settingsOpen} onClose={() => setSettingsOpen(false)} />
    </>
  );
}
