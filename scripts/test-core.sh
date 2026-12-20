#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
cd "$REPO_ROOT"

AGENT_MODE=0
if [[ "${AGENT_COMPACT:-0}" == "1" ]]; then
  AGENT_MODE=1
fi
FILTER_PATTERN=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --agent)
      AGENT_MODE=1
      shift
      ;;
    --filter)
      if [[ $# -lt 2 || -z "$2" ]]; then
        echo "Usage: $0 [--agent] [--filter <TestTargetOrMethod>]" >&2
        exit 2
      fi
      FILTER_PATTERN="$2"
      shift 2
      ;;
    --filter=*)
      FILTER_PATTERN="${1#--filter=}"
      if [[ -z "$FILTER_PATTERN" ]]; then
        echo "Usage: $0 [--agent] [--filter <TestTargetOrMethod>]" >&2
        exit 2
      fi
      shift
      ;;
    -h|--help)
      echo "Usage: $0 [--agent] [--filter <TestTargetOrMethod>]"
      exit 0
      ;;
    *)
      echo "Usage: $0 [--agent] [--filter <TestTargetOrMethod>]" >&2
      exit 2
      ;;
  esac
done

# Note: Official Docker Hub `swift:6.2-slim` ships runtime shared libraries only (no `swift` compiler);
# `swift:6.2` is the official Swift 6.2 toolchain image required to run `swift test`.
REQUESTED_IMAGE="${LUNA_SWIFT_DOCKER_IMAGE:-swift:6.2}"
if [[ "$REQUESTED_IMAGE" != "swift:6.2" ]] && docker image inspect "$REQUESTED_IMAGE" >/dev/null 2>&1; then
  if ! docker run --rm "$REQUESTED_IMAGE" sh -c 'command -v swift >/dev/null 2>&1'; then
    echo "  [WARN] ${REQUESTED_IMAGE} is a runtime-only image without 'swift'; falling back to swift:6.2 toolchain." >&2
    REQUESTED_IMAGE="swift:6.2"
  fi
fi

SCRATCH_DIR=".build-linux"
mkdir -p "${REPO_ROOT}/${SCRATCH_DIR}" "${REPO_ROOT}/${SCRATCH_DIR}/luna-engine-core"

ENGINE_CORE_CMD="swift test --package-path Packages/LunaEngineCore --scratch-path /workspace/${SCRATCH_DIR}/luna-engine-core"
LUNA_CORE_CMD="swift test --scratch-path /workspace/${SCRATCH_DIR}"
if [[ -n "$FILTER_PATTERN" ]]; then
  printf -v ESC_FILTER '%q' "$FILTER_PATTERN"
  ENGINE_CORE_CMD+=" --filter ${ESC_FILTER}"
  LUNA_CORE_CMD+=" --filter ${ESC_FILTER}"
fi

DOCKER_SCRIPT="set -e
rc=0
echo '===PKG:LunaEngineCore==='
${ENGINE_CORE_CMD} || rc=1
echo '===PKG:LunaCore==='
${LUNA_CORE_CMD} || rc=1
exit \$rc"

DOCKER_CMD=(
  docker run --rm
  --user "$(id -u):$(id -g)"
  -e HOME=/tmp
  -v "${REPO_ROOT}:/workspace"
  -w /workspace
  "${REQUESTED_IMAGE}"
  bash -c "$DOCKER_SCRIPT"
)

if [[ "$AGENT_MODE" -eq 0 ]]; then
  if [[ -n "$FILTER_PATTERN" ]]; then
    echo "==> [LunaEngineCore + LunaCore] Running Linux x86_64 Swift tests in ${REQUESTED_IMAGE} (filter=${FILTER_PATTERN})..."
  else
    echo "==> [LunaEngineCore + LunaCore] Running Linux x86_64 Swift tests in ${REQUESTED_IMAGE}..."
  fi
  "${DOCKER_CMD[@]}"
  echo "==> [LunaEngineCore + LunaCore] All Linux Swift tests passed."
  exit 0
fi

python3 -B - "${REQUESTED_IMAGE}" "${FILTER_PATTERN}" "${DOCKER_CMD[@]}" <<'PY'
import re
import subprocess
import sys
import time

image = sys.argv[1]
filter_pattern = sys.argv[2]
cmd = sys.argv[3:]
t0 = time.monotonic()
proc = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace")
elapsed = time.monotonic() - t0
out = proc.stdout or ""

if proc.returncode == 0:
    sections = re.split(r"^===PKG:([^=]+)===\s*$", out, flags=re.M)
    total_pass = 0
    matched_any_pkg = False
    for idx in range(1, len(sections), 2):
        sec_out = sections[idx + 1] if idx + 1 < len(sections) else ""
        exec_matches = list(re.finditer(r"Executed\s+(\d+)\s+tests?,\s+with\s+(\d+)\s+failures?", sec_out))
        parallel_max = max((int(m.group(1)) for m in re.finditer(r"^\[\d+/(\d+)\]\s+Testing\s+", sec_out, re.M)), default=0)
        st_pass = sum(int(m.group(1)) for m in re.finditer(r"✔\s+Test run with\s+(\d+)\s+tests?\s+in\s+\d+\s+suites?\s+passed", sec_out))
        xc_pass = int(exec_matches[-1].group(1)) if exec_matches else parallel_max
        pkg_pass = xc_pass + st_pass
        if pkg_pass > 0:
            matched_any_pkg = True
        total_pass += pkg_pass
    if filter_pattern and not matched_any_pkg:
        print("warning: No matching test cases were run", file=sys.stderr)
    print(f"[OK] luna-core-tests: {total_pass} pass, 0 fail in {elapsed:.1f}s ({image})")
    sys.exit(0)

NOISE_PATTERNS = [
    re.compile(r"^===PKG:[^=]+===$"),
    re.compile(r"^\[\d+/\d+\]\s+(?:Planning build|Write |Compiling |Emitting module |Wrapping AST |Linking |Testing |Generating |\S+\.swift$)"),
    re.compile(r"^(?:Building for (?:debugging|production)\.\.\.|Build complete!)"),
    re.compile(r"^Test (?:Case|Suite) '.*' (?:started at |passed)"),
    re.compile(r"^\s*Executed \d+ tests?, with 0 failures"),
    re.compile(r"^[◇↳✔]"),
]
lines = out.splitlines()
filtered = [ln for ln in lines if not any(p.search(ln) for p in NOISE_PATTERNS)]
while filtered and not filtered[0].strip():
    filtered.pop(0)
while filtered and not filtered[-1].strip():
    filtered.pop()
if not filtered:
    filtered = [ln for ln in lines if ln.strip()][-40:]
for ln in filtered:
    print(ln, file=sys.stderr)
print(f"[FAIL] luna-core-tests: exit={proc.returncode} in {elapsed:.1f}s ({image})", file=sys.stderr)
sys.exit(proc.returncode)
PY
