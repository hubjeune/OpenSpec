#!/bin/sh
set -eu
fail() { printf 'fork release: %s\n' "$*" >&2; exit 1; }
[ "$#" = 1 ] || fail 'Usage: sh scripts/fork/build-release.sh <custom-feature-ref>'
ref=$1
case "$ref" in custom/feature|refs/heads/custom/feature|refs/remotes/*/custom/feature) ;; *) fail 'Select a custom/feature ref.' ;; esac
[ -z "$(git status --porcelain --untracked-files=normal)" ] || fail 'The tagged checkout must be clean.'
tag=$(git describe --exact-match --tags HEAD 2>/dev/null) || fail 'HEAD must have the fork release tag.'
case "$tag" in v*-fork.*) ;; *) fail 'Expected a tag like v2.4.2-fork.1.' ;; esac
version=${tag#v}
printf '%s\n' "$version" | grep -Eq '^[0-9]{1,10}\.[0-9]{1,10}\.[0-9]{1,10}-fork\.[0-9]{1,10}$' || fail 'Invalid fork version.'
git merge-base --is-ancestor HEAD "$ref" || fail 'The tagged commit is not on the selected custom/feature ref.'
git merge-base --is-ancestor 52373864e5f71c455aab667340d953454ee7539c HEAD || fail 'The tag does not contain the verify-scope feature.'
[ ! -e dist-bin ] || fail 'Remove or move the existing dist-bin before preparing a release.'
[ "$(bun --version)" = '1.4.3' ] || fail 'The release build requires Bun 1.4.3.'
pnpm install --frozen-lockfile
pnpm build
bun scripts/binary/build.mjs --fork-version "$version" darwin-arm64 darwin-x64 linux-arm64 linux-x64
node scripts/fork/prepare.mjs "$version" dist-bin
printf 'Prepared fork release %s in dist-bin; nothing was published.\n' "$tag"
