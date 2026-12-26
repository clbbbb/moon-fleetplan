import assert from "node:assert/strict";
import { execFileSync, spawnSync } from "node:child_process";
import { mkdtempSync, writeFileSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
const cli = "_build/js/debug/build/cmd/main/main.js";
const open = "examples/passing.json";
const closed = "examples/closed.json";
const run = (...args) => JSON.parse(execFileSync(process.execPath, [cli, ...args], { encoding: "utf8" }));
const folder = mkdtempSync(join(tmpdir(), "fleetplan-"));
try {
  const bottleneck = join(folder, "bottleneck.json");
  const problem = {version: 1, rows: ["..."], horizon: 6, closures: [],
    agents: [{id: "A", start: 0, goal: 2}, {id: "B", start: 2, goal: 0}]};
  for (const row of ["...", ".#."]) {
    problem.rows = [row];
    writeFileSync(bottleneck, JSON.stringify(problem));
    const result = run("compare", bottleneck, "10000");
    assert.notEqual(result.cbs.status, "solved");
    assert.notEqual(result.priority.status, "solved");
  }
  const plan = run("plan", "cbs", open, "10000");
  const path = join(folder, "routes.json");
  assert.equal(plan.sum_of_costs, 7);
  assert.equal(plan.makespan, 4);
  writeFileSync(path, JSON.stringify(plan));
  assert.deepEqual(run("verify", open, path), { valid: true, sum_of_costs: 7, makespan: 4 });
  const replay = run("replay", open, path);
  assert.equal(replay.tracks.length, 2);
  assert.equal(replay.metrics.makespan, 4);
  const compare = run("compare", closed, "10000");
  assert.equal(compare.priority.status, "priority_failed");
  assert.equal(compare.cbs.status, "solved");
  assert.ok(compare.cbs.makespan > plan.makespan);
  const repaired = run("repair", open, path, "1", "examples/closures.json", "10000");
  assert.equal(repaired.status, "replanned");
  assert.deepEqual(repaired.paths[0].slice(0, 2), plan.paths[0].slice(0, 2));
  assert.equal(run("traffic", open, path).total_wait, 1);
  assert.equal(run("network", open, "0").bottlenecks[0].cell, 1);
  assert.equal(run("monitor", open, path, "examples/observations.json").collisions, 1);
  assert.equal(run("dispatch", "total", "examples/dispatch.json", "10000").static_total_distance, 2);
  assert.equal(run("waves", "examples/waves.json", "10000").completed_waves, 2);
  assert.equal(run("plan", "interval", open, "10000").status, "priority_failed");
  const rejected = spawnSync(process.execPath, [cli, "verify", closed, path], { encoding: "utf8" });
  assert.equal(rejected.status, 2);
  assert.equal(JSON.parse(rejected.stdout).kind, "blocked");
} finally {
  rmSync(folder, { recursive: true });
}
console.log("CLI plan, verify, replay, and closure comparison passed.");
