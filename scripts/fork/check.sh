#!/bin/sh
set -eu
[ "$#" = 4 ] || { echo 'Usage: sh scripts/fork/check.sh <asset1> <version1> <asset2> <version2>' >&2; exit 1; }
asset1=$1 version1=$2 asset2=$3 version2=$4
repo=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd)
case "$asset1:$asset2" in /*:/*) ;; *) echo 'Asset paths must be absolute.' >&2; exit 1 ;; esac
work=$(mktemp -d "${TMPDIR:-/tmp}/openspec-fork-check.XXXXXX")
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/one" "$work/two" "$work/wrong" "$work/mock" "$work/upstream" "$work/home with spaces"
dir1=$(dirname "$asset1") dir2=$(dirname "$asset2")
for target in darwin-arm64 darwin-x64 linux-arm64 linux-x64; do
  [ -f "$dir1/openspec-$target" ] && [ -f "$dir2/openspec-$target" ] || { echo "Missing staged asset: $target" >&2; exit 1; }
  ln -s "$dir1/openspec-$target" "$work/one/openspec-$target"
  ln -s "$dir2/openspec-$target" "$work/two/openspec-$target"
  ln -s "$dir2/openspec-$target" "$work/wrong/openspec-$target"
done
node "$repo/scripts/fork/prepare.mjs" "$version1" "$work/one"
node "$repo/scripts/fork/prepare.mjs" "$version2" "$work/two"
node "$repo/scripts/fork/prepare.mjs" "$version1" "$work/wrong"
cat > "$work/mock/curl" <<'TRANSPORT'
#!/bin/sh
head=0 url=
while [ "$#" -gt 0 ]; do
  case "$1" in -D) headers=$2; shift 2 ;; -o) output=$2; shift 2 ;; -w|--proto) shift 2 ;; -I) head=1; shift ;; https://*) url=$1; shift ;; *) shift ;; esac
done
[ "${FORK_TEST_MISSING:-0}" = 0 ] || exit 22
if [ "${FORK_TEST_BAD_REDIRECT:-0}" = 1 ]; then
  printf 'HTTP/1.1 302 Found\r\nLocation: https://untrusted.invalid/asset\r\n\r\n' > "$headers"
  printf 302; exit 0
fi
case "$url" in
  https://github.com/*)
    if [ "${FORK_TEST_REDIRECT:-0}" = 1 ]; then
      printf 'HTTP/1.1 302 Found\r\nLOCATION: https://release-assets.githubusercontent.com/%s\r\n\r\n' "${url##*/}" > "$headers"
      printf 302; exit 0
    fi ;;
