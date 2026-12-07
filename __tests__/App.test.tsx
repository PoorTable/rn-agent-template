import React from 'react';
import { render, screen } from '@testing-library/react-native';
import App from '../App';

jest.mock(
  'react-native-safe-area-context',
  () => require('react-native-safe-area-context/jest/mock').default,
);

test('renders the notes screen from the composition root', async () => {
  await render(<App />);
  expect(
    await screen.findByRole('header', { name: 'Notes' }),
  ).toBeOnTheScreen();
  expect(await screen.findByTestId('notes-empty')).toBeOnTheScreen();
});
