import { useColorScheme } from 'react-native';

const light = {
  background: '#FFFFFF',
  surface: '#F2F2F7',
  text: '#111111',
  muted: '#6B6B76',
  primary: '#2F6FED',
  onPrimary: '#FFFFFF',
  danger: '#C62828',
  border: '#D9D9E0',
};

export type Colors = typeof light;

const dark: Colors = {
  background: '#000000',
  surface: '#1C1C1E',
  text: '#F2F2F7',
  muted: '#9A9AA5',
  primary: '#6E9BFF',
  onPrimary: '#000000',
  danger: '#FF6B6B',
  border: '#38383A',
};

export const spacing = { xs: 4, sm: 8, md: 16, lg: 24 } as const;

export function useColors(): Colors {
  return useColorScheme() === 'dark' ? dark : light;
}
