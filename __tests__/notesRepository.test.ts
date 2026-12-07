import { silentLogger, type Logger } from '../src/core/logger';
import {
  createMemoryStore,
  type KeyValueStore,
} from '../src/data/keyValueStore';
import {
  createNotesRepository,
  MAX_NOTE_LENGTH,
  NOTES_KEY,
} from '../src/data/notesRepository';

const fixedClock = () => {
  let t = 1000;
  return () => t++;
};

function setup(
  initial: Record<string, string> = {},
  logger: Logger = silentLogger,
) {
  const store = createMemoryStore(initial);
  let n = 0;
  const repo = createNotesRepository(
    store,
    logger,
    fixedClock(),
    () => `id${++n}`,
  );
  return { store, repo };
}

describe('notesRepository', () => {
  it('starts empty', async () => {
    const { repo } = setup();
    expect(await repo.list()).toEqual({ ok: true, value: [] });
  });

  it('adds trimmed notes and lists newest first', async () => {
    const { repo } = setup();
    await repo.add('  first ');
    await repo.add('second');
    const r = await repo.list();
    expect(r.ok && r.value.map(n => n.text)).toEqual(['second', 'first']);
  });

  it('persists under the versioned key', async () => {
    const { repo, store } = setup();
    await repo.add('kept');
    expect(JSON.parse((await store.getItem(NOTES_KEY)) ?? '[]')).toEqual([
      { id: 'id1', text: 'kept', createdAt: 1000 },
    ]);
  });

  it('reads notes saved by an earlier version of the app', async () => {
    const saved = JSON.stringify([{ id: 'a', text: 'from v1', createdAt: 5 }]);
    const { repo } = setup({ [NOTES_KEY]: saved });
    const r = await repo.list();
    expect(r.ok && r.value.map(n => n.text)).toEqual(['from v1']);
  });

  it('rejects empty and too long notes without saving', async () => {
    const { repo, store } = setup();
    expect(await repo.add('   ')).toMatchObject({
      ok: false,
      error: { kind: 'invalid' },
    });
    expect(await repo.add('x'.repeat(MAX_NOTE_LENGTH + 1))).toMatchObject({
      ok: false,
      error: { kind: 'invalid' },
    });
    expect(await store.getItem(NOTES_KEY)).toBeNull();
  });

  it('removes a note by id', async () => {
    const { repo } = setup();
    await repo.add('a');
    await repo.add('b');
    await repo.remove('id1');
    const r = await repo.list();
    expect(r.ok && r.value.map(n => n.id)).toEqual(['id2']);
  });

  it('skips malformed entries and logs them', async () => {
    const warn = jest.fn();
    const saved = JSON.stringify([
      { id: 'a', text: 'good', createdAt: 1 },
      { id: 2 },
    ]);
    const { repo } = setup({ [NOTES_KEY]: saved }, { warn, error: jest.fn() });
    const r = await repo.list();
    expect(r.ok && r.value.map(n => n.id)).toEqual(['a']);
    expect(warn).toHaveBeenCalledWith('notes: skipping malformed entry', {
      id: 2,
    });
  });

  it('treats corrupt JSON as empty instead of crashing', async () => {
    const { repo } = setup({ [NOTES_KEY]: '{not json' });
    expect(await repo.list()).toEqual({ ok: true, value: [] });
  });

  it('returns a storage error when the store fails', async () => {
    const broken: KeyValueStore = {
      getItem: () => Promise.reject(new Error('io')),
      setItem: () => Promise.reject(new Error('io')),
      removeItem: () => Promise.reject(new Error('io')),
    };
    const repo = createNotesRepository(broken, silentLogger);
    expect(await repo.list()).toMatchObject({
      ok: false,
      error: { kind: 'storage' },
    });
    expect(await repo.add('x')).toMatchObject({
      ok: false,
      error: { kind: 'storage' },
    });
  });
});
