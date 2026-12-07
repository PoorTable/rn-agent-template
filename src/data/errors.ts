export type DataError =
  | { readonly kind: 'storage'; readonly cause: unknown }
  | { readonly kind: 'invalid'; readonly message: string };

export const storageError = (cause: unknown): DataError => ({
  kind: 'storage',
  cause,
});

export function describeDataError(e: DataError): string {
  switch (e.kind) {
    case 'storage':
      return 'Could not read or save your notes.';
    case 'invalid':
      return e.message;
    default: {
      const never: never = e;
      return never;
    }
  }
}
