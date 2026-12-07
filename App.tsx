import React, { useMemo } from 'react';
import { StatusBar, useColorScheme } from 'react-native';
import { SafeAreaProvider } from 'react-native-safe-area-context';
import { consoleLogger } from './src/core/logger';
import {
  createMemoryStore,
  type KeyValueStore,
} from './src/data/keyValueStore';
import { createNotesRepository } from './src/data/notesRepository';
import { NotesScreen } from './src/features/notes/NotesScreen';

/** The composition root: the only place that picks concrete implementations. */
function App({ store }: { store?: KeyValueStore }) {
  const isDark = useColorScheme() === 'dark';
  const repository = useMemo(
    () => createNotesRepository(store ?? createMemoryStore(), consoleLogger),
    [store],
  );
  return (
    <SafeAreaProvider>
      <StatusBar barStyle={isDark ? 'light-content' : 'dark-content'} />
      <NotesScreen repository={repository} />
    </SafeAreaProvider>
  );
}

export default App;
