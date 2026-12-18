import { useEffect, useState } from 'react';
import { useLiveQuery } from 'dexie-react-hooks';
import { db } from './db.ts';
import { Library } from './Library.tsx';
import { Reader } from './Reader.tsx';
import { useTheme } from './theme.ts';
import { Icon } from './icons.tsx';

const route = () => decodeURIComponent(location.hash.match(/^#\/read\/(.+)$/)?.[1] ?? '');

export default function App() {
  const [openId, setOpenId] = useState(route);
  const [theme, toggleTheme] = useTheme();
  const pdf = useLiveQuery(() => (openId ? db.pdfs.get(openId) : undefined), [openId]);

  useEffect(() => {
    const onHash = () => setOpenId(route());
    addEventListener('hashchange', onHash);
    return () => removeEventListener('hashchange', onHash);
  }, []);

  const themeButton = (
    <button className="icon" onClick={toggleTheme} aria-label={theme === 'dark' ? 'Switch to light mode' : 'Switch to night mode'}>
      <Icon name={theme === 'dark' ? 'sun' : 'moon'} />
    </button>
  );

  return openId ? (
    <Reader key={openId} id={openId} title={pdf?.title ?? ''} onClose={() => (location.hash = '')} toolbarEnd={themeButton} />
  ) : (
    <Library onOpen={(id) => (location.hash = `#/read/${id}`)} toolbarEnd={themeButton} />
  );
}
