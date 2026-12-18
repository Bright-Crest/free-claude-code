#!/bin/sh
set -eu

REPOSITORY=Bright-Crest/free-claude-code
PYTHON_VERSION=3.14.10

fail() {
    printf 'error: %s\n' "$*" >&2
    exit 1
}

if [ "$#" -ne 1 ]; then
    printf 'Usage: sh scripts/release.sh MAJOR.MINOR.PATCH+brightcrest.N\n' >&2
    exit 2
fi

VERSION=$1
printf '%s\n' "$VERSION" | grep -Eq '^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\+brightcrest\.(0|[1-9][0-9]*)$' ||
    fail 'Version must be MAJOR.MINOR.PATCH+brightcrest.N.'
TAG=v$VERSION

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
ROOT=$(CDPATH= cd -- "$SCRIPT_DIR/.." && pwd)
cd "$ROOT"

[ "$(uname -s)" = "Linux" ] || fail "Run the release builder on Linux."

for command_name in git gh uv; do
    command -v "$command_name" >/dev/null 2>&1 || fail "$command_name is required."
done

gh auth status >/dev/null 2>&1 || fail 'Run gh auth login before publishing.'

REMOTE_URL=$(git remote get-url origin) || fail 'Git remote origin is not configured.'
case "$REMOTE_URL" in
    *Bright-Crest/free-claude-code*) ;;
    *) fail "origin must point to $REPOSITORY (found: $REMOTE_URL)." ;;
esac

BRANCH=$(git branch --show-current)
[ "$BRANCH" = main ] || fail 'Release from the main branch only.'
[ -z "$(git status --porcelain)" ] || fail 'Working tree must be clean before releasing.'

git fetch origin main --tags --quiet
HEAD_COMMIT=$(git rev-parse HEAD)
REMOTE_MAIN=$(git rev-parse refs/remotes/origin/main)
[ "$HEAD_COMMIT" = "$REMOTE_MAIN" ] || fail 'Local main must exactly match origin/main.'

REMOTE_TAG_LINES=$(git ls-remote origin "refs/tags/$TAG" "refs/tags/$TAG^{}")
REMOTE_TAG_EXISTS=0
if [ -n "$REMOTE_TAG_LINES" ]; then
    REMOTE_TAG_EXISTS=1
    REMOTE_TAG_TARGET=$(printf '%s\n' "$REMOTE_TAG_LINES" | awk '
        NR == 1 { first = $1 }
        $2 ~ /\^\{\}$/ { peeled = $1 }
        END { if (peeled != "") print peeled; else print first }
    ')
    [ "$REMOTE_TAG_TARGET" = "$HEAD_COMMIT" ] || fail "Remote tag $TAG already points to another commit."
fi

if git show-ref --verify --quiet "refs/tags/$TAG"; then
    LOCAL_TAG_TARGET=$(git rev-parse "$TAG^{commit}")
    [ "$LOCAL_TAG_TARGET" = "$HEAD_COMMIT" ] || fail "Local tag $TAG points to another commit."
else
    git tag -a "$TAG" "$HEAD_COMMIT" -m "Release $TAG"
fi

BUILD_DIR=$(mktemp -d /tmp/fcc-release.XXXXXX)
cleanup() { rm -rf "$BUILD_DIR"; }
trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

WHEEL_NAME=free_claude_code-$VERSION-py3-none-any.whl
SDIST_NAME=free_claude_code-$VERSION.tar.gz
WHEEL=$BUILD_DIR/$WHEEL_NAME
SDIST=$BUILD_DIR/$SDIST_NAME

printf 'Building %s from %s on Linux...\n' "$TAG" "$HEAD_COMMIT"
uv build --no-sources --out-dir "$BUILD_DIR"
uv run --no-project --python "$PYTHON_VERSION" python scripts/validate_release.py "$BUILD_DIR" --version "$VERSION"
[ -f "$WHEEL" ] || fail "Missing wheel: $WHEEL_NAME"
[ -f "$SDIST" ] || fail "Missing source archive: $SDIST_NAME"

if [ "$REMOTE_TAG_EXISTS" -eq 0 ]; then
    git push origin "refs/tags/$TAG"
fi

RELEASE_DRAFT=$(gh release view "$TAG" --repo "$REPOSITORY" --json isDraft --jq .isDraft 2>/dev/null || printf 'missing')
if [ "$RELEASE_DRAFT" = "true" ]; then
    printf 'Resuming draft Release %s.\n' "$TAG"
    gh release upload "$TAG" "$WHEEL" "$SDIST" --repo "$REPOSITORY" --clobber
    gh release edit "$TAG" --repo "$REPOSITORY" --draft=false --latest
elif [ "$RELEASE_DRAFT" = "false" ]; then
    printf 'Release %s is already published; verifying without modifying it.\n' "$TAG"
else
    gh release create "$TAG" "$WHEEL" "$SDIST" \
        --repo "$REPOSITORY" \
        --title "$TAG" \
        --generate-notes \
        --verify-tag \
        --latest
fi

EXPECTED_ASSETS=$(printf '%s\n' "$WHEEL_NAME" "$SDIST_NAME" | LC_ALL=C sort)
ACTUAL_ASSETS=$(gh release view "$TAG" --repo "$REPOSITORY" --json assets --jq '[.assets[].name] | sort | join("\n")')
[ "$ACTUAL_ASSETS" = "$EXPECTED_ASSETS" ] || fail 'GitHub Release assets do not match the expected wheel and sdist.'

VERIFY_DIR=$BUILD_DIR/downloaded
mkdir -p "$VERIFY_DIR"
gh release download "$TAG" --repo "$REPOSITORY" --dir "$VERIFY_DIR"
cmp "$WHEEL" "$VERIFY_DIR/$WHEEL_NAME"
cmp "$SDIST" "$VERIFY_DIR/$SDIST_NAME"

printf '\nRelease published and verified: %s\n' "$TAG"
gh release view "$TAG" --repo "$REPOSITORY" --json url --jq '.url'
printf '\nSHA256 checksums:\n'
sha256sum "$WHEEL" "$SDIST"
