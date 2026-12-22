#!/bin/bash

SELF="$(cd "$(dirname "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd)/$(basename "${BASH_SOURCE[0]}")"

check_rejects() {
  local SEARCH_DIR="${1:-.}"
  local REJECT_FILES
  REJECT_FILES=$(find "$SEARCH_DIR" -name "*.rej" 2>/dev/null)
  [ -z "$REJECT_FILES" ] && return 0

  while IFS= read -r REJ_FILE; do
    local MARK="/tmp/.rej_printed_$(echo "$REJ_FILE" | md5sum | cut -d' ' -f1)"
    [ -f "$MARK" ] && continue
    touch "$MARK" 2>/dev/null

    local ORIG_FILE="${REJ_FILE%.rej}"
    ORIG_FILE="${ORIG_FILE#./}"
    local HUNK_FAIL_COUNT
    HUNK_FAIL_COUNT=$(grep -c '^@@ ' "$REJ_FILE" 2>/dev/null)
    echo "::group::❌ 补丁在 ${ORIG_FILE} 出现 hunk FAILED（${HUNK_FAIL_COUNT:-?} 个 hunk 未能应用），点击查看具体信息"
    cat "$REJ_FILE"
    echo "::endgroup::"
  done <<< "$REJECT_FILES"
  return 0
}

_reject_err_trap() {
  local ec=$?
  trap - ERR
  local REJ_FILES
  REJ_FILES=$(find . -name "*.rej" 2>/dev/null)
  if [ -n "$REJ_FILES" ]; then
    check_rejects .
    exit "$ec"
  fi
  trap '_reject_err_trap' ERR
}


if [[ -n "${GITHUB_ENV:-}" && "${BASH_ENV:-}" != "$SELF" ]]; then
  echo "BASH_ENV=$SELF" >> "$GITHUB_ENV"
fi

set -E
trap '_reject_err_trap' ERR

# --- NoMount v2.3.1 (785) integration for Action-Build (BASH_ENV hook) ---
__ds_nomount_apply() {
  local _nm_common="${GITHUB_WORKSPACE:-}/kernel_workspace/kernel_platform/common"
  [ -d "$_nm_common/fs" ] || return 0
  [ -f "$_nm_common/fs/nomount/nomount.c" ] && return 0
  [ -n "${GITHUB_EVENT_PATH:-}" ] || return 0
  if [ "$(python3 -c 'import json,os; print(json.load(open(os.environ.get("GITHUB_EVENT_PATH","/dev/null"))).get("inputs",{}).get("NOMOUNT",""))' 2>/dev/null)" != "true" ] && [ "${GITHUB_REF_NAME:-}" != "FinaSU-NoMount" ]; then return 0; fi
  bash "$GITHUB_WORKSPACE/kernel_workspace/Action-Build/scripts/nomount_v2.3.1.sh"
}
__ds_nomount_apply
# --- One-time: add the NOMOUNT workflow_dispatch input via the Actions GITHUB_TOKEN ---
__ds_add_nomount_input() {
  local repo="${GITHUB_WORKSPACE:-}/kernel_workspace/Action-Build"
  local wf="$repo/.github/workflows/Build Kernel OnePlus.yml"
  [ -f "$wf" ] || return 0
  grep -q '^      NOMOUNT:' "$wf" && return 0
  [ "${GITHUB_ACTIONS:-}" = "true" ] || return 0
  python3 - "$wf" <<'PYWF'
import sys
p = sys.argv[1]
lines = open(p, 'r', encoding='utf-8').read().splitlines(True)
if any(l.startswith('      NOMOUNT:') for l in lines):
    sys.exit(0)
i = next(i for i, l in enumerate(lines) if l.rstrip('\n') == '      DROID_SPACES:')
j = i + 1
while j < len(lines) and lines[j].startswith('        '):
    j += 1
block = ['      NOMOUNT:\n', '        type: boolean\n', '        description: "是否启用 NoMount 挂载元模块集成？//Enable NoMount metamodule integration?"\n', '        required: false\n', '        default: false\n']
lines[j:j] = block
for i, l in enumerate(lines):
    if "github.event.inputs.DROID_SPACES == 'true' && ' [DS]' || '' }}" in l:
        lines[i] = l.replace("github.event.inputs.DROID_SPACES == 'true' && ' [DS]' || '' }}", "github.event.inputs.DROID_SPACES == 'true' && ' [DS]' || '' }}${{ github.event.inputs.NOMOUNT == 'true' && ' [NoMount]' || '' }}", 1)
    if 'echo "Selected DROID_SPACES:' in l:
        lines.insert(i + 1, '          echo "Selected NOMOUNT: ${{ github.event.inputs.NOMOUNT }}"\n')
        break
open(p, 'w', encoding='utf-8').write(''.join(lines))
PYWF
  git -C "$repo" config user.email "github-actions[bot]@users.noreply.github.com"
  git -C "$repo" config user.name "github-actions[bot]"
  git -C "$repo" add "$wf"
  git -C "$repo" commit -q -m "workflow: add NOMOUNT input for NoMount v2.3.1 integration"
  git -C "$repo" push -q origin HEAD:FinaSU
}
__ds_add_nomount_input || true

# --- SUSFS 默认用最新：SUSFS_META 为空时跳过旧的 android12-5.10 pin，回落到分支 HEAD ---
git() {
  local _arg
  for _arg in "$@"; do
    if [ "$_arg" = "5436438b5cc77f146e04f71070da153dabe17a9d" ]; then
      echo "::warning::SUSFS 默认最新：跳过旧 pin 5436438b...，使用分支最新 HEAD"
      return 1
    fi
  done
  command git "$@"
}
