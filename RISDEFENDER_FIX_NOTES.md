# RISDefender mock-stack control-path fix

This source update fixes the `No OWGT commands were received` failure and the
control-protocol mismatches found while tracing the MATLAB/C++ software-in-the-loop
path.

## Root causes fixed

1. `runMockPerRISXAppExperiment.m` could run 500 MATLAB frames without starting
   or checking the external C++ O-DU/O-CU/xApp stack. The experiment now starts
   the stack automatically by default and stops only a stack that it started.
2. The MATLAB OWGT v2 decoder did not match the current C++ serializer field
   order. The corrected 64-element OWGT v2 packet is 100 bytes.
3. The MATLAB RISC v2 decoder interpreted rows as an element count and used the
   wrong sequence/timestamp offsets. The corrected 20x20 RISC v2 packet is 440
   bytes.
4. Nominal S1 serving-state synchronization was referenced by the plant but no
   MATLAB SERV encoder was present. `encodeServingStateCommand.m` now generates
   the exact 486-byte packet expected by `ServingSyncReceiver` on UDP 39008.
5. The mock stack launcher now rebuilds edited C++ source before a fresh launch,
   verifies that all three processes survive startup, and is idempotent for a
   stack it previously started.
6. The obsolete RISC packet-size assertion in `test_optimizer.cpp` expected 428
   bytes. It now verifies the current 440-byte RISC v2 and 100-byte OWGT v2
   serializers.
7. The MATLAB plant now fails early if neither OWGT nor RISC arrives during the
   startup grace period instead of wasting all 500 frames.

## Canonical UDP map

- 39000: MATLAB KPM1 -> mock O-DU
- 39005: mock O-DU -> mock O-CU
- 39001: mock O-CU -> near-RT RIC xApp KPM input
- 39003: CSI2 -> xApp (optional for deterministic per-RIS mode)
- 39004: xApp -> mock O-DU BCTL
- 39006: xApp -> MATLAB OWGT actuator
- 39002: xApp -> MATLAB RISC actuator
- 39008: MATLAB nominal SERV state -> xApp

## Validation performed

The patched C++ source configures and builds successfully. `ctest` passes all
four repository tests, including the updated v2 control-protocol assertions:

- optimizer: PASS
- ai_policy: PASS
- generated_equivalence: PASS
- per_ris_restore: PASS

MATLAB itself is not installed in the execution environment used to prepare this
patch, so the final MATLAB run must be executed on the target MATLAB machine.

## 2026-09-21 stale-process startup fix

The launcher now recognizes and terminates orphaned `oran_ris_xapp`,
`oran_odu_mock`, and `oran_ocu_mock` processes before a fresh launch. This
fixes startup failures such as an old xApp holding UDP 39001 with no matching
PID file. Unrelated processes are never killed: if a required UDP port remains
occupied by a non-RISDefender process, startup still aborts and prints `lsof`.


## v3 macOS MATLAB launcher fix

- Adds `/opt/homebrew/bin` and `/usr/local/bin` to PATH because MATLAB started
  from Finder/Dock frequently does not inherit the interactive shell PATH.
- Resolves CMake from `command -v`, Apple Silicon Homebrew, Intel Homebrew, or
  the official CMake.app location.
- If CMake is genuinely unavailable but all three C++ mock executables already
  exist, the launcher reuses those binaries instead of failing.
- If neither CMake nor built executables exist, startup stops immediately with
  an actionable `brew install cmake` message.
- Removes `mapfile`, which is unavailable in the macOS system Bash 3.2.


## v4: controller-readiness barrier (2026-09-21)

The v3 launcher considered the stack ready one second after process creation.
That was incorrect for deterministic `--per-ris` mode because
`DeterministicPerRisDefense` constructs the full geometric candidate pool before
`ServingSyncReceiver` binds UDP 39008. Measured startup in a clean trace was
approximately 9.6 s, while MATLAB aborted after ten 100-ms frames (about 1 s).

v4 waits up to 60 s (override with `RISDEFENDER_STARTUP_TIMEOUT_SECONDS`) for
the actual receiving sockets owned by the expected PIDs:

- O-DU: UDP 39000
- O-CU: UDP 39005
- xApp: UDP 39001, 39003, and crucially SERV UDP 39008

Only then does it print `STACK_READY=1` and return to MATLAB. The experiment
wrapper requires that marker for a freshly launched stack. The command-return
safety grace is also increased from 10 to 30 frames, but readiness is enforced
by the socket barrier rather than by sleeping inside the PHY experiment.
