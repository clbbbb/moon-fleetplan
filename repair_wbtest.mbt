///|
test "route repair keeps the executed prefix and verifies the replacement" {
  let site = Problem::new(
    ["...", "#.#"],
    [{ id: "A", start: 0, goal: 2, }, { id: "B", start: 2, goal: 0, }],
    [],
    8,
  )
  guard solve_cbs(site, 10000) is Solved(old, _, _) else {
    fail("missing reference")
  }
  let repaired = repair_routes(
    site,
    old,
    1,
    [{ cell: 4, start: 2, end: 3, }],
    10000,
  )
  assert_true(repaired.status is Replanned)
  guard repaired.routes is Some(paths) && repaired.metrics is Some(metrics) else {
    fail("missing repaired trajectories")
  }
  assert_eq(paths[0][0:2].to_owned(), old[0][0:2].to_owned())
  assert_eq(paths[1][0:2].to_owned(), old[1][0:2].to_owned())
  assert_eq(verify(repaired.scenario, paths), Valid(metrics))
  assert_true(repaired.agents[0].first_changed_tick is Some(2))
  let blocked = repair_routes(
    site,
    old,
    2,
    [{ cell: 4, start: 2, end: 3, }],
    1000,
  )
  assert_true(blocked.status is SnapshotBlocked(_))
  let preserved = repair_routes(site, old, 2, [], 0)
  assert_true(preserved.status is Preserved)
  let limited = repair_routes(site, old, 1, [{ cell: 4, start: 2, end: 3, }], 0)
  assert_true(limited.status is SearchLimited)
}
