#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LOGDIR="$ROOT/results/mock_per_ris_stack_logs"
mkdir -p "$LOGDIR"

# First stop PIDs recorded by this project.
for name in xapp ocu odu; do
  pidfile="$LOGDIR/$name.pid"
  if [[ -f "$pidfile" ]]; then
    pid="$(cat "$pidfile" 2>/dev/null || true)"
    if [[ -n "$pid" ]]; then
      kill "$pid" 2>/dev/null || true
    fi
    rm -f "$pidfile"
  fi
done

sleep 0.3

# Also remove orphaned copies of the three known mock binaries. This handles
# MATLAB/Terminal termination that left a process alive after its PID file was
# lost. No unrelated process names are touched.
for pattern in oran_ris_xapp oran_odu_mock oran_ocu_mock; do
  while IFS= read -r pid; do
    [[ -n "$pid" ]] || continue
    cmd="$(ps -p "$pid" -o command= 2>/dev/null || true)"
    case "$cmd" in
      *oran_ris_xapp*|*oran_odu_mock*|*oran_ocu_mock*)
        kill "$pid" 2>/dev/null || true
        ;;
    esac
  done < <(pgrep -f "$pattern" 2>/dev/null || true)
done

sleep 0.3

echo "Mock per-RIS stack stopped."
