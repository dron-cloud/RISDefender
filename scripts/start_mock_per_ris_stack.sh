#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILD="$ROOT/cpp/build"
LOGDIR="$ROOT/results/mock_per_ris_stack_logs"
CSVLOG="$LOGDIR/per_ris_events.csv"
mkdir -p "$LOGDIR"

is_alive() {
  local pidfile="$1"
  [[ -f "$pidfile" ]] || return 1
  local pid
  pid="$(cat "$pidfile" 2>/dev/null || true)"
  [[ -n "$pid" ]] && kill -0 "$pid" 2>/dev/null
}

pid_command() {
  local pid="$1"
  ps -p "$pid" -o command= 2>/dev/null || true
}

is_our_mock_process() {
  local pid="$1"
  local cmd
  cmd="$(pid_command "$pid")"
  case "$cmd" in
    *oran_ris_xapp*|*oran_odu_mock*|*oran_ocu_mock*) return 0 ;;
    *) return 1 ;;
  esac
}

port_pids() {
  local port="$1"
  lsof -nP -t -iUDP:"$port" 2>/dev/null | sort -u || true
}

# Kill only recognized stale processes from this mock stack.  Never kill an
# unrelated process merely because it happens to use one of our UDP ports.
cleanup_recognized_stale_processes() {
  local ports=(39000 39001 39003 39004 39005 39008)
  local pids=()
  local p pid

  for p in "${ports[@]}"; do
    while IFS= read -r pid; do
      [[ -n "$pid" ]] || continue
      pids+=("$pid")
    done < <(port_pids "$p")
  done

  # De-duplicate PIDs without mapfile/readarray so this works with the
  # macOS system Bash 3.2 shipped in /bin/bash.
  local unique_pids=()
  local seen=" "
  for pid in "${pids[@]:-}"; do
    [[ -n "$pid" ]] || continue
    case "$seen" in
      *" $pid "*) ;;
      *)
        unique_pids+=("$pid")
        seen+="$pid "
        ;;
    esac
  done

  for pid in "${unique_pids[@]:-}"; do
    [[ -n "$pid" ]] || continue
    if is_our_mock_process "$pid"; then
      echo "Stopping stale RISDefender mock process PID=$pid: $(pid_command "$pid")"
      kill "$pid" 2>/dev/null || true
    fi
  done

  # Also clean orphaned mock binaries that may not currently own a checked
  # port but can race with the fresh launch.
  for pattern in oran_ris_xapp oran_odu_mock oran_ocu_mock; do
    while IFS= read -r pid; do
      [[ -n "$pid" ]] || continue
      if is_our_mock_process "$pid"; then
        echo "Stopping orphaned $pattern PID=$pid"
        kill "$pid" 2>/dev/null || true
      fi
    done < <(pgrep -f "$pattern" 2>/dev/null || true)
  done

  sleep 0.5

  # Escalate only for recognized stack processes that ignored SIGTERM.
  for p in "${ports[@]}"; do
    while IFS= read -r pid; do
      [[ -n "$pid" ]] || continue
      if is_our_mock_process "$pid"; then
        echo "Force-stopping stale RISDefender process PID=$pid on UDP $p"
        kill -9 "$pid" 2>/dev/null || true
      fi
    done < <(port_pids "$p")
  done
}

# Idempotent startup: if all three processes launched by this copy of the
# project are still alive, keep them and return success.
if is_alive "$LOGDIR/odu.pid" && \
   is_alive "$LOGDIR/ocu.pid" && \
   is_alive "$LOGDIR/xapp.pid"; then
  echo "STACK_ALREADY_RUNNING=1"
  echo "Mock per-RIS stack is already running."
  exit 0
fi

# Remove dead/stale PID files.
for name in xapp ocu odu; do
  pidfile="$LOGDIR/$name.pid"
  if [[ -f "$pidfile" ]] && ! is_alive "$pidfile"; then
    rm -f "$pidfile"
  fi
done

# A partially running old stack is more dangerous than no stack: MATLAB can
# send 500 KPMs to an obsolete xApp while the new process never starts. Clean
# recognized stale mock binaries first, then require every port to be free.
cleanup_recognized_stale_processes

# These are ports bound by the C++ stack. OWGT 39006 and RISC 39002 are
# destinations bound by MATLAB and therefore intentionally excluded here.
for p in 39000 39001 39003 39004 39005 39008; do
  if lsof -nP -iUDP:"$p" >/dev/null 2>&1; then
    echo "UDP $p is still in use by an unrelated process; refusing to kill it." >&2
    lsof -nP -iUDP:"$p" >&2 || true
    exit 1
  fi
done

# MATLAB launched from the macOS GUI often receives a reduced PATH and cannot
# see Homebrew tools even when they are installed. Add the standard Apple
# Silicon and Intel Homebrew locations before resolving CMake.
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"

find_cmake() {
  if command -v cmake >/dev/null 2>&1; then
    command -v cmake
    return 0
  fi

  for candidate in \
      /opt/homebrew/bin/cmake \
      /usr/local/bin/cmake \
      /Applications/CMake.app/Contents/bin/cmake; do
    if [[ -x "$candidate" ]]; then
      printf '%s\n' "$candidate"
      return 0
    fi
  done

  return 1
}

CMAKE_BIN="$(find_cmake || true)"

required_binaries=(
  "$BUILD/oran_odu_mock"
  "$BUILD/oran_ocu_mock"
  "$BUILD/oran_ris_xapp"
)

have_binaries=1
for exe in "${required_binaries[@]}"; do
  if [[ ! -x "$exe" ]]; then
    have_binaries=0
    break
  fi
done

