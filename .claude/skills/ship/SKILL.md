---
name: ship
description: Commit, merge the current branch to main, push, publish a new notarized release, and install it as /Applications/Echoic.app. Only when the user types /ship.
argument-hint: "[patch|minor|major|X.Y.Z]"
disable-model-invocation: true
---

# /ship — release Echoic

Typing `/ship` is the user's approval to commit, merge to main, push to GitHub, push a release tag, and replace the installed app. Don't ask again for those. Do stop and ask in the cases marked **STOP** below.

Argument: `$ARGUMENTS` — `patch` (default when empty), `minor`, `major`, or an explicit version like `0.2.0`.

Report progress briefly at each numbered step. Don't skip a step; if one fails, stop and report the output.

## 1. Preflight

- `git status -sb`, `git branch --show-current`, `git fetch origin`.
- List other local branches not merged into main: `git branch --no-merged main`. If any exist besides the current branch, **STOP** and ask which to include. Only the current branch is merged by default.
- If `origin/main` has commits that local main doesn't, pull them first (`git checkout main && git pull --ff-only`, then back). If that isn't a fast-forward, **STOP**.

## 2. Test

Run the full suite (same flags as CI; there is no local Mac Development certificate):

```bash
xcodegen generate >/dev/null
xcodebuild test -scheme Echoic -skipPackagePluginValidation -configuration Debug \
  -destination 'platform=macOS,arch=arm64' \
  CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO \
  > /tmp/echoic-ship-test.log 2>&1
grep -E "error:|Executed [0-9]+ tests" /tmp/echoic-ship-test.log | tail -5
```

Any failure → **STOP** and show the failing tests. Never ship over a red suite.

## 3. Commit

- If there are uncommitted changes, review `git diff` and commit them with a conventional-commit message (`feat:`/`fix:`/…), one logical change per commit. Explain the why in the body, matching recent `git log` style.
- Never commit secrets, `.claude/settings.local.json`, `build/`, `*.profraw`, or DMGs. If one is staged, **STOP**.
- Update `tasks.md` if the work completes a task.

## 4. Merge and push

- If on a feature branch: push it, then `git checkout main && git merge --no-ff <branch> -m "Merge branch '<branch>'"`. A merge conflict → **STOP** (`git merge --abort`, report the files).
- `git push origin main`. Never force-push.
- If the branch had an open PR, confirm it shows as merged: `gh pr list --head <branch> --state all`.

## 5. Tag the release

- Latest tag: `git tag --sort=-v:refname | head -1` (e.g. `v0.1.16`).
- Bump per the argument (patch → `v0.1.17`, minor → `v0.2.0`, major → `v1.0.0`) or use the explicit version. If the tag already exists, **STOP**.
- Annotated tag on main with a one-line summary of what changed since the last tag (from `git log --oneline <last>..main`):
  `git tag -a vX.Y.Z -m "vX.Y.Z: <summary>" && git push origin vX.Y.Z`

## 6. Wait for the release build

- The tag starts `.github/workflows/release.yml` (build, sign, notarize, `gh release create`). It takes several minutes.
- Find the run: `gh run list --workflow release.yml --limit 1`, then wait with `gh run watch <id> --exit-status` (run it in the background so you're notified when it finishes, not by polling).
- Failure → **STOP**, show `gh run view <id> --log-failed | tail -50`. Don't delete or move the tag without asking.
- Confirm the asset: `gh release view vX.Y.Z --json assets` should list `Echoic-vX.Y.Z.dmg`.

## 7. Install and restart

Recording check first — **both** conditions, exactly as `scripts/install-local.sh` does:

```bash
DATA="$HOME/Library/Application Support/Echoic"
sqlite3 -readonly "$DATA/echoic.db" "SELECT count(*) FROM meeting WHERE status='recording'"
find "$DATA/meetings" -type f -newermt "$(date -v-2M +%Y-%m-%dT%H:%M:%S)" | wc -l
```

If either is non-zero → **STOP**: the release is published; tell the user to stop the recording and run `/ship` step 7 again (or install later).

Then:

```bash
DL="$(mktemp -d /tmp/echoic-release.XXXXXX)"           # fresh, empty dir for the download
gh release download vX.Y.Z --pattern 'Echoic-vX.Y.Z.dmg' --dir "$DL"
MNT="$(mktemp -d /tmp/echoic-mount.XXXXXX)"
hdiutil attach -nobrowse -readonly -mountpoint "$MNT" "$DL/Echoic-vX.Y.Z.dmg" >/dev/null
codesign --verify --deep --strict "$MNT/Echoic.app"
spctl --assess --type execute "$MNT/Echoic.app"        # notarized Developer ID

osascript -e 'tell application id "com.echoic.app" to quit' >/dev/null 2>&1 || true
for _ in $(seq 1 15); do pgrep -f "Echoic.app/Contents/MacOS/Echoic$" >/dev/null || break; sleep 1; done
pgrep -f "Echoic.app/Contents/MacOS/Echoic$" && echo "still running"   # → STOP if it didn't quit

mv /Applications/Echoic.app "$HOME/.Trash/Echoic $(date +%Y%m%d-%H%M%S).app"
ditto "$MNT/Echoic.app" /Applications/Echoic.app
hdiutil detach "$MNT" >/dev/null
rm -r "$DL" && rmdir "$MNT"                            # the repo hook blocks rm -rf here
open -a /Applications/Echoic.app
```

- If the signature or notarization check fails, **STOP** before quitting the running app.
- Verify the running version: `defaults read /Applications/Echoic.app/Contents/Info.plist CFBundleShortVersionString` should be `X.Y.Z`, and `pgrep -lf Echoic.app` shows it running.
- Leave no other copy of Echoic behind (no DMG, no mounted volume, nothing in `/tmp`).

## 8. Report

One short summary: commits shipped, version and release URL (`gh release view vX.Y.Z --json url -q .url`), and that `/Applications/Echoic.app` is running `X.Y.Z`. Mention anything skipped.
