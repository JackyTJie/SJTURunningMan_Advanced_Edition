# Motion trajectory model v2

Desktop, Android, iOS and HarmonyOS independently implement the same model for motion-data research and local previews. A fixed seed reproduces coordinates, times, steps and segmentation. Record and segment UUIDs remain unique. App versions are unchanged.

## Evidence and limitations

This change uses the supplied November 30, 2026 collection analysis, trajectory verification, GPS reconstruction and shuttle-run/cycling comparison reports. The recovered local record was read locally: 9 segments, 503 list entries, 495 unique timestamps and a final step snapshot of 904. Raw records and identity fields are excluded from the repository and fixtures.

A local historical database snapshot does not establish the bytes received online or server scoring rules. Approximately 1/2-second saved intervals do not establish a clock or deliberate frame-dropping mechanism. Motion deviations combine turning, acceleration, measurement error and filtering. The 2.04 km reference is cycling and does not directly calibrate jogging speed or human cadence. Random-process parameters below are simulation assumptions.

## Model pipeline

1. **Coordinates and geometry:** BD09 route input is converted to GCJ02 using the standard approximate inverse, replacing constant coordinate translation. A local east/north metric approximation removes adjacent points closer than 1 cm. Routes whose endpoints are within 15 m become loops with random origins and directions; open routes repeat out and back, starting up to 25 m along the route. General corners over 15 degrees receive bounded quadratic Bézier transitions. Near-180-degree reversals retain their route geometry and slow down, avoiding degenerate arcs.
2. **Dynamics:** A hidden 1 Hz grid integrates distance with the trapezoidal rule. It includes startup, cruise, gradual drift, turn deceleration, optional mid-run slowing and cooldown. Without a custom pace range, base speed is 2.75–3.55 m/s subject to rule-derived speed bounds; with a user dynamic pace range (`3'00"–9'00"/km`, default `4'30"–6'00"/km`), cruise speed follows a progressive fatigue curve (`frac^1.35`) clamped within the rule-derived safe speed window. OU reversion is 0.06–0.10 with innovation SD 0.14–0.20 m/s. Cooldown lasts at least 4–8 seconds and ends after hidden speed reaches at most 0.9 m/s. An unusable rule range fails explicitly instead of clamping reported pace.
3. **Steps:** Speed determines running, walking or stationary cadence, with correlated cadence variation. Personal cadence is also constrained by cruise speed to avoid drawing incompatible slow speeds and high cadences. Integrated steps are floored; an 8% delayed refresh merges counts into later snapshots. Steps start at zero and never decrease. They are simulated counts, not reconstructed sensor events.
4. **Position observations:** Each run draws a lane offset, slow sinusoidal drift and correlated tangent/normal errors, plus 0.08 m high-frequency observation variation. A causal `[0.15, 0.70, 0.15]` three-point position filter adds approximately one second of latency; the first observation pads the initial history. Error parameters are not device accuracy estimates.
5. **Sampling and precision:** A two-state model selects 1/2-second observations from the hidden grid. The run-specific skip parameter is 0.22–0.33, with consecutive 2-second probability 0.85 times that parameter. Times use a fixed initial millisecond phase, integer grid indices and bounded independent callback variation, without accumulated clock drift. Coordinates are rounded to seven decimals before distances are calculated. `location` strips trailing zeros and agrees numerically with `latLng`, using a fixed decimal separator.
6. **Classification and stopping:** Pace uses at most the latest 20 observations. Fewer than three points initially classify as normal; a window shorter than 1 m is too slow, otherwise rule bounds decide. Cooldown begins after actual rounded observation edges classified as normal reach the requested target plus 15–60 m. The old fixed `/ 0.9` distance compensation is removed.

The mobile `intervalSeconds` argument remains for call compatibility and no longer controls sampling. Open-route repetition, full-route mode and preview statistics remain available. Coordinate conversion changes old route preview positions; imported routes should be rechecked on the updated map.

## Segmentation and summary contract

