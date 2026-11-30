# Orin Tube — handover pack

This folder is everything a new engineer (or a coding agent) needs to take over
Orin Tube without asking a question that is already answered here. Read in the
order below; each document assumes the ones before it.

| # | Document | Read it when |
|---|---|---|
| 01 | [PROJECT-STATE](01-PROJECT-STATE.md) | first — what exists, what is finished, what is unfinished, what is unverified |
| 02 | [ARCHITECTURE](02-ARCHITECTURE.md) | before touching anything: layers, ownership, the engine lifecycle |
| 03 | [CODEMAP](03-CODEMAP.md) | when you know *what* to change and need to know *where* |
| 04 | [DESIGN-SYSTEM](04-DESIGN-SYSTEM.md) | any UI change — normative |
| 05 | [BRAND-AND-ICON](05-BRAND-AND-ICON.md) | icon, splash, logo, app-name surfaces — **approval gate** |
| 06 | [DATA-AND-STORAGE](06-DATA-AND-STORAGE.md) | settings, library, downloads, backups, migrations |
| 07 | [PLAYBACK](07-PLAYBACK.md) | anything that plays, seeks, buffers or goes black |
| 08 | [NETWORK-AND-API](08-NETWORK-AND-API.md) | anything that fetches: feeds, streams, parsers, clients |
| 09 | [TESTING-AND-VERIFICATION](09-TESTING-AND-VERIFICATION.md) | before you claim something works |
| 10 | [BUILD-AND-RELEASE](10-BUILD-AND-RELEASE.md) | to build, package, version and publish |
| 11 | [RUNBOOK](11-RUNBOOK.md) | something is broken right now |
| 12 | [CONVENTIONS](12-CONVENTIONS.md) | writing code, commits and docs |
| 13 | [DECISIONS](13-DECISIONS.md) | "why is it built like this?" |
| 14 | [KNOWN-ISSUES](14-KNOWN-ISSUES.md) | what is broken, unverified, or owed to the user |
| 15 | [ROADMAP](15-ROADMAP.md) | what is next, in what order |
| 16 | [OWNERSHIP-AND-SECRETS](16-OWNERSHIP-AND-SECRETS.md) | accounts, keys, what is deliberately not in the repo |

## Three documents that already existed and stay authoritative

These were written during the project and are not superseded:

- **`Agent.md`** (repo root) — the process document: environment, the verification
  loop, performance rules, a long list of traps. Still correct; this pack links to
  it rather than copying it.
- **`Design.md`** (repo root) — the normative look: colour roles, the one material,
  space/radius/type, per-frame budgets. `04-DESIGN-SYSTEM` summarises the contract
  and points at it; where they disagree, `Design.md` plus the code win.
- **`README.md`** — the public front page. Its statistics are stale (it claims 383
  tests / 28,966 lines); trust `09-TESTING-AND-VERIFICATION` for numbers.

## The one-paragraph version

Orin Tube is a Flutter client for YouTube — a private, no-account, no-tracking
video app with a Liquid-Glass desktop UI and a phone UI built around a single
shared libmpv engine. The content engine (`packages/lt_core`) is pure Dart and
does all Innertube work without Flutter. `lib/` is the app: `design/` (tokens,
glass, icons), `data/` (session, API facade, library, engine, downloads),
`features/` (one folder per page), `app/` (shell, routes, window chrome, splash).
650-ish tests, a headless smoke harness, an RPM and a zip per round.

## Verification stamp of this pack

Written at **round 35 / `version: 0.1.0+35`**, tree of `r25` `b983210`, mirrored to
`main` `fc52f6a`.

State at the time of writing, all reproduced in this sandbox:

```text
flutter analyze lib        No issues found!
flutter test               649 passed, 1 failed (live_download_test — needs network)
flutter build linux --release   ✓ built
tool/smoke-linux.sh        SMOKE PASS — every screen painted content
```

Anything below that describes behaviour was true at that tree. If you are reading
this at a later commit, re-run the four commands above before trusting it.

## Rules for keeping this pack alive

1. If your change makes a sentence here false, fix the sentence **in the same
   commit**. A stale handover is worse than none, because it is believed.
2. Add a line to `14-KNOWN-ISSUES` for anything you could not verify.
3. Add an entry to `13-DECISIONS` for any decision someone would otherwise
   reverse by accident.
4. Never put a secret, token or private path in any of these files.
