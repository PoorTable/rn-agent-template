import { catching, err, flatMap, fold, map, ok } from '../src/core/result';

describe('Result', () => {
  it('maps and chains successes', () => {
    const r = flatMap(
      map(ok(2), n => n * 3),
      n => (n > 5 ? ok(`big ${n}`) : err('small')),
    );
    expect(r).toEqual(ok('big 6'));
  });

  it('passes failures through map and flatMap untouched', () => {
    const failed = err('boom');
    expect(map(failed, () => 1)).toBe(failed);
    expect(flatMap(failed, () => ok(1))).toBe(failed);
  });

  it('folds both branches', () => {
    expect(
      fold(
        ok(1),
        v => `ok ${v}`,
        e => `err ${e}`,
      ),
    ).toBe('ok 1');
    expect(
      fold(
        err('x'),
        v => `ok ${v}`,
        e => `err ${e}`,
      ),
    ).toBe('err x');
  });

  it('catching turns a rejection into a failure', async () => {
    const r = await catching(
      () => Promise.reject(new Error('disk full')),
      e => (e as Error).message,
    );
    expect(r).toEqual(err('disk full'));
  });
});
