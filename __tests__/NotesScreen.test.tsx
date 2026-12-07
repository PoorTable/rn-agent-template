import React from 'react';
import { fireEvent, render, screen } from '@testing-library/react-native';
import { SafeAreaProvider } from 'react-native-safe-area-context';
import { silentLogger } from '../src/core/logger';
import {
  createMemoryStore,
  type KeyValueStore,
} from '../src/data/keyValueStore';
import { createNotesRepository } from '../src/data/notesRepository';
import { NotesScreen } from '../src/features/notes/NotesScreen';

const metrics = {
  frame: { x: 0, y: 0, width: 390, height: 844 },
  insets: { top: 0, left: 0, right: 0, bottom: 0 },
};

async function renderScreen(store: KeyValueStore = createMemoryStore()) {
  const repository = createNotesRepository(store, silentLogger);
  return render(
    <SafeAreaProvider initialMetrics={metrics}>
      <NotesScreen repository={repository} />
    </SafeAreaProvider>,
  );
}

describe('NotesScreen', () => {
  it('shows the empty state', async () => {
    await renderScreen();
    expect(await screen.findByTestId('notes-empty')).toBeOnTheScreen();
  });

  it('adds a note and clears the input', async () => {
    await renderScreen();
    await screen.findByTestId('notes-empty');
    await fireEvent.changeText(screen.getByTestId('note-input'), 'Buy milk');
    await fireEvent.press(screen.getByRole('button', { name: 'Add note' }));
    expect(await screen.findByText('Buy milk')).toBeOnTheScreen();
    expect(screen.getByTestId('note-input').props.value).toBe('');
  });

  it('explains why an empty note was not added', async () => {
    await renderScreen();
    await screen.findByTestId('notes-empty');
    await fireEvent.press(screen.getByRole('button', { name: 'Add note' }));
    expect(await screen.findByTestId('action-error')).toHaveTextContent(
      'A note needs some text.',
    );
  });

  it('deletes a note', async () => {
    await renderScreen();
    await screen.findByTestId('notes-empty');
    await fireEvent.changeText(screen.getByTestId('note-input'), 'Temporary');
    await fireEvent.press(screen.getByRole('button', { name: 'Add note' }));
    await screen.findByText('Temporary');
    await fireEvent.press(
      screen.getByRole('button', { name: 'Delete note: Temporary' }),
    );
    expect(await screen.findByTestId('notes-empty')).toBeOnTheScreen();
  });

  it('shows a retryable error when storage fails', async () => {
    const broken: KeyValueStore = {
      getItem: () => Promise.reject(new Error('io')),
      setItem: () => Promise.reject(new Error('io')),
      removeItem: () => Promise.reject(new Error('io')),
    };
    await renderScreen(broken);
    expect(await screen.findByTestId('notes-error')).toHaveTextContent(
      'Could not read or save your notes.',
    );
    expect(screen.getByTestId('retry')).toBeOnTheScreen();
  });
});
