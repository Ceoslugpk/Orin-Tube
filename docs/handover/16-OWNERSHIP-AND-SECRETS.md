# 16 · Ownership, access and secrets

What an incoming engineer needs to know about accounts and keys, and — more
importantly — what is **deliberately not** in this repository.

## 1 · Accounts and assets

| Asset | Owner | Notes |
|---|---|---|
| Source code | `github.com/Ceoslugpk/Orin-Tube` (user's account) | private; branches `main`, `r25`, `releases`, `archive/r31-main` |
| Release artefacts | `releases` branch of the same repo | RPM, deb, installers zip, links |
| App id | `dev.orin.orintube` | changing it breaks upgrades and the Android icon aliases |
| Store listings | none | the app is distributed as artefacts, not through a store, at this point |
| Domain / hosting | none | there is no server and no website in this repo |

No third-party service holds project data. SponsorBlock/DeArrow/RYD are called per
request with no key.

## 2 · Credentials that exist, and where they are NOT

| Credential | Reality |
|---|---|
| Git push key | `~/.ssh/orin_github` **on the build machine only**. Never in the repo, never in a doc. |
| Android release keystore | `android/key.properties` + the keystore itself; **not in the repo**. Without them a release build falls back to the debug key (`android/app/build.gradle.kts` says so). |
| Apple signing | none present; iOS/macOS builds here are unsigned. |
| YouTube cookies | the **user's** own, imported at runtime, stored in the app data dir, never in the repo, never logged. |
| Update feed | `Updates.feed` from `--dart-define=ORIN_RELEASE_FEED=…`; absent by default (`hasFeed == false`). |

If you are handed this project to continue: ask the owner for the push key and, if
you need signed Android releases, for the keystore — do not generate replacements,
because that changes the app's signature and breaks upgrades for existing installs.

## 3 · Secrets hygiene rules

1. No secret in `library.json`, in `docs/`, in a commit message, or in a test
   fixture.
2. Diagnostics must redact cookies and signed media URLs before showing anything.
3. Never paste a `Cookie:` header into an issue, a doc or a commit.
4. `.gitignore` covers `android/key.properties`; verify before adding files with
   `git status` after any build.

## 4 · What "private" means technically

- No analytics, no telemetry, no crash upload, no account, no device identifier.
- Network traffic goes to YouTube and, only if the user enables them, SponsorBlock,
  DeArrow and RYD.
- The only data that leaves the device is the requests required to fetch what the UI
  is showing.
- Anything that would change this must be raised with the user before it is built —
  it contradicts the product's one-line description.

## 5 · Handover checklist for the next owner

- [ ] Push access to the repo confirmed; `git ls-remote` shows all four refs.
- [ ] `flutter analyze lib` clean and `flutter test` at baseline on a fresh clone.
- [ ] `packaging/linux/make-release.sh` produces an RPM locally.
- [ ] The `releases` branch links still resolve.
- [ ] Read `01-PROJECT-STATE.md` §6 (unverifiable claims) and §7 (reporting format)
      before sending the user anything.
- [ ] Confirm the current round's open items in `14-KNOWN-ISSUES.md` §C.