if [[ -n "$CMAKE_BIN" ]]; then
  echo "Using CMake: $CMAKE_BIN"
  "$CMAKE_BIN" -S "$ROOT/cpp" -B "$BUILD"
  "$CMAKE_BIN" --build "$BUILD" --parallel
elif [[ "$have_binaries" -eq 1 ]]; then
  echo "WARNING: CMake was not found in the MATLAB shell environment." >&2
  echo "Reusing existing C++ executables from: $BUILD" >&2
  echo "Install/restore CMake before relying on source changes being rebuilt." >&2
else
  cat >&2 <<'EOF'
CMake was not found and the required C++ executables are not already built.

On macOS, install CMake with Homebrew:
  brew install cmake

If Homebrew itself is not visible inside MATLAB but CMake is already installed,
this launcher checks these locations automatically:
  /opt/homebrew/bin/cmake
  /usr/local/bin/cmake
  /Applications/CMake.app/Contents/bin/cmake

After installing CMake, rerun runMockPerRISXAppExperiment from MATLAB.
EOF
  exit 127
fi

rm -f "$CSVLOG"
: >"$LOGDIR/odu.log"
: >"$LOGDIR/ocu.log"
: >"$LOGDIR/xapp.log"

"$BUILD/oran_odu_mock" >"$LOGDIR/odu.log" 2>&1 &
echo $! >"$LOGDIR/odu.pid"

"$BUILD/oran_ocu_mock" >"$LOGDIR/ocu.log" 2>&1 &
echo $! >"$LOGDIR/ocu.pid"

"$BUILD/oran_ris_xapp" --mock --per-ris \
  --per-ris-config "$ROOT/cpp/config/per_ris_close_ris.cfg" \
  --per-ris-csv "$CSVLOG" \
  >"$LOGDIR/xapp.log" 2>&1 &
echo $! >"$LOGDIR/xapp.pid"

# -------------------------------------------------------------------------
# Readiness barrier
#
# The deterministic per-RIS controller builds the full geometric candidate
# pool in its constructor.  On a laptop this can take several seconds.  The
# xApp binds KPM/CSI first, but SERV (39008) is bound only after candidate
# construction completes.  Process-alive is therefore NOT equivalent to
# controller-ready.  MATLAB must not start its 100-ms frame loop until the
# complete mock path is ready.
# -------------------------------------------------------------------------

port_owned_by_pid() {
  local port="$1"
  local pidfile="$2"
  [[ -f "$pidfile" ]] || return 1
  local pid
  pid="$(cat "$pidfile" 2>/dev/null || true)"
  [[ -n "$pid" ]] || return 1
  kill -0 "$pid" 2>/dev/null || return 1
  lsof -nP -a -p "$pid" -iUDP:"$port" 2>/dev/null | grep -q "UDP"
}

STARTUP_TIMEOUT_SECONDS="${RISDEFENDER_STARTUP_TIMEOUT_SECONDS:-60}"
STARTUP_POLL_SECONDS="${RISDEFENDER_STARTUP_POLL_SECONDS:-0.10}"
MAX_STARTUP_POLLS=$((STARTUP_TIMEOUT_SECONDS * 10))

ready=0
poll=0
while [[ "$poll" -lt "$MAX_STARTUP_POLLS" ]]; do
  # Fail immediately if a process dies while the xApp is building candidates.
  failed=0
  for name in odu ocu xapp; do
    if ! is_alive "$LOGDIR/$name.pid"; then
      echo "$name failed during startup/readiness wait." >&2
      failed=1
    fi
  done

  if [[ "$failed" -ne 0 ]]; then
    break
  fi

  # Full readiness means every receiving stage is bound, especially SERV
  # 39008.  The SERV socket is created only after DeterministicPerRisDefense
  # finishes its expensive candidate-pool initialization.
  if port_owned_by_pid 39000 "$LOGDIR/odu.pid" &&      port_owned_by_pid 39005 "$LOGDIR/ocu.pid" &&      port_owned_by_pid 39001 "$LOGDIR/xapp.pid" &&      port_owned_by_pid 39003 "$LOGDIR/xapp.pid" &&      port_owned_by_pid 39008 "$LOGDIR/xapp.pid"; then
    ready=1
    break
  fi

  sleep "$STARTUP_POLL_SECONDS"
  poll=$((poll + 1))
done

if [[ "$ready" -ne 1 ]]; then
  echo "Mock per-RIS stack did not become control-ready within ${STARTUP_TIMEOUT_SECONDS}s." >&2
  echo "Expected bindings:" >&2
  echo "  O-DU : UDP 39000" >&2
  echo "  O-CU : UDP 39005" >&2
  echo "  xApp : UDP 39001, 39003, 39008" >&2
  echo "----- current UDP owners -----" >&2
  for p in 39000 39001 39003 39005 39008; do
    lsof -nP -iUDP:"$p" >&2 || true
  done
  echo "----- O-DU log -----" >&2
  cat "$LOGDIR/odu.log" >&2 || true
  echo "----- O-CU log -----" >&2
  cat "$LOGDIR/ocu.log" >&2 || true
  echo "----- xApp log -----" >&2
  cat "$LOGDIR/xapp.log" >&2 || true
  "$ROOT/scripts/stop_mock_per_ris_stack.sh" >/dev/null 2>&1 || true
  exit 1
fi

echo "STACK_READY=1"
echo "All mock-stack receive sockets are bound; RISDefender candidate initialization is complete."

echo "STACK_STARTED=1"
echo "Mock per-RIS stack started."
echo "Logs: $LOGDIR"
echo "Structured CSV: $CSVLOG"
echo "OWGT destination: UDP 39006 (MATLAB plant)"
echo "RISC destination: UDP 39002 (MATLAB plant)"
echo "Run MATLAB: results = runMockPerRISXAppExperiment(\"$ROOT\");"