- Classification applies to the edge ending at the current point. A new class starts a segment at the preceding point, which also ends the old segment. Adjacent segments share one point and each movement edge is counted once. A single-point `stop` segment is appended.
- Local collection `tstate` is an integer: 0 for normal/stop, 1 for too slow, 2 for too fast. Server score-detail states have different semantics.
- Segment `distance` is 0.01 plus summed adjacent-point spherical distances. `duration` is the floored endpoint time difference in seconds. `counts` is the segment list length.
- `spavg = floor(non-stop duration sum / ((non-stop distance sum + 0.01) / 1000))`, in integer seconds/km. The result is neither rounded to whole minutes nor clamped.
- `fravg = 0`, `state = "0"`, `signpoints = []`. Extra `stime`/`etime` fields are removed. Compatibility of these changes has not been checked against the live service; validation excludes authentication and upload.
- Preview distance uses the unique observation path, and preview duration uses full endpoint elapsed time. Segment distance initializers and per-segment duration flooring explain differences from segment sums.

Window classification cannot guarantee every normal segment's full-segment average falls inside the same pace bounds. Locally classified distance is not a prediction of credited distance.

## Offline reproduction and checks

Run from the repository root. Output files are created without overwriting existing experiment files:

```bash
cargo run --locked -p sjturunningman --example simulate -- /tmp/motion-study 50
python3 scripts/analyze_motion.py --generated /tmp/motion-study --output /tmp/motion-statistics.json
# Optional local reference; output contains aggregate statistics, not raw points or identity fields.
python3 scripts/analyze_motion.py --generated /tmp/motion-study --reference /path/to/record.json --output /tmp/motion-comparison.json
```

The Rust example defaults to the built-in route, a 1.2 km target and seeds 0–49. An optional BD09 route file follows the count argument. Outputs contain `synthetic: true`, model version and seed. The example creates no network session. KS comparisons report descriptive D statistics, without independent-sample significance claims for correlated trajectory points or claims of equivalence.

`tests/fixtures/motion-v2.json` contains only the built-in repository route and synthetic results for three seeds. Rust compares every point; Android, Swift and the HarmonyOS host check compare SHA-256 hashes of complete coordinate/time/step streams plus counts, distances and seconds/km pace. UUIDs are excluded. The HarmonyOS host check substitutes unused system file modules; actual ArkTS compilation is also required.

```bash
cargo test --workspace --locked
cd apps/android && ./gradlew test
# Return to repository root. Swift checks use real iOS core sources without app signing.
swiftc -o /tmp/check-motion scripts/check_motion_swift.swift apps/ios/SJTURunningMan/{DataGenerator,GpsUtil,TaskModels,AppConfig}.swift
/tmp/check-motion
node scripts/check_motion_harmony.cjs
cd apps/harmonyos && ./hvigorw --mode module -p product=default -p module=entry@default assembleHap
```

The HarmonyOS host check needs an installed TypeScript package, optionally specified with `TYPESCRIPT_PATH`. It also checks desktop dependencies and the bundled macOS DevEco installation.

## Statistical acceptance scope

Fifty seeds test increasing timestamps, nondecreasing steps, matching coordinate representations, identical shared boundaries, distance/duration formulas, sufficient locally normal distance and rejection of invalid inputs. Interval fractions vary in finite samples. Each observation has at most ±55 ms variation, so worst-case consecutive gaps are 870–1130 / 1870–2130 ms rather than strict 900–1100 / 1900–2100 ms ranges.

Hidden OU speed and coordinate-derived speed have different correlations. The analysis tool interpolates positions onto a 1 Hz grid and reports observed-speed ACF after excluding the first/last 30 seconds; turns and slowdowns remain, so this need not equal a hidden OU coefficient. Four-second center deviation also contains curvature and is not labeled GPS noise. Random lane offsets do not guarantee a minimum separation between every pair of runs.

## Measurements from this 50-run offline check

Built-in route, 1.2 km target, seeds 0–49; ranges are minima/maxima across runs:

| Metric | Range / interpretation |
| --- | --- |
| Locally normal distance | 1250.43–1317.81 m; all reached the 1200 m target |
| Mean stride length | 0.973–1.217 m |
| Millisecond phase circular SD | 7.92–11.09 ms |
| Per-run median 4 s center deviation | 0.348–0.531 m, including curvature |
| Per-run median 1 s velocity-vector change rate | 0.255–0.422 m/s² |
| Coordinate-derived cruise speed ACF(1) | 0.583–0.815; median across runs 0.719 |
| Coordinate-derived cruise speed ACF(5) | −0.015–0.537; median across runs 0.304 |

The proposed observed-speed ACF(1) range of 0.85–0.96 and ACF(5) range of 0.45–0.85 are therefore not met. Those ranges, per-run interval fractions and minimum separation between arbitrary runs are not hard guarantees. Further calibration needs more labeled running activities and separate treatment of hidden dynamics and position-observation filtering.
