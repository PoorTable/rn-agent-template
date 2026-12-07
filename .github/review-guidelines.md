# PR review guidelines

The Claude review in `.github/workflows/ci.yml` follows this file. Edit it to change what the review
looks for; no workflow change needed. Project facts (architecture, build setup, product rules) are in
`CLAUDE.md`.

Your result also drives the agent loop: blocker and should-fix findings become review threads that
block an automatic merge until they're resolved, and a High risk stops the merge for the owner. The
judge raises risk to High on its own for what it can recognize without a model (`.github/`, `CLAUDE.md`,
native code under `ios/` and `android/`, `Info.plist`/entitlements/`AndroidManifest.xml`, the Xcode
project, `Podfile`, Gradle setup, R8 rules, Metro/Babel config, release tooling, new npm dependencies,
lockfiles, `patches/`, version/id/signing lines, Dependabot majors, fewer or skipped tests, diffs over
400 lines outside tests); the rest of the rubric is yours to apply. Don't lower your risk because the
judge may raise it: judge the change yourself.

## Severity

- **blocker**: will break users, data or the release. Must be fixed before merge.
- **should-fix**: a real defect or a design problem that will cost later. Fix now unless there's a reason.
- **consider**: a worthwhile improvement; fine to skip.

Don't raise formatting, naming taste or anything ESLint or Prettier would catch.

## Risk rubric

- **Low**: docs, tests, refactors with no behavior change and good test coverage, isolated UI tweaks.
- **Medium**: new behavior in one layer, dependency minor/patch bumps, new screens, changes to error
  handling, anything without tests that touches data code.
- **High**: anything on this list:
  - Persisted data: storage keys or stored formats (see `src/data/`) changed without a migration:
    existing installs lose data or crash on upgrade.
  - Anything that only shows on one platform: `Platform.OS`/`Platform.select` branches, `.ios.tsx` /
    `.android.tsx` files, native modules, permissions.
  - Native code and native configuration: `ios/`, `android/`, `Info.plist`, entitlements, privacy
    manifest, `AndroidManifest.xml` (permissions, exported components), Gradle and Podfile changes.
  - New dependencies, especially ones with native code (they need `pod install` and a native rebuild,
    and break over-the-air JS-only updates).
  - Secrets or API keys in JS, `app.json` or native resources: everything in the bundle ships to users.
  - Background work, network or polling that costs battery or data.
  - React Native or React version changes, Metro/Babel config, Hermes or New Architecture flags.
  - Release signing, `version`/`buildNumber` in `package.json`, bundle id/applicationId, CI workflows,
    `CLAUDE.md` (it steers the agents and this review).

## TypeScript

- No `any`, non-null assertions (`!`) or `as` casts that hide a real `undefined`/`null` at runtime;
  narrow instead. `@ts-ignore`/`@ts-expect-error` need a reason.
- Discriminated unions with exhaustive `switch` (a `never` check) over boolean flags.
- No floating promises: every promise is awaited, returned or has an error path; no swallowed `catch {}`.
- Immutable updates of state; no mutation of props or state objects.

## React and hooks

- Rules of hooks; effect dependency arrays complete (no silenced `react-hooks/exhaustive-deps` without a
  reason).
- Effects clean up: subscriptions, listeners (`AppState`, `Keyboard`, `Linking`), timers and in-flight
  requests are cancelled on unmount; no `setState` after unmount.
- Stale closures in callbacks and effects; derived state computed, not duplicated into `useState`.
- `useMemo`/`useCallback`/`React.memo` where a list or a heavy child needs them, not everywhere.
- Stable `key`s on list items (never the index for lists that reorder).

## React Native

- Lists: `FlatList`/`SectionList` for anything that can grow, with `keyExtractor`; no `ScrollView` + `map`
  for unbounded data.
- Layout: safe areas (`react-native-safe-area-context`), keyboard avoidance on forms, small screens and
  large text (font scaling).
- Platform differences handled on both iOS and Android (shadows vs elevation, back button, permissions,
  `KeyboardAvoidingView` behavior).
- Accessibility: `accessibilityRole`, `accessibilityLabel` on icon-only controls, touch targets ≥ 44pt.
- Styles via `StyleSheet.create` and theme tokens (`src/theme/`); no inline style objects in hot lists.
- No heavy synchronous work on the JS thread during render or gestures.
- Every interactive element a Maestro flow uses has a `testID`.

## Architecture and patterns

- Layers: screens/components (`src/features/*`, `src/components/`) → hooks → data (`src/data/`).
  Components don't talk to storage or the network directly.
- Errors: no exceptions across layers. Data functions return `Result<T, DataError>` (`src/core/result.ts`)
  and catch at the boundary; UI renders the error state. Don't `throw` from data code.
- Dependencies are passed in (a store or client argument, React context) where tests need a fake;
  no module-level singletons that tests can't replace.
- SOLID and DRY within reason: no copy-paste of logic that already exists; don't add abstraction the
  change doesn't need.
- Logging through `src/core/logger.ts`, never bare `console.log` in app code.

## Tests

- New or changed behavior in data code and hooks has Jest tests; components with logic have React Native
  Testing Library tests (`@testing-library/react-native`), queried by role, text or `testID`.
- Tests check behavior, not implementation details; one reason to fail each. No snapshot-only tests for
  logic.
- Tests aren't weakened, skipped (`.skip`, `xit`), focused (`.only`) or deleted to make CI pass.
- Async tests await what they assert on (`findBy*`, `waitFor`); fake timers instead of real delays.
- A change to UI behavior (a `.tsx` file under `src/` outside `src/theme/`, or `App.tsx`) needs a Maestro
  flow in `.maestro/`. The judge adds that finding itself (`.github/scripts/ui-test-gap.sh`), so don't
  post a thread for a missing flow.
- Do judge the Maestro flows the PR does include: they select by `id:` (testID) rather than coordinates,
  wait with `extendedWaitUntil` instead of fixed sleeps, don't depend on network or on another flow's
  leftover state (`clearState` / `launchApp`), and pin the changed behavior on both platforms. A flow that
  can't fail is a finding.

## Out of scope

- Code the PR didn't change, unless the change makes it wrong.
- Generated code (`ios/Pods/`, build directories).
