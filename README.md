# React Native agent-loop template

A bare React Native (TypeScript, iOS + Android) starter with a CI and Claude automation setup that
takes work from "issue opened" to "merged on main" by itself, with the owner in control of anything
risky:

- **CI**: TypeScript, ESLint, Prettier, Jest + React Native Testing Library, and Maestro end-to-end
  flows on an Android emulator and an iOS simulator, on every PR.
- **Claude PR review** on every PR: a summary comment with a risk rating, plus blocking findings as
  review threads that it re-checks on every push.
- **Agent loop**: an issue becomes an agent PR; a rules-only judge merges it when it's green, clean and
  not High risk, starts a fix round when it isn't (max 3), or hands it to you. High risk (native code,
  new dependencies, lockfiles, CI, version/signing, fewer or skipped tests, big diffs) always goes to
  you.
- **Weekly review**: five read-only Claude passes (correctness, performance, architecture, platform,
  tests) file a few verified, fixable issues for the loop; a weekly audit re-reviews what it merged.
- **Review eval**: seeded-bug patches score the reviewer every week.
- **Release**: one dispatch builds a signed AAB for Google Play and a signed IPA for TestFlight
  (fastlane), with Claude-written release notes; then tags and bumps the version.

Adapted from the agent-loop setup in
[deniotokiari/github-contribution-calendar](https://github.com/deniotokiari/github-contribution-calendar)
(native Android) to React Native.

## Use it

```bash
scripts/init-template.sh --repo <owner/name> --name <AppName> --bundle-id <com.company.app> --display-name "My App"
npm install
(cd ios && bundle install && bundle exec pod install)
npm run verify
npm run ios        # or: npm run android
```

Then follow [`.github/README.md`](.github/README.md#setting-up-a-new-repo) for secrets, labels, the
`main` ruleset and turning the loop on (`AGENT_LOOP_MODE`: `comment` → `fix` → `merge`).
[`CLAUDE.md`](CLAUDE.md) holds the project rules the agents and the review follow: add your product
facts there before turning the loop on.

## Why the workflows name this repo

Jobs that hold write tokens load main's copy of the scripts through remote actions
(`PoorTable/rn-agent-template/.github/actions/...@main`), so a PR can't change what runs next to the
token. In a repo created from this template, `init-template.sh --repo <owner/name>` points them at
the new repo; until then those jobs would load the template's scripts instead of your own.

## Layout

```
App.tsx, src/            the app (see CLAUDE.md, Architecture)
__tests__/               Jest tests
.maestro/                end-to-end flows (run on both platforms in CI)
ios/, android/           native projects (ios/fastlane: the iOS release lane)
scripts/                 init-template.sh, ios-build-simulator.sh
.github/                 workflows, the judge and helper scripts, schemas, review guidelines, evals
```
