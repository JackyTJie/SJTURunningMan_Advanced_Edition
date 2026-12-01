#!/usr/bin/env python3
"""Offline descriptive comparison. Never modifies input records or makes requests.

KS D is descriptive: autocorrelated points and a single reference activity do not
justify the usual independent-sample p-value or a population equivalence claim.
"""
import argparse
from bisect import bisect_right
import json
import math
from pathlib import Path
import statistics


def quantile(values, fraction):
    if not values:
        return None
    values = sorted(values)
    i = (len(values) - 1) * fraction
    lo = int(i)
    return values[lo] + (values[min(lo + 1, len(values) - 1)] - values[lo]) * (i - lo)


def distribution(values):
    return {"n": len(values), "p05": quantile(values, .05),
            "median": quantile(values, .5), "p95": quantile(values, .95)}


def haversine(a, b):
    lon1, lat1 = map(math.radians, a)
    lon2, lat2 = map(math.radians, b)
    h = math.sin((lat2-lat1)/2)**2 + math.cos(lat1)*math.cos(lat2)*math.sin((lon2-lon1)/2)**2
    return 12742000 * math.asin(math.sqrt(min(1, h)))


def acf(values, lag):
    if len(values) <= lag:
        return None
    mean = statistics.mean(values)
    denom = sum((v-mean)**2 for v in values)
    return sum((a-mean)*(b-mean) for a, b in zip(values, values[lag:])) / denom if denom else None


def ks_distance(a, b):
    if not a or not b:
        return None
    a, b = sorted(a), sorted(b)
    return max(abs(bisect_right(a, x)/len(a) - bisect_right(b, x)/len(b)) for x in sorted(set(a+b)))


def features(records):
    points = []
    for record in records:
        for track in record["tracks"]:
            for point in track["points"]:
                if points and point["locatetime"] == points[-1]["locatetime"]:
                    if point != points[-1]:
                        raise ValueError("Conflicting points at a shared boundary")
                else:
                    points.append(point)
    times = [p["locatetime"] for p in points]
    if len(times) < 3 or any(b <= a for a, b in zip(times, times[1:])):
        raise ValueError("Need at least three strictly ordered unique times")
    coords = [(p["latLng"]["longitude"], p["latLng"]["latitude"]) for p in points]
    intervals = [b-a for a, b in zip(times, times[1:])]
    distances = [haversine(a, b) for a, b in zip(coords, coords[1:])]
    speeds = [d/(dt/1000) for d, dt in zip(distances, intervals)]
    angles = [t % 1000 * 2*math.pi/1000 for t in times]
    resultant = math.hypot(statistics.mean(map(math.cos, angles)), statistics.mean(map(math.sin, angles)))
    phase_sd = math.sqrt(-2*math.log(min(1, max(resultant, 1e-300)))) * 1000/(2*math.pi)
    sx = 6371000 * math.pi/180 * math.cos(math.radians(coords[0][1]))
    sy = 6371000 * math.pi/180
    xy = [((lon-coords[0][0])*sx, (lat-coords[0][1])*sy) for lon, lat in coords]

    def interpolate(t):
        i = min(len(times)-2, max(0, bisect_right(times, t)-1))
        f = (t-times[i])/(times[i+1]-times[i])
        return tuple(a+(b-a)*f for a, b in zip(xy[i], xy[i+1]))

    center = []
    for t, p in zip(times, xy):
        if times[0]+2000 <= t <= times[-1]-2000:
            before, after = interpolate(t-2000), interpolate(t+2000)
            center.append(math.hypot(*(p[k]-(before[k]+after[k])/2 for k in range(2))))
    # Resample positions to 1 Hz before reporting lag in seconds. Includes dynamics and noise.
    regular = [interpolate(t) for t in range(times[0], times[-1]+1, 1000)]
    vectors = [(b[0]-a[0], b[1]-a[1]) for a, b in zip(regular, regular[1:])]
    acceleration = [math.hypot(b[0]-a[0], b[1]-a[1]) for a, b in zip(vectors, vectors[1:])]
    cruise = [math.hypot(*v) for v in vectors[30:-30]]
    steps = [p["step"] for p in points]
    normal_distance = sum(max(0.0, track["distance"] - 0.01) for record in records
                          for track in record["tracks"] if track["status"] == "normal")
    return {"normal_distance_m": normal_distance, "points": len(points), "duration_s": (times[-1]-times[0])/1000,
            "distance_m": sum(distances), "final_step": steps[-1],
            "steps_monotonic": all(b>=a for a, b in zip(steps, steps[1:])),
            "mean_stride_m": sum(distances)/(steps[-1]-steps[0]) if steps[-1]>steps[0] else None,
            "one_second_fraction": sum(900<=dt<=1100 for dt in intervals)/len(intervals),
            "two_second_fraction": sum(1900<=dt<=2100 for dt in intervals)/len(intervals),
            "phase_circular_sd_ms": phase_sd, "cruise_observed_acf1": acf(cruise, 1),
            "cruise_observed_acf5": acf(cruise, 5),
            "interval_ms": intervals, "observed_speed_mps": speeds,
            "center_deviation_4s_m": center, "velocity_change_1s_mps2": acceleration}


def summarize(values):
    return {key: distribution(value) if isinstance(value, list) else value for key, value in values.items()}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--generated", required=True, type=Path)
    parser.add_argument("--reference", type=Path)
    parser.add_argument("--output", required=True, type=Path)
    args = parser.parse_args()
    runs = []
    for path in sorted(args.generated.glob("motion-*.json")):
        doc = json.loads(path.read_text())
        if doc.get("synthetic") is not True:
            raise ValueError(f"Missing synthetic marker: {path.name}")
        runs.append(features(doc["record"]))
    if not runs:
        raise ValueError("No motion-*.json files found")
    result = {"algorithm": "motion-v2", "generated_run_count": len(runs),
              "interpretation": "Descriptive only. Observed dynamics include turns and measurement noise. "
              "A single cycling reference cannot calibrate jogging or establish detector performance.",
              "generated": [summarize(run) for run in runs]}
    if args.reference:
        reference = features(json.loads(args.reference.read_text()))
        result["reference"] = summarize(reference)
        keys = ["interval_ms", "observed_speed_mps", "center_deviation_4s_m", "velocity_change_1s_mps2"]
        result["descriptive_ks_D"] = {
            key: ks_distance([v for run in runs for v in run[key]], reference[key]) for key in keys}
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(result, indent=2, ensure_ascii=False, allow_nan=False)+"\n")
    print(f"Analyzed {len(runs)} synthetic runs; aggregate statistics written to {args.output}")


if __name__ == "__main__":
    main()
