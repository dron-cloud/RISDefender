# Deterministic per-RIS mock near-RT RIC xApp

The C++ xApp now has an additive `--per-ris` mode implementing the paper's
geometry-based candidate synthesis, projected/refined candidates, per-RIS OR
feasibility, geometric Top-K ranking, CSI-RS/KPM selection, separate validation,
and deploy/fallback state machine.

## Build

```bash
cmake -S cpp -B cpp/build
cmake --build cpp/build --parallel
ctest --test-dir cpp/build --output-on-failure
```

## Start mock O-DU and O-CU

Terminal 1:
```bash
./cpp/build/oran_odu_mock
```

Terminal 2:
```bash
./cpp/build/oran_ocu_mock
```

## Start proposed xApp

Terminal 3:
```bash
./cpp/build/oran_ris_xapp --mock --per-ris \
  --per-ris-config cpp/config/per_ris_close_ris.cfg
```

The per-RIS xApp listens to KPM1 on UDP 39001 and CSI2 on 39003. It sends
64-element O-RU phase commands using OWGT to UDP 39006 and 400-element
authorized-RIS phase commands using RISC to UDP 39002.

## Start MATLAB closed-loop plant

Do NOT start `startMockRISController` or `startMockORUWeightController` for
this experiment because the closed-loop plant itself owns UDP 39002 and 39006.

```matlab
projectRoot = "/Users/dron/Downloads/oran_ris_twin_gptoss_testbed";
restoredefaultpath
addpath(genpath(fullfile(projectRoot,"matlab")))
rehash toolboxcache
results = runMockPerRISXAppExperiment(projectRoot);
```

The plant applies each OWGT/RISC command before computing the next frame, then
sends paired CSI2/KPM1 reports back through the existing O-DU/O-CU path.