esac
case "$url" in *"${FORK_TEST_MISSING_PATTERN:-:never:}"*) printf 404; exit 0 ;; esac
printf 'HTTP/1.1 200 OK\r\n\r\n' > "$headers"
if [ "$head" = 0 ]; then cp "$FORK_TEST_ASSET" "$output"; fi
printf 200
TRANSPORT
chmod 755 "$work/mock/curl"
printf '#!/bin/sh\nprintf "upstream openspec fixture\\n"\n' > "$work/upstream/openspec"
chmod 755 "$work/upstream/openspec"
export HOME="$work/home with spaces" XDG_CONFIG_HOME="$work/config" XDG_DATA_HOME="$work/data" XDG_STATE_HOME="$work/state" OPENSPEC_TELEMETRY=0
export USERPROFILE="$HOME" CODEX_HOME="$HOME/.codex" GIT_CONFIG_GLOBAL="$work/gitconfig"
unset OPENSPEC_NO_UPDATE_CHECK NODE_ENV
export PATH="$work/mock:$work/upstream:$PATH"
[ "$("$asset1" --version)" = "$version1" ] && [ "$("$asset2" --version)" = "$version2" ] || { echo 'Asset versions do not match.' >&2; exit 1; }
export FORK_TEST_ASSET="$asset1"
installer1="$work/one/install-$version1.sh" installer2="$work/two/install-$version2.sh"
launcher="$HOME/.local/bin/openspec-fork"
mkdir -p "$HOME/.local/bin" "$XDG_CONFIG_HOME/openspec"
printf '{"profile":"custom","workflows":["upstream-sentinel"]}\n' > "$XDG_CONFIG_HOME/openspec/config.json"
printf 'existing launcher\n' > "$launcher"
if sh "$installer1" > "$work/log" 2>&1; then echo 'Unowned launcher was replaced.' >&2; exit 1; fi
[ "$(cat "$launcher")" = 'existing launcher' ] || exit 1
rm "$launcher"
bare_before=$(command -v openspec)
[ "$bare_before" = "$work/upstream/openspec" ] && [ "$(openspec --version)" = 'upstream openspec fixture' ] || exit 1
bare_digest=$(cksum "$bare_before")
mkdir -p "$work/unwritable/.local/bin"
chmod 555 "$work/unwritable/.local/bin"
if HOME="$work/unwritable" sh "$installer1" > "$work/log" 2>&1; then echo 'Unwritable destination was accepted.' >&2; exit 1; fi
grep -q 'Unwritable destination' "$work/log"
[ ! -e "$work/unwritable/.local/lib/openspec-fork" ] || exit 1
chmod 755 "$work/unwritable/.local/bin"
if HOME="$work/failed-install" FORK_TEST_MISSING=1 sh "$installer1" > "$work/log" 2>&1; then echo 'Missing release was accepted.' >&2; exit 1; fi
[ ! -e "$work/failed-install/.local/lib/openspec-fork" ] || exit 1
sh "$installer1" > "$work/log" 2>&1
grep -Fq "Existing openspec resolves to $bare_before (unchanged)." "$work/log"
grep -q 'add .* to PATH manually' "$work/log"
[ "$("$launcher" --version)" = "$version1" ] || exit 1
"$launcher" config profile core > "$work/log" 2>&1
[ -f "$XDG_CONFIG_HOME/openspec-fork/config.json" ] || exit 1
[ "$(cat "$XDG_CONFIG_HOME/openspec/config.json")" = '{"profile":"custom","workflows":["upstream-sentinel"]}' ] || exit 1
"$launcher" version --check --json > "$work/version.json"
node -e 'const fs=require("fs"); const v=JSON.parse(fs.readFileSync(process.argv[1])); if(v.update.status!=="disabled"||v.update.command!==null) process.exit(1)' "$work/version.json"
if "$launcher" install > "$work/log" 2>&1; then echo 'Fork self-install was accepted.' >&2; exit 1; fi
grep -q 'version-pinned fork installer' "$work/log"
mkdir "$work/project"
(cd "$work/project" && "$launcher" init --scope project --profile core --tools claude --no-animation --no-copilot-cloud > "$work/log" 2>&1)
[ -f "$work/project/.agents/skills/openspec-propose/SKILL.md" ] || exit 1
[ ! -e "$work/project/.agents/skills/openspec-verify-scope/SKILL.md" ] || exit 1
[ ! -e "$HOME/.agents/skills" ] || exit 1
mkdir -p "$HOME/.agents/skills/openspec-propose" "$work/global-project/openspec"
printf 'upstream global skill sentinel\n' > "$HOME/.agents/skills/openspec-propose/SKILL.md"
printf 'schema: spec-driven\n' > "$work/global-project/openspec/config.yaml"
(cd "$work/global-project" && "$launcher" update --dry-run --json > "$work/update-plan.json")
node -e 'const fs=require("fs"); const p=JSON.parse(fs.readFileSync(process.argv[1])); if(p.globalSkills) { console.error("Fork update planned upstream global skills."); process.exit(1); }' "$work/update-plan.json"
"$launcher" config set skillsScope global > "$work/log" 2>&1
(cd "$work/global-project" && OPENSPEC_SKILLS_SCOPE=project "$launcher" update --dry-run --json > "$work/update-plan.json")
node -e 'const fs=require("fs"); const p=JSON.parse(fs.readFileSync(process.argv[1])); if(p.globalSkills) { console.error("Project scope did not override global scope."); process.exit(1); }' "$work/update-plan.json"
"$launcher" config unset skillsScope > "$work/log" 2>&1
(cd "$work/global-project" && "$launcher" update > "$work/log" 2>&1)
[ "$(cat "$HOME/.agents/skills/openspec-propose/SKILL.md")" = 'upstream global skill sentinel' ] || exit 1
[ "$("$launcher" with sh -c 'openspec --version')" = "$version1" ] || exit 1
[ "$(command -v openspec)" = "$bare_before" ] && [ "$(openspec --version)" = 'upstream openspec fixture' ] || exit 1
[ "$(cksum "$bare_before")" = "$bare_digest" ] || exit 1
if [ "$(uname -s)" = Linux ]; then
  python3 "$repo/scripts/fork/check-project.py" "$launcher" "$work/project-journey" "$version1"
