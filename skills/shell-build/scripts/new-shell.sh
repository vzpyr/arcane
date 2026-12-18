#!/usr/bin/env bash
set -euo pipefail

if [ "$#" -lt 1 ]; then
  echo "usage: new-shell.sh <target-dir>" >&2
  exit 2
fi

TARGET="$1"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
TEMPLATE_DIR="$SCRIPT_DIR/../templates/shell"

if [ -e "$TARGET" ] && [ -n "$(ls -A "$TARGET" 2>/dev/null)" ]; then
  echo "target directory is not empty: $TARGET" >&2
  exit 1
fi

mkdir -p "$TARGET"
cp -R "$TEMPLATE_DIR/." "$TARGET/"

ARCANE_PATH="$(python3 -c 'import os, sys; print(os.path.relpath(sys.argv[1], sys.argv[2]))' "$REPO_ROOT/packages/arcane" "$TARGET")"
SHELL_NAME="$(basename "$TARGET" | tr '[:upper:]' '[:lower:]' | sed -E 's/[^a-z0-9_]+/_/g; s/^[^a-z_]+/_/; s/^$/arcane_shell/')"

sed -i "s|__ARCANE_PATH__|$ARCANE_PATH|g; s|__SHELL_NAME__|$SHELL_NAME|g" "$TARGET/pubspec.yaml"

if command -v flutter >/dev/null 2>&1; then
  (cd "$TARGET" && flutter pub get)
else
  echo "flutter not found; run 'flutter pub get' in $TARGET once the SDK is on PATH"
fi

echo "scaffolded shell at $TARGET"
echo "run: cargo run --manifest-path \"$REPO_ROOT/Cargo.toml\" -- run \"$TARGET\" --watch"
