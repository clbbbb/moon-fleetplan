"""Run paired Moving AI benchmarks without treating timeouts as solutions."""

import argparse
import json
from pathlib import Path
from statistics import median
from subprocess import check_output
from tempfile import TemporaryDirectory

CLI = Path("_build/js/debug/build/cmd/main/main.js")
MAPS = ["empty-16-16", "room-32-32-4", "warehouse-10-20-10-2-1"]


def sample(data, name, seed, count, horizon, budget):
    map_file = next(data.rglob(f"{name}.map"))
    scene = next(data.rglob(f"{name}-random-{seed}.scen"))
    return json.loads(check_output([
        "node", str(CLI), "benchmark", str(map_file), str(scene),
        str(count), str(horizon), str(budget),
    ]))


def summarize(rows, algorithm):
    solved = [row[algorithm] for row in rows if row[algorithm]["status"] == "solved"]
    elapsed = [row[algorithm]["elapsed_ms"] for row in rows]
    return {
        "solved": len(solved),
        "attempted": len(rows),
        "budget_exceeded": sum(row[algorithm]["status"] == "budget_exceeded" for row in rows),
        "unsolved_within_horizon": sum(row[algorithm]["status"] == "no_solution_within_horizon" for row in rows),
        "priority_failed": sum(row[algorithm]["status"] == "priority_failed" for row in rows),
        "elapsed_median_ms": round(median(elapsed), 3),
    }


def run_suite(args):
    cases = []
    for name in MAPS:
        map_file = next(args.data.rglob(f"{name}.map"))
        for seed in args.seeds:
            scene = next(args.data.rglob(f"{name}-random-{seed}.scen"))
            for count in args.counts:
                problem = json.loads(check_output([
                    "node", str(CLI), "movingai", str(map_file), str(scene),
                    str(count), str(args.horizon),
                ]))
                cases.append({
                    "id": f"{name}-{seed}-{count}", "group": name,
                    "budget": args.budget, "problem": problem,
                })
    with TemporaryDirectory(prefix="moon-fleetplan-") as folder:
        manifest = Path(folder) / "suite.json"
        manifest.write_text(json.dumps({
            "version": 1,
            "reference": "priority",
            "planners": ["priority", "interval", "cbs", "hybrid"],
            "cases": cases,
        }), encoding="utf-8")
        return json.loads(check_output(["node", str(CLI), "suite", str(manifest)]))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("data", type=Path)
    parser.add_argument("--seeds", type=int, nargs="+", default=[1, 2, 3])
    parser.add_argument("--counts", type=int, nargs="+", default=[4, 8, 16, 32])
    parser.add_argument("--horizon", type=int, default=256)
    parser.add_argument("--budget", type=int, default=20000)
    parser.add_argument("--suite", action="store_true", help="compare all four planners")
    args = parser.parse_args()
    if args.suite:
        print(json.dumps(run_suite(args), indent=2))
        return
    results = []
    for name in MAPS:
        for count in args.counts:
            rows = [sample(args.data, name, seed, count, args.horizon, args.budget) for seed in args.seeds]
            paired = [row for row in rows if row["priority"]["status"] == row["cbs"]["status"] == "solved"]
            results.append({
                "map": name, "agents": count, "paired_solutions": len(paired),
                "priority": summarize(rows, "priority"), "cbs": summarize(rows, "cbs"),
                "paired_soc": {
                    algo: sum(row[algo]["sum_of_costs"] for row in paired) if paired else None
                    for algo in ("priority", "cbs")
                },
                "paired_makespan": {
                    algo: sum(row[algo]["makespan"] for row in paired) if paired else None
                    for algo in ("priority", "cbs")
                },
            })
    print(json.dumps({"seeds": args.seeds, "horizon": args.horizon, "budget": args.budget, "results": results}, indent=2))


if __name__ == "__main__":
    main()
