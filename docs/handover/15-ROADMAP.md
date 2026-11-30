# 15 · Roadmap

What is next, in the order the user set. Nothing here is a licence to add features:
the project's standing instruction is **no work beyond what the user lists, in the
order given.**

## 1 · Immediate — finish round 35

| Step | Depends on |
|---|---|
| 1. User approves a logo (variant 1 presented; variant 2 held) | the user |
| 2. Icon masters for 6 platforms (§5 of `05-BRAND-AND-ICON.md`) | 1 |
| 3. `OrinMark` / splash mark updated to the approved master | 1 |
| 4. Version bump to `0.1.0+35` in all three places (already done for 35; re-check) | 2–3 |
| 5. `packaging/linux/make-release.sh` → RPM + deb | 2–4 |
| 6. Source zip from a fresh clone of `r25`, artefacts + links to `releases` | 5 |
| 7. Merge `r25` → `main`, report with `e:` lines and SHA-256s | 6 |

## 2 · Next round, when the user writes it

Expect the same shape as rounds 33–35: a list of visible defects, in their order,
each fixed in its own commit, verified on the release binary. Typical candidates
that the user has already touched on:

- Phone-only verification of what round 34/35 changed (background audio, splash,
  fullscreen on Android) — they test the APK; our job is to fix what they report.
- Icon and splash after approval, on every platform.
- Anything the user reports from the built artefacts. **Their reports outrank this
  document.**

## 3 · Deliberately not planned

| Idea | Why not |
|---|---|
| Accounts, sync, cloud library | The product is "no account, no tracking". A backup file is the intended mechanism. |
| Recommendation engine | The feed is YouTube's own; inventing one is a different product. |
| Comments, chat, live chat | Not requested; the comment shelf is read-only by design. |
| Multiple simultaneous players / video walls | D-02: one engine, one texture, on purpose. |
| Editor, upload, casting to arbitrary devices | Out of scope; Cast/PiP are the only remote surfaces. |
| A separate "lite" build | One binary, settings decide behaviour. |

## 4 · Refactors that are worth doing when there is slack

1. Split `lib/features/watch/watch_page.dart` (~3,300 lines) into page state, chrome,
   scrim and controls — no behaviour change, suite green before and after.
2. Add CI: `analyze lib`, `flutter test`, Linux release build on every push.
3. Regenerate `README.md` statistics from the tree instead of by hand.
4. Make `docs/handover/03-CODEMAP.md` a generated artefact (the script is already in
   that file) so it cannot drift.
5. Reduce the source-text assertions to the ones that actually encode a rule, and
   convert the rest to widget tests.

## 5 · Definition of a finished round

- Every item from the user's list is either fixed or explicitly reported as
  not-fixed with a reason.
- `flutter analyze lib` clean, `flutter test` at its known baseline (one network
  failure), release build, `tool/smoke-linux.sh` pass.
- One commit per file, pushed to `r25`, tree mirrored to `main`.
- Artefacts rebuilt if the round changed anything a user can install, with SHA-256s
  and links.
- The unverified list in `14-KNOWN-ISSUES.md` B is still accurate — no claim has
  crept into the report without evidence.
