#!/bin/bash
# NoMount v2.3.1 (785) integration for Action-Build FinaSU kernel builds.
# Ported from https://github.com/maxsteeel/nomount (tag v2.3.1) kernel/setup.sh logic:
#   clone tag -> symlink fs/nomount -> update fs/Makefile + fs/Kconfig -> CONFIG_NOMOUNT=y
set -euo pipefail

COMMON_DIR="${GITHUB_WORKSPACE:?}/kernel_workspace/kernel_platform/common"
FS_DIR="$COMMON_DIR/fs"
FS_MAKEFILE="$FS_DIR/Makefile"
FS_KCONFIG="$FS_DIR/Kconfig"
DEFCONFIG="$COMMON_DIR/arch/arm64/configs/gki_defconfig"
NOMOUNT_DIR="$COMMON_DIR/NoMount"
NOMOUNT_REPO="https://github.com/maxsteeel/nomount.git"
NOMOUNT_TAG="${NOMOUNT_TAG:-latest}"

if [ -e "$FS_DIR/nomount" ] && [ -f "$FS_DIR/nomount/nomount.c" ]; then
  echo "NoMount $NOMOUNT_TAG already integrated"
  exit 0
fi

if [ "$NOMOUNT_TAG" = "latest" ]; then
  NOMOUNT_TAG="$(git ls-remote --tags --refs "$NOMOUNT_REPO" 'refs/tags/v*' | sed 's#.*refs/tags/##' | sort -V | tail -n 1)"
  [ -n "$NOMOUNT_TAG" ] || { echo "NoMount: no v* tag found" >&2; exit 1; }
fi
echo "==> Integrating NoMount $NOMOUNT_TAG (785)..."
rm -rf "$NOMOUNT_DIR"
for attempt in 1 2 3; do
  if git -c http.version=HTTP/1.1 clone --depth 1 --branch "$NOMOUNT_TAG" "$NOMOUNT_REPO" "$NOMOUNT_DIR"; then
    break
  fi
  rm -rf "$NOMOUNT_DIR"
  [ "$attempt" = 3 ] && exit 1
  sleep 5
done

ACTUAL=$(git -C "$NOMOUNT_DIR" rev-parse HEAD)

ln -sfn ../NoMount/kernel/src "$FS_DIR/nomount"
if ! grep -q '^obj-$(CONFIG_NOMOUNT) += nomount/$' "$FS_MAKEFILE"; then
  printf '\nobj-$(CONFIG_NOMOUNT) += nomount/\n' >> "$FS_MAKEFILE"
fi

python3 - "$FS_KCONFIG" <<'PY'
import sys
p = sys.argv[1]
lines = open(p, 'r', encoding='utf-8', errors='replace').read().splitlines()
if not any('fs/nomount/Kconfig' in l for l in lines):
    idx = max(i for i, l in enumerate(lines) if l.strip() == 'endmenu')
    lines.insert(idx, 'source "fs/nomount/Kconfig"')
    open(p, 'w', encoding='utf-8').write('\n'.join(lines) + '\n')
PY

python3 - "$DEFCONFIG" <<'PY'
import sys
p = sys.argv[1]
lines = open(p, 'r', encoding='utf-8', errors='replace').read().splitlines()
for kv in ('CONFIG_NOMOUNT=y', 'CONFIG_KEYS=y'):
    key = kv.split('=')[0]
    found = False
    for i, l in enumerate(lines):
        if l == kv or l == '# ' + key + ' is not set' or l.startswith(key + '='):
            lines[i] = kv
            found = True
            break
    if not found:
        lines.append(kv)
open(p, 'w', encoding='utf-8').write('\n'.join(lines) + '\n')
PY

echo "==> NoMount $NOMOUNT_TAG integration done (commit $ACTUAL)"
