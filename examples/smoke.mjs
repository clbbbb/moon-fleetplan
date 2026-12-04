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
  const rejected = spawnSync(process.execPath, [cli, "verify", closed, path], { encoding: "utf8" });
  assert.equal(rejected.status, 2);
  assert.equal(JSON.parse(rejected.stdout).kind, "blocked");
} finally {
  rmSync(folder, { recursive: true });
}
console.log("CLI plan, verify, replay, and closure comparison passed.");
