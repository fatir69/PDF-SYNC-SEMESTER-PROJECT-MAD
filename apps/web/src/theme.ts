import { useEffect, useState } from 'react';

type Theme = 'light' | 'dark';
const system = (): Theme => (matchMedia('(prefers-color-scheme: dark)').matches ? 'dark' : 'light');

/** Follows the OS theme until the user picks one. */
export function useTheme() {
  const [theme, setTheme] = useState<Theme>(() => localStorage.theme ?? system());
  useEffect(() => { document.documentElement.dataset.theme = theme; }, [theme]);
  const toggle = () => setTheme((t) => (localStorage.theme = t === 'dark' ? 'light' : 'dark'));
  return [theme, toggle] as const;
}
