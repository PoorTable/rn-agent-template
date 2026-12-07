# GitHub Actions

## Setting up a new repo

1. Create the repo from the template, clone it, and run
   `scripts/init-template.sh --repo <owner/name> --name <AppName> --bundle-id <com.company.app>`
   (renames the app and the Xcode project, sets the bundle id, and points the workflows' remote actions,
   `PoorTable/rn-agent-template/.github/actions/...@main`, at the new repo). Commit and push to `main`.
2. Secrets (Settings → Secrets and variables → Actions): `CLAUDE_CODE_OAUTH_TOKEN` and `MERGE_TOKEN` for
   the loop; the release secrets when you're ready to ship (table under [Secrets](#secrets)). Add
   `CLAUDE_CODE_OAUTH_TOKEN` to the **Dependabot** secrets too.
3. Install the Claude GitHub App on the repo (`/install-github-app` in Claude Code).
4. Labels: `.github/scripts/create-labels.sh`.
5. Ruleset on `main` ("main: CI must pass"): require `lint`, `unit-tests`, `android` and `ios`.
   For releases, add a write deploy key `release-version-bump`, allow it to bypass the ruleset, and
   put its private key in `RELEASE_BUMP_DEPLOY_KEY`.
6. Turn the loop on gradually with the repo variable `AGENT_LOOP_MODE`: `comment` first (the judge only
   says what it would do), then `fix`, then `merge` (see [Agent loop](#agent-loop)).

## Workflows

| Workflow | Trigger | What it does |
|---|---|---|
| `ci.yml` (**CI**) | PRs, push to `main`, called by `release.yml` | `lint` (TypeScript, ESLint, Prettier), `unit-tests` (Jest + React Native Testing Library; uploads `test-results`), `android` (release-JS `e2e` APK on an API 34 emulator with KVM, then every Maestro flow in `.maestro/`; uploads `e2e-android-results`) and `ios` (Release simulator build on macOS, then the same Maestro flows; uploads `e2e-ios-results`) in parallel, all four required; on PRs from this repo, a `review` job runs Claude after them |
| `agent-issue.yml` | Owner opens an issue, or adds `auto-fix`; or dispatched (by the drip) | Agent loop: Claude turns the issue into a fix PR, or declines with `needs-human` |
| `agent-issue-drip.yml` | Daily 06:00 UTC, an agent PR closed, manual, or `workflow_call` | Agent loop: dispatches `agent-issue.yml` for queued weekly-review bundle issues while agent slots are free; closes a bundle as not planned when its agent PR was closed unmerged |
| `agent-judge.yml` | CI finished on a PR, or manual | Agent loop: merges the PR, starts a fix round, or hands it to the owner (rules, no model) |
| `agent-pr-fix.yml` | Dispatched by the judge, by `agent-events.yml`, or by hand | Agent loop: Claude fixes open review threads, failed CI and conflicts on the PR branch |
| `agent-events.yml` | Owner removes `hold`/`needs-human` from an in-scope PR (job `judge`), or submits "Request changes" on one (job `fix`) | Only dispatches: `agent-judge.yml` for the PR, or `agent-pr-fix.yml` with `reason=owner-review`, so the jobs with secrets run from main, not the PR's merge ref |
| `weekly-review.yml` | Saturdays 04:00 UTC, or manual | Weekly project review: five read-only Claude angles and a triage file bundle issues for the agent loop (`weekly-review` + `queued`), held-back issues for the owner and a summary; then runs the drip |
| `agent-audit.yml` | Mondays 05:00 UTC, or manual | Weekly audit of the agent loop: metrics, a re-review of every PR it merged by itself, anomalies; posts issues labeled `agent-audit` |
| `review-eval.yml` | Weekly (Sunday), or manual | Runs the review prompt on seeded-bug patches and scores the results (no model in the scoring) |
| `claude.yml` | `@claude` in issues, PR comments, reviews, by someone with write access | Claude answers, investigates or opens a fix PR |
| `release.yml` | Manual | Runs CI on main HEAD (skipped when `unit-tests`, `android` and `ios` already passed on that commit), writes release notes in a read-only job (Claude, or your input), builds a signed AAB and uploads it to Google Play, and/or builds a signed IPA with fastlane and uploads it to TestFlight; then tags `version` and bumps the patch version and `buildNumber` in `package.json` on main |
| `lint.yml` (**Lint automation**) | PRs and pushes to `main` that change `.github/` | `actionlint` (with shellcheck on `run:` blocks), `zizmor` (Actions security audit, settings in `zizmor.yml`), shellcheck on `.github/scripts/` (tests included), the judge's decision tests, the weekly-review tests (`tests/test-weekly-review.sh`), the review-eval scoring tests and patch check, Python syntax check. Not a required check |

Environment setup (Node from `.nvmrc` with the npm cache and `npm ci --ignore-scripts`; optionally JDK 17,
the Android SDK and the Gradle cache, or Ruby/Bundler and CocoaPods with the Pods cache) lives in one
composite action, `.github/actions/setup-rn-env`, used by every workflow that runs npm, Gradle or Xcode.
No build input is secret: the app must not read secrets at build time (anything in the JS bundle,
`app.json`, `Info.plist` or Android resources ships to users), which is why CI can share its caches.

**Caches.** npm's cache is keyed on `package-lock.json`. Only runs on main save the Gradle cache; PR runs,
forks included, restore it read-only. The release job doesn't save it. The Pods cache is keyed on
`Podfile.lock` and the npm lockfile.

**macOS minutes.** The `ios` job runs on `macos-15`. On a public repo that's free; on a private one
macOS minutes are billed at 10x the Linux rate, so a busy agent loop costs real money there. To trim it,
run `ios` only on pushes to main and PRs labeled `ios` (and drop it from `CI_REQUIRED_JOBS` in
`lib.sh` and the ruleset), or run the Maestro flows on Android only.

**What runs from main, not from the PR.** The Claude App token can't push `.github/workflows/`, but it
can push `.github/scripts/` and `.github/actions/`. So jobs that hold a write token never run those from
the PR (or from the agent's edits mid-run):
- the review and the fix agent run their scripts (`pr-threads.sh`, `review-record.sh`,
  `review-summary.sh`, `pr-fix-finish.sh`, `post-suggestions.py`) from a copy of main's
  `.github/scripts/` made by the remote action `…/.github/actions/agent-prep@main` (step "Load main's
  scripts and schema"; path in `MAIN_SCRIPTS`). A change to them is used by the review of the PR that
  makes it only after it merges;
- the transcript action `.github/actions/claude-transcript` is used remotely,
  `PoorTable/rn-agent-template/.github/actions/claude-transcript@main`, so the action and the
  `redact.sh` it runs are downloaded from main when the job starts. A change to either takes effect only
  once merged;
- `setup-rn-env` is used remotely (`…/.github/actions/setup-rn-env@main`) by the jobs that
  check out PR code with a write token: the fix agent (PR branch) and `claude.yml` (merge ref on review
  events). `ci.yml`'s `lint`/`unit-tests`/`android`/`ios` use the local copy on purpose, so a PR that changes the action
  is tested with its change (they hold a read-only token);
- `agent-issue-drip.yml` runs `agent-issue-drip.sh` from main via `agent-prep` (`scripts: "true"`) with no
  checkout, so a PR's edits to the script never run with its write token;
- `weekly-review.yml`'s `publish` job (`issues: write`) runs `weekly-review-publish.sh` the same way (main's
  copy, no checkout, no model). Its `angle` and `triage` jobs run Claude with `contents: read` only and
  pass claude-code-action that read-only `GITHUB_TOKEN`, so no write token is ever minted for them;
- `GH_TOKEN` is set only on the steps that call `gh`, never on the Claude step: `npm run`, `npx` and
  `git` (scripts, aliases) can run any command, so a `--allowedTools` list isn't a sandbox. claude-code-action
  brings its own token for pushing;
- those jobs check out with `persist-credentials: false`: `actions/checkout` otherwise keeps the job's
  `GITHUB_TOKEN` in a git credentials file that claude-code-action doesn't remove, so Claude's pushes go
  out as `github-actions[bot]` (their PR runs wait for approval) and the code Claude runs can read the token;
- workflows triggered by comments or labels put `concurrency` on the job, not the workflow: GitHub keeps
  one pending run per group, so a run skipped by `if` in a workflow-level group would cancel a queued one;
- the judge runs from main via `workflow_run`, the fix agent only via `workflow_dispatch` (also for
  owner reviews), and the review reads main's `CLAUDE.md` and `review-guidelines.md`;
- the agents' structured-output schemas live in `.github/schemas/` and come from main through the same
  `agent-prep` action (`with: schema: <name>`, output `steps.prep.outputs.schema`). It fails on a
  missing or invalid schema, and `lint.yml` checks they are valid JSON without single quotes (they go
  inside `'…'` in `claude_args`).

A remote action is downloaded with its whole repo at main, which is why `agent-prep` and
`claude-transcript` read main's `.github/scripts/` and `.github/schemas/` from `$GITHUB_ACTION_PATH/../..`.
A PR that adds or renames such an action can't use it in its own run (it isn't on main yet).

## Threat model

Who can do what, and what stops it. The repo is public; the loop merges without the owner.

| Actor | Can | Stopped by |
|---|---|---|
| Outsider | Open issues/PRs, comment, reply on threads, fork PRs | Agents and the review read only text by the owner, `claude[bot]`, `github-actions[bot]`; fork PRs get no secrets, no review, no judge; marker comments are checked for author |
| Dependabot | Version bumps; its PR code runs in CI | Majors and `github-actions` updates go to the owner; no fix rounds on its PRs; 7-day cooldown |
| A misled agent (prompt injection via an issue, a dependency, code comments) | Push to `claude/*` and other unprotected branches with the Claude App token; write code that runs in CI | App token can't push `.github/workflows/` or bypass the ruleset; jobs with a write token run main's scripts; the judge reads CI from the run's jobs and trusts the review artifact only with its digest; path floor and quality gates send risky diffs to the owner; merge cap, round caps, daily Claude budget |
| PR code in `lint`/`unit-tests`/`android`/`ios` | Run anything on the runner with a read-only token (and the job's runtime token, which a process can read from memory) | Can't write comments, so it can't fake the review digest; check runs by name aren't trusted; the cache is written by main only |

| Token | Where | Power |
|---|---|---|
| `GITHUB_TOKEN` | Every job, scoped per job (`permissions: {}` at the top) | Read code; labels, comments, dispatch where granted; never set on a Claude step |
| Claude App token | Minted by claude-code-action in the issue/fix/`@claude` jobs; not in the review, weekly-review or eval jobs (they pass `github_token`) | Push branches (not workflows), open PRs; can't bypass the ruleset |
| `MERGE_TOKEN` (owner PAT) | `agent-judge.yml` only, which runs from main and no PR code | Merge and update branches; bypasses the ruleset, so the judge checks CI itself |
| `RELEASE_BUMP_DEPLOY_KEY` | `release.yml` bump job | Push the version bump to main |

## Action pinning

Third-party actions that run with secrets or write tokens (`anthropics/claude-code-action`,
`r0adkll/upload-google-play`, `dorny/test-reporter`, `android-actions/setup-android`,
`reactivecircus/android-emulator-runner`, `ruby/setup-ruby`) are pinned to a
commit SHA with a `# vX.Y.Z` comment, so a moved or compromised tag can't change what runs. Dependabot
updates the SHA and the comment together (weekly, 7-day cooldown). GitHub's own `actions/*` and
`gradle/actions` stay on major tags. When adding a third-party action, pin it the same way:
`gh api repos/<owner>/<repo>/commits/<tag> --jq .sha`. `zizmor` in `lint.yml` enforces this policy
(`zizmor.yml`), along with persisted checkout credentials, template injection and dangerous triggers;
every exception there says why.

**`android-actions/setup-android`** must stay at v4 or later: v3 tries to install the `tools` SDK
package by default, Google no longer serves it, and the step fails.

## Releasing

One version for both platforms lives in `package.json`: `version` (MAJOR.MINOR.PATCH, Android
`versionName` / iOS `CFBundleShortVersionString`) and `buildNumber` (Android `versionCode` / iOS
`CFBundleVersion`). `android/app/build.gradle` reads them; the iOS build passes them to `xcodebuild`.

`release.yml` (manual dispatch: platforms, track, status, optional notes) pins main HEAD, then:

- **Android** (`ubuntu-latest`): `./gradlew :app:bundleRelease` signed with the `RELEASE_*` secrets
  (env vars read in `android/app/build.gradle`), verified with `jarsigner`, uploaded to the chosen Play
  track. Use status `draft` while the Play listing has never been published.
- **iOS** (`macos-15`): `bundle exec fastlane ios release` (`ios/fastlane/Fastfile`): a temporary
  keychain with the distribution certificate, the App Store provisioning profile (the bundle id and
  team come from the profile), a Release archive, and an upload to TestFlight with the notes as "What
  to Test". Submitting a build for App Store review stays a manual step in App Store Connect.
- **Tag** `version` on the release commit once every selected platform uploaded, then **bump** the patch
  version and `buildNumber` on main with the deploy key.

**Bump `version` in `package.json` on main first** if the next release is a minor or major: the run
fails early if the tag already exists on another commit. `buildNumber` only ever goes up.

## Required checks

`main` has a ruleset ("main: CI must pass") that requires `lint`, `unit-tests`, `android` and `ios` to pass before a PR
can merge. The judge checks the same four itself (`CI_REQUIRED_JOBS` in `lib.sh`), because `MERGE_TOKEN` bypasses the ruleset. Admins and deploy keys can bypass it. The release version bump pushes to `main` with the
write deploy key `release-version-bump` (private key in `RELEASE_BUMP_DEPLOY_KEY`); `GITHUB_TOKEN`
can't bypass rulesets on a personal repo.

**Docs-only PRs skip the build.** A `changes` job lists the PR's files. When every one is Markdown,
under `design/`, an `.excalidraw` file, `.gitignore`/`LICENSE`, or under `.github/` (except
`workflows/ci.yml` and `actions/`), `lint`, `unit-tests`, `android` and `ios` still run and report success, but skip
their steps, and the review is told the build was skipped. The review still runs: the judge
never merges without one. Pushes to `main` and release runs always build. Any doubt (API error, empty
list, `changes` failed) means a full build. Classification: the `case` in `ci.yml`'s `changes` job.

## PR review

The `review` job posts one **Claude review** comment per PR and edits it on every push:
summary, risk level (Low/Medium/High) with reasons, CI result, and findings grouped by TypeScript/React,
React Native/iOS/Android, architecture and tests. Every blocker or should-fix finding is also posted
as a review thread (on the line, or on the file when no changed line fits). On the next push the
review re-checks the open threads: the ones that are fixed, or whose reply holds up, get a
"Resolved: …" reply; the rest stay open and aren't posted again. A thread counts as closed when it's
resolved on GitHub or its latest trusted reply starts with "Resolved:" (`GITHUB_TOKEN` can't resolve
threads in the UI, so the reply is the record). To reopen one, reply on it with why it isn't fixed. Only threads and
replies by the owner, `claude[bot]` and `github-actions[bot]` count. The review also uploads its
result as the `review-<attempt>` artifact for the agent judge, and writes the artifact's sha256 into a
hidden `review-digest` line of its summary comment. The judge uses the artifact only when the hash
matches and the `review` job succeeded: the build and test jobs run PR code and could upload an
artifact with the same name, but only the review job can write comments.

The review job passes its own `GITHUB_TOKEN` to claude-code-action (`github_token`), so no Claude App
token, which could push, exists in the job that reads the most untrusted text.

What it checks and how it rates risk is in [`review-guidelines.md`](review-guidelines.md). Edit that file
to change the review; the workflow doesn't need to change. It's skipped for draft PRs, fork PRs and bot
PRs, except Claude's PRs (`claude[bot]`) and Dependabot's, which get checks and a review like any other PR.

## Fork PRs

Forks don't get secrets. `lint`, `unit-tests`, `android` and `ios` still run (no build input is secret).
The review and the test report checks are skipped.

## Dependabot

[`dependabot.yml`](dependabot.yml) opens update PRs every Monday: one grouped PR for all npm minor and
patch updates, one PR per npm major update, a monthly Bundler group (CocoaPods, fastlane), and one
grouped PR for GitHub Actions (workflows and the composite actions). React Native and its tightly
coupled packages (`react`, `@react-native/*`, the community CLI, `test-renderer`) are ignored: an RN
upgrade changes native files under `ios/` and `android/` (follow the React Native Upgrade Helper) and is
the owner's job. Runs started by Dependabot get the **Dependabot secrets** (a separate store), not the
Actions secrets: `CLAUDE_CODE_OAUTH_TOKEN` must be added there too, or the review can't run. The test
report checks are skipped for them.

In the agent loop: major updates go straight to the owner; `github-actions` updates change workflows,
so they're High risk and go to the owner too; minor/patch npm groups are merged when clean (the
judge's lockfile and `package.json` rules don't apply to Dependabot's PRs). There are no fix rounds on
Dependabot PRs (a round would run the new dependency's code next to a push token): a red one goes to
the owner, who can submit "Request changes" to start the fix agent anyway.

Packages with native code often need a newer React Native, so a red CI on a Dependabot PR usually means
it waits for an RN upgrade, not a broken library.

## Secrets

| Secret | Used by | Content |
|---|---|---|
| `CLAUDE_CODE_OAUTH_TOKEN` | review, `claude.yml`, agent loop, release notes, review eval | Claude Code OAuth token (`claude setup-token`) |
| `MERGE_TOKEN` | `agent-judge.yml` (merge, update branch) | Owner's fine-grained PAT: this repo only, Contents and Pull requests read/write. Events from it start workflows, so CI runs on main after an auto-merge. The judge opens an issue 14 days before it expires |
| `RELEASE_KEYSTORE_BASE64`, `RELEASE_KEYSTORE_PASSWORD`, `RELEASE_KEY_ALIAS`, `RELEASE_KEY_PASSWORD` | `release.yml` (Android) | Upload keystore (base64) and its credentials |
| `PLAY_SERVICE_ACCOUNT_JSON` | `release.yml` (Android) | Google Play service account key |
| `IOS_DIST_CERT_P12_BASE64`, `IOS_DIST_CERT_PASSWORD` | `release.yml` (iOS) | Apple Distribution certificate exported as .p12 (base64) and its password |
| `IOS_PROVISIONING_PROFILE_BASE64` | `release.yml` (iOS) | App Store provisioning profile for the bundle id (base64) |
| `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8_BASE64` | `release.yml` (iOS) | App Store Connect API key (App Manager role) and its .p8 (base64) |
| `RELEASE_BUMP_DEPLOY_KEY` | `release.yml` (bump-version) | Private key of the write deploy key `release-version-bump` |

Optional repo variable `APP_DISPLAY_NAME`: the app name Claude uses in release notes (default: the repo name).

## Agent loop

Takes work from "issue opened" to "merged on main" without the owner, only for work the owner
started or approved, and hands off with `needs-human` when it can't finish.

```
issue (owner's, or labeled auto-fix) ─▶ agent-issue ─▶ PR (claude/issue-<n>, label agent)
PR (owner's, claude[bot]'s, Dependabot's) ─▶ CI: lint, unit-tests, android, ios, review ─▶ agent-judge
agent-judge ─▶ merge │ update branch (re-runs CI) │ agent-pr-fix (push re-runs CI) │ needs-human
```

**Mode.** Repo variable `AGENT_LOOP_MODE` (Settings → Secrets and variables → Actions → Variables):

| Mode | Issue agent | Judge | Fix agent |
|---|---|---|---|
| `off` or unset | off | off | off |
| `comment` | on | posts its decision only | off |
| `fix` | on | starts fix rounds and hand-offs; "would merge" instead of merging | on |
| `merge` | on | full: merges | on |

Optional repo variable `AGENT_DAILY_CLAUDE_RUNS` (default 40): the daily Claude budget (below).

**Judge rules** (`.github/scripts/agent-judge.sh`, in order). It keeps one "Agent judge" comment per PR
with its decision and the facts behind it.

1. Skip: closed, draft, fork, author not the owner/`claude[bot]`/`dependabot[bot]`, labeled `hold` or
   `needs-human`, CI not finished, or the owner's "Request changes" is on the current head. CI status
   comes from the jobs of the head's CI run (`ci_jobs` in `lib.sh`), not from check runs by name, which
   any token with `checks: write` could create.
2. No valid review result for the current head → wait. Nothing is merged or fixed without one. Valid
   means: the `review` job succeeded, the artifact is for this head and PR, and its sha256 matches the
   `review-digest` in the review's summary comment.
   A PR that changes `.github/workflows/` gets a review too: the review job passes `github_token`, and
   claude-code-action's "workflow must match main" refusal only applies when it mints a Claude App
   token. If such a PR still has no review result, it's handed off instead of waiting. (Its risk is
   High by path anyway.)
3. Risk = the review's risk, raised to High without a model by:
   - paths: `.github/**`, `CLAUDE.md`, native code under `ios/` and `android/`, `AndroidManifest.xml`,
     `Info.plist`/entitlements/privacy manifest, the Xcode project and schemes, `Podfile`(`.lock`),
     Gradle setup (wrapper, `settings.gradle`, `gradle.properties`, root `build.gradle`), R8 rules,
     Metro/Babel/RN config, `app.json`, `index.js`, release tooling (fastlane, `Gemfile`), `patches/`,
     version/id/signing lines in `android/app/build.gradle`, a Dependabot major update;
   - supply chain: a new dependency or a `version`/`engines`/`overrides` change in `package.json`, a
     lockfile or `.npmrc` (except Dependabot's minor/patch PRs), or a `build.gradle` that adds a
     dependency, plugin or repository;
   - quality gates: fewer `it`/`test` calls than before, a deleted test file or Maestro flow, a new
     `.skip`/`.only`/`xit`/optional Maestro step, or more than `DIFF_LIMIT` (400) changed lines outside
     tests and Markdown.
4. Open findings = unresolved blocking threads (bot findings, and owner threads from "Request changes")
   plus findings the review couldn't post as a thread.
5. Dependabot major → hand off. Not clean and changes `.github/workflows/` → hand off, and start
   the fix agent in **suggest mode**: the Claude App token can't push workflow files, so the agent
   edits without committing and `.github/scripts/post-suggestions.py` posts its edits as one-click
   suggested changes on the PR. Edits outside the PR's diff go in one comment to apply by hand.
   Commit them with "Commit suggestion" (or batch them into one commit).
6. CI failed with an infrastructure-looking log on the first attempt → re-run the failed jobs once
   (`looks_flaky` in `lib.sh`).
7. Clean (CI green, no open findings, mergeable) and not High: behind main → update the branch with
   `MERGE_TOKEN` (CI runs again); else merge (merge commit, `--match-head-commit`, deletes `claude/*`
   branches), unless 4 PRs were auto-merged in the last 24 h (`MERGE_CAP`) → hand off.
8. Clean but High → hand off ("waiting for you").
9. Not clean → next fix round (`fix-round-N` label, cap 3), or hand off at the cap. Dependabot PRs get
   no rounds: hand off.

A hand-off adds `needs-human` to the PR and its "Fixes #n" issue, assigns the owner and says why.

**Main is not fixed automatically.** Every PR needs `lint`, `unit-tests`, `android` and `ios`
green before it merges, so main should stay green. If CI on main fails anyway, nothing reacts by
itself: the weekly audit reports it, and the owner fixes or reverts.

**Daily Claude budget.** Every Claude run uploads a transcript artifact, so the loop counts those of the
last 24 h across all workflows (`claude_runs_24h` in `lib.sh`). At `AGENT_DAILY_CLAUDE_RUNS` (repo
variable, default 40) the automated starts stop: judge fix rounds and suggest runs hand the PR off,
drip dispatches put the bundle back in the queue. The
owner's own requests (opening an issue, `auto-fix`, "Request changes", manual dispatch, `@claude`) always run.

**Weekly-review bundles and the drip.** `agent-issue.yml` also runs on dispatch
(`gh workflow run agent-issue.yml -f issue=<n>`). The gate accepts a dispatched issue only if it is a
`weekly-review` issue filed by `github-actions[bot]`, the owner's, or labeled `auto-fix`; otherwise
it stops. The weekly review files bundles labeled `weekly-review` and `queued` instead of
starting the agent on all of them. `agent-issue-drip.yml` (daily, when an agent PR closes, or
manual) dispatches the oldest queued bundles into the free slots: 3 minus open `agent` PRs minus
active (queued or in progress) `agent-issue.yml` runs. It removes `queued` first, then waits (up to
60 s, then a warning) until its dispatched runs show in the run list, so the next drip counts them.
If the agent loop is full when a dispatched bundle's run starts, the gate puts `queued` back (no
comment); the cap backstop only applies once the PRs exist, which is why the drip counts runs. Other
dispatch stops (issue closed, `needs-human`, a PR already open, `@claude`, not eligible) don't re-add
`queued`. Dispatch needs `AGENT_LOOP_MODE` `comment`/`fix`/`merge`; rejection runs in every mode. If
the loop was turned off while a bundle was dispatched, re-add `queued` after turning it back on.
When a bundle's agent PR is closed without merging, the drip closes the issue as not planned; a PR
closed by `GITHUB_TOKEN` fires no event, so that case isn't auto-rejected. Re-queue a bundle: reopen
a rejected one first, then add `queued`.

**Labels** (create them once with `.github/scripts/create-labels.sh`):

| Label | Meaning |
|---|---|
| `auto-fix` | Owner approves an issue for the agent (needed for issues not opened by the owner) |
| `agent` | PR opened by the issue agent (at most 3 open; further issues get a "queued" comment) |
| `weekly-review` | Issue filed by the weekly project review (a bundle for the agent) |
| `weekly-review-summary` | The weekly review's summary issue |
| `queued` | Weekly-review bundle waiting for a free agent slot; the drip removes it on dispatch |
| `fix-round-1` … `fix-round-3` | Fix rounds done on the PR |
| `needs-human` | The loop stopped; the owner must act |
| `hold` | Owner's stop switch for one PR |

**Owner controls**

- Stop everything: set `AGENT_LOOP_MODE` to `off`. Stop one PR: add `hold`.
- Ask for changes on a Claude or Dependabot PR: submit "Request changes". `agent-events.yml` (job `fix`)
  starts the fix agent at once (no round, ignores the cap, clears `needs-human`). On your own PRs, comment `@claude …` instead.
- Re-run the judge on a PR: remove `needs-human` or `hold` (`agent-events.yml`, job `judge`, runs the
  judge for you; a High-risk PR is handed off again, so merge it yourself), or
  `gh workflow run agent-judge.yml -f pr=<n>` (add `-f force=true` to decide again on the same
  review result; remove `fix-round-*` labels to give more rounds).
- Ask for suggestions on a workflow PR again (for example after your own push):
  `gh workflow run agent-pr-fix.yml -f pr=<n> -f reason=suggest`.
- Retry a declined issue: remove `needs-human` and `auto-fix`, then add `auto-fix` again.

**Weekly audit** (`agent-audit.yml`). `.github/scripts/agent-audit-collect.sh` gathers the week:
runs of the agent workflows and CI (with Claude cost), in-scope PRs with the judge's
decision and the review's risk, the diff and threads of every PR the loop merged by itself, open
hand-offs, stuck PRs, CI on main, reverts and `MERGE_TOKEN` expiry. The metrics come from this
script, not from the model. Claude then re-reviews each loop-merged PR and looks for anomalies
(failed or long runs, round caps, avoidable hand-offs, CI failures on main, cost outliers, loop bugs).
`.github/scripts/agent-audit-publish.sh` posts:

- one summary issue, "Agent loop audit: <from> – <to>" (metrics table and analysis); the previous
  summary is closed. The table starts with the **outcome** rows, the ones that say whether the loop is
  worth it: bot PRs merged (by the loop alone vs. by the owner), and Claude cost per loop merge;
- one `[audit] …` issue per finding (high/medium/low), assigned to the owner. A finding that matches
  an open audit issue (same id) gets a "seen again" comment instead of a duplicate.

The issues are created with `GITHUB_TOKEN`, so they never start the issue agent; add `auto-fix` to
one to hand it to the loop. A week with no loop activity posts nothing. The collected data is kept as
the `agent-audit-data-<attempt>` artifact for 30 days. Run it now: `gh workflow run agent-audit.yml`
(add `-f days=14` for a longer window).

**Weekly review** (`weekly-review.yml`, Saturdays 04:00 UTC). Runs only while `AGENT_LOOP_MODE` is
`comment`/`fix`/`merge`. `prepare` (`weekly-review-collect.sh`, no model) counts free slots: `max_bundles`
(default 3) minus open weekly-review issues without `needs-human`; at 0 the run stops there. Five read-only
Claude runs then review the app (`src/`, `App.tsx`, tests, `.maestro/`, `package.json`, the native
projects) from one angle each: `correctness`, `performance`, `architecture`, `platform`, `tests`. A triage run merges duplicates, verifies
the findings, drops style nits and low confidence, and returns at most `slots` bundles (one agent PR
each), at most 3 held-back items (work the agent can't do: workflows, product decisions,
console settings, secrets, device checks) and next candidates. A failed angle doesn't stop the run.
`weekly-review-publish.sh` then files:

- one `[review] …` issue per bundle, labeled `weekly-review` + `queued`; the drip starts the agent on it
  (the workflow runs it once right away, unless publishing failed: then the daily drip does);
- one `[review] …` issue per held-back item, labeled `weekly-review` + `needs-human`, assigned to the owner.
  To hand one to the loop after deciding, remove `needs-human` and add `queued`;
- a summary issue "Weekly review: <date>" (label `weekly-review-summary`, assigned to the owner) with
  links, next candidates and missing angles; it closes the previous one. Its hidden commit marker tells
  the next review what changed since (context only: every review covers the whole project). A week that
  files nothing posts nothing. An invalid or failed triage posts a summary saying there was no result
  (listing the missing angles), without the commit marker.

Dedupe: issue bodies carry hidden bundle and finding ids. The triage reuses the ids of known issues,
and the publisher drops anything whose id or finding ids match an open issue or one rejected (closed as
not planned, or closed while labeled `needs-human`) in the last 90 days, and duplicates within one
triage. Re-running publish is safe (it re-checks existing issues). Owner controls:

- Reject a bundle or held-back item: close it as not planned (closing its agent PR unmerged does the same).
- Pause: add `hold` to a queued issue, or set the loop mode to `off` (the review then doesn't run).
- Re-queue: reopen it if closed, then add `queued`.
- Run now: `gh workflow run weekly-review.yml -f dry_run=true` prints what it would file (no issues, no
  drip); then `gh workflow run weekly-review.yml [-f max_bundles=3]`.

Artifacts (30 days): `weekly-review-input` (collected state), `weekly-review-angle-<angle>`,
`weekly-review-triage`; transcripts `claude-transcript-weekly-review-<angle>-<attempt>` and
`claude-transcript-weekly-review-triage-<attempt>`.

**Safety.** The repo is public, so only text by the owner, `claude[bot]` and `github-actions[bot]`
reaches an agent or the review; Dependabot release notes are marked untrusted. The judge runs from
main (`workflow_run`), never runs PR code, and is the only place `MERGE_TOKEN` is used. The owner's PAT
bypasses the ruleset, so the judge checks `lint`, `unit-tests`, `android` and `ios` itself.

## Review eval

`review-eval.yml` checks the review against known answers. Each case in `.github/evals/review/` is a
patch on the base commit in `cases.json` with a seeded problem (a storage key change without a
migration, a storage failure swallowed into an empty list, an `AppState` listener that is never removed,
a live API key in the JS bundle, a weakened test, list items keyed by index) or, for the control case,
none. `base: "root"` means the repo's first commit, which in a repo made from the template is the
template's code the patches were written against; once `src/` moves on, pin `base` to that first
commit's SHA so the patches keep applying (`lint.yml` checks they do). Each case runs the review prompt with
main's `CLAUDE.md` and guidelines, and `review-eval-score.sh` checks the risk and that a blocker or
should-fix finding lands on the right file (and none on the control). Results are in the run summary
and the `review-eval-<case>` artifacts.

It runs every Sunday (7 Claude runs). Run it by hand after changing `CLAUDE.md`,
`review-guidelines.md`, the cases or the review prompt in `ci.yml` (the eval prompt mirrors it; keep
them in step), or when the default model changes: `gh workflow run review-eval.yml`. It has no push
trigger because claude-code-action refuses push events. Add a case for every review miss the audit
finds: `git diff > .github/evals/review/<id>.patch` on the base commit, then an entry in `cases.json`.

## Debugging

`gh run list` and `gh run view <run-id> --log-failed`. Logs need auth.

The logs of a Claude step show only its final stats. To see what the agent actually did (files read,
commands run, their output), download the `claude-transcript-<job>-<attempt>` artifact of the run
(`gh run download <run-id> -n claude-transcript-review-1`). It's uploaded by every Claude run (the
review, the issue agent, the fix agent, `@claude`, the weekly review, the audit and the
review eval; the daily budget counts them) (action `.github/actions/claude-transcript`), kept for 7 days, and
run through main's `.github/scripts/redact.sh` first, because
anyone signed in to GitHub can download the artifacts of a public repo.

**Scripts.** The logic of the review's last steps, the fix agent's last step and the judge lives in
`.github/scripts/` (`review-record.sh`, `review-summary.sh`, `pr-fix-finish.sh`, `agent-judge.sh`),
not inline in the workflows, so it is shellchecked and can run locally. Shared lookups (latest CI run
for a commit, latest `review-N` artifact, marker comment, `looks_flaky`) and `act` are in `lib.sh`. With
`PRINT_ONLY=true` (`JUDGE_PRINT_ONLY=true` for the judge) a script reads from GitHub but prints the
commands that would change something instead of running them, e.g.

```bash
REPO=PoorTable/rn-agent-template OWNER=<your-login> MODE=merge JUDGE_PRINT_ONLY=true \
  .github/scripts/agent-judge.sh <pr>
```

**Judge tests.** `.github/scripts/tests/test-agent-judge.sh` runs the judge against fixtures, with
`tests/gh` (a fake `gh` that answers from JSON files) first on `PATH` and `JUDGE_PRINT_ONLY=true`,
and checks each case's decision (clean merge, update branch, path risk floor, supply chain, quality
gates, review digest, flaky re-run, fix rounds and cap, Dependabot, suggest mode, missing review, merge
cap, …). `lint.yml` runs it;
run it locally before changing the judge, and add a case for every new rule.