fi
runtime="$HOME/.local/lib/openspec-fork"
printf '\n# Previous release launcher\n' >> "$runtime/launcher"
if command -v sha256sum >/dev/null 2>&1; then sha256sum "$runtime/launcher" | awk '{print $1}' >> "$runtime/launcher.sha256"; else shasum -a 256 "$runtime/launcher" | awk '{print $1}' >> "$runtime/launcher.sha256"; fi
sh "$installer1" > "$work/log" 2>&1
if grep -q 'Previous release launcher' "$runtime/launcher"; then echo 'Launcher was not updated.' >&2; exit 1; fi
[ "$(env -u PATH "$launcher" with /bin/sh -c 'command -v openspec')" = "$runtime/private/openspec" ] || exit 1
printf '#!/bin/sh\nexit 1\n' > "$work/mock/openspec-fork"; chmod 755 "$work/mock/openspec-fork"
export FORK_TEST_REDIRECT=1
sh "$installer1" > "$work/log" 2>&1 || { cat "$work/log" >&2; exit 1; }
grep -q 'shadows' "$work/log"
unset FORK_TEST_REDIRECT
rm "$work/mock/openspec-fork"
export FORK_TEST_ASSET="$asset2"
sh "$installer2" > "$work/log" 2>&1
[ "$("$launcher" --version)" = "$version2" ] || exit 1
sh "$installer2" rollback > "$work/log" 2>&1
[ "$("$launcher" --version)" = "$version1" ] || exit 1
if sh "$work/wrong/install-$version1.sh" > "$work/log" 2>&1; then echo 'Wrong version was accepted.' >&2; exit 1; fi
grep -q 'wrong version' "$work/log"
[ "$("$launcher" --version)" = "$version1" ] || exit 1
if sh "$installer1" > "$work/log" 2>&1; then echo 'Wrong digest was accepted.' >&2; exit 1; fi
grep -q 'digest mismatch' "$work/log"
export FORK_TEST_MISSING_PATTERN=openspec-linux-arm64
if sh "$installer2" > "$work/log" 2>&1; then echo 'Incomplete release was accepted.' >&2; exit 1; fi
[ "$("$launcher" --version)" = "$version1" ] || exit 1
unset FORK_TEST_MISSING_PATTERN
export FORK_TEST_BAD_REDIRECT=1
if sh "$installer2" > "$work/log" 2>&1; then echo 'Untrusted redirect was accepted.' >&2; exit 1; fi
grep -q 'Untrusted asset redirect' "$work/log"
[ "$("$launcher" --version)" = "$version1" ] || exit 1
unset FORK_TEST_BAD_REDIRECT
export FORK_TEST_MISSING=1
if sh "$installer2" > "$work/log" 2>&1; then echo 'Missing asset was accepted.' >&2; exit 1; fi
[ "$("$launcher" --version)" = "$version1" ] || exit 1
printf 'unowned\n' > "$runtime/unowned"
if sh "$installer1" uninstall > "$work/log" 2>&1; then echo 'Unowned runtime contents were accepted.' >&2; exit 1; fi
[ "$(cat "$runtime/unowned")" = unowned ] && [ "$("$launcher" --version)" = "$version1" ] || exit 1
rm "$runtime/unowned"
rm "$launcher"
printf 'replacement\n' > "$launcher"
if sh "$installer1" uninstall > "$work/log" 2>&1; then echo 'Replaced launcher was accepted.' >&2; exit 1; fi
[ "$(cat "$launcher")" = replacement ] || exit 1
rm "$launcher"; ln -s "$runtime/launcher" "$launcher"
cp -p "$runtime/launcher" "$work/launcher-backup"
printf '\n# Unrecorded change\n' >> "$runtime/launcher"
if sh "$installer1" uninstall > "$work/log" 2>&1; then echo 'Modified runtime launcher was accepted.' >&2; exit 1; fi
cp -p "$work/launcher-backup" "$runtime/launcher"
printf '\n# Later release launcher\n' >> "$runtime/launcher"
if command -v sha256sum >/dev/null 2>&1; then sha256sum "$runtime/launcher" | awk '{print $1}' >> "$runtime/launcher.sha256"; else shasum -a 256 "$runtime/launcher" | awk '{print $1}' >> "$runtime/launcher.sha256"; fi
sh "$installer1" uninstall > "$work/log" 2>&1
sh "$installer1" uninstall > "$work/log" 2>&1
[ ! -e "$launcher" ] && [ ! -L "$launcher" ] || exit 1
printf 'Fork installer lifecycle checks passed for %s and %s.\n' "$version1" "$version2"
