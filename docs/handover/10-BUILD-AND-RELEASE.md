# 10 · Build and release

How to turn the tree into artefacts the user can install, and how a round is
published. Read `01-PROJECT-STATE.md` §7 for the reporting format the user expects.

## 1 · Toolchain in this sandbox

```bash
export PATH=/home/user/.cache/flutter/bin:$PATH
export PUB_CACHE=/home/user/.cache/pub
export CMAKE_BUILD_PARALLEL_LEVEL=2      # 2 GB box; 1 if the AOT compile is OOM-killed

flutter --version      # Flutter 3.50.1 · Dart 3.14 · Debian 13 trixie
sudo -n true           # passwordless sudo works for build deps
```

Not available here, and never claim otherwise: Android SDK, Xcode, a GPU, a
physical device, a display (Xvfb only).

Linux build dependencies (GTK, libmpv dev, ninja, cmake) are documented in
`packaging/README.md`.

## 2 · The one command that cannot go wrong

```bash
packaging/linux/make-release.sh
```

It runs, in order: `flutter build linux --release` → stamp the bundle with its
version → tarball into `~/rpmbuild/SOURCES` → `rpmbuild` → `make-deb.sh` →
installers zip + `sha256sum`.

**Why it exists:** for a dozen releases the RPM was built from a *stale* tarball
because the only step that regenerates it was remembered some rounds and not
others. Users installed a months-old binary and reported "nothing changed". The
guards in the spec and in `make-deb.sh` now fail loudly on a version disagreement;
the script is what runs them in the right order.

## 3 · Individually

| Command | Produces |
|---|---|
| `flutter build linux --release` | `build/linux/x64/release/bundle/` (`orintube` + `lib/` + `data/`) |
| `packaging/linux/make-bundle.sh [version]` | same, plus a version stamp, plus `~/rpmbuild/SOURCES/orin-tube-<ver>-linux-x64.tar.gz` |
| `packaging/linux/make-deb.sh` | `.deb` from the live bundle (refuses to run if the bundle's version disagrees) |
| `rpmbuild -ba packaging/rpm/orin-tube.spec` | `~/rpmbuild/RPMS/x86_64/orin-tube-0.1.0-<rel>.x86_64.rpm` |
| `packaging/macos/make-dmg.sh` | `.dmg` (needs macOS) |
| `packaging/flatpak/dev.orin.orintube.yml` | Flatpak manifest |
| `packaging/windows/` | Windows installer assets |
| `flutter build apk --release` | **impossible here** — no Android SDK. The user builds it. |

The RPM spec ships a **prebuilt** bundle: it does not run Flutter, because a build
host has no reason to have a 1.5 GB SDK and a build that needs the network is not a
build. It requires `mpv-libs` explicitly — the one dependency whose absence turns
the player into a black rectangle.

## 4 · Version bump — the checklist

Three places, or the About row lies (it did for ten rounds):

| Place | What |
|---|---|
| `pubspec.yaml` | `version: 0.1.0+NN` |
| `lib/data/updates.dart` | `static const int build = NN;` |
| `packaging/rpm/orin-tube.spec` | `Release: NN` |

`test/updates_test.dart` reads `pubspec.yaml` and fails if `updates.dart` drifts —
that test earned its place. Bump **after** the round is green, never before.

## 5 · Publishing a round

1. Everything green (§1 of `09-TESTING-AND-VERIFICATION.md`).
2. Bump the version (three places, one commit each).
3. `packaging/linux/make-release.sh`.
4. Record SHA-256 of the RPM, the `.deb` and the installers zip:
   `sha256sum ~/rpmbuild/RPMS/x86_64/orin-tube-*.rpm`
5. Make the source zip from a **fresh clone of the branch**, not the working tree
   (`git clone --depth 1 -b r25 … ; rm -rf .git ; zip -r`), so the zip is exactly
   what is committed. Verify the zip's `pubspec.yaml` says the new version.
6. Push the artefacts to the `releases` branch (never code, never `main`), update
   its `README.md` table, and write the links into a text file the user can click.
7. Report with `e:` lines, `version:`, SHA-256s and the GitHub links.

Verified procedure from round 34 (repeat it exactly):

```bash
git clone --depth 1 -b r25 git@github.com:Ceoslugpk/Orin-Tube.git /tmp/rel
rm -rf /tmp/rel/.git
(cd /tmp/rel && zip -r /home/user/orin-tube-roundNN.zip .)     # ~575 files, ~2.8 MB
sha256sum /home/user/orin-tube-roundNN.zip
# then, on a checkout of `releases`:
#   cp artefacts, update README table + section, commit, push, delete the temp clone
```

## 6 · Git: refs, pushes, and the two histories

| Ref | Role |
|---|---|
| `main` | default branch — the user watches this. Since R35 a merge commit whose tree equals `r25`'s. |
| `r25` | working line; one commit per file change |
| `archive/r31-main` | the old `main` (R31 line). Do not delete. |
| `releases` | artefacts + links |

Push command (the key is not the default identity):

```bash
export GIT_SSH_COMMAND="ssh -i $HOME/.ssh/orin_github -o IdentitiesOnly=yes -o StrictHostKeyChecking=accept-new"
git push origin r25
```

End of round: merge `r25` into `main` so the default branch carries the same tree:

```bash
git checkout -B mainline origin/main
git merge --allow-unrelated-histories --no-commit origin/r25 || true
git read-tree --reset -u origin/r25
git commit -m "main: the R25 line at round NN"
git push origin mainline:main
git checkout r25
```

The tree hash of the merge commit must equal `origin/r25^{tree}`. Check it; a merge
that silently keeps the old tree is how `main` stayed 2.5 hours behind once already.

## 7 · Reporting template

```text
e: <item 1 from the user's list> — <what changed, one line, with the file>
e: <item 2> …
e: flutter analyze lib → No issues found!
e: flutter test → NNN passed, N failed (<name>)
e: flutter build linux --release → built
e: tool/smoke-linux.sh → SMOKE PASS
e: version: 0.1.0+NN · RPM orin-tube-0.1.0-NN.x86_64.rpm sha256 <hash>
e: zip orin-tube-roundNN.zip sha256 <hash> (NNN files)
e: <link>
e: not verified here: <the honest list>
```

## 8 · Failure etiquette

- A build that fails is reported as **`BUILD FAILED`** with the first error line,
  not summarised away.
- A command that exits non-zero is `APK_EXIT <code>` / `PUB_EXIT <code>` as
  appropriate — the user reads those strings.
- Never re-run a timed-out command unchanged; narrow it or move it to a background
  process.
- `/tmp` is a 992 MB tmpfs in this sandbox: clear screenshots and clones before a
  big build (`df -h /tmp`). Anything that must survive belongs under `/home/user`.
