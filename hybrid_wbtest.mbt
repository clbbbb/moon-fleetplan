///|
test "hybrid certifies a route and respects a shared expansion budget" {
  let site = Problem::new(["..."], [{ id: "A", start: 0, goal: 2, }], [], 6)
  let report = solve_hybrid(site, 12)
  guard report.selected is Solved(paths, metrics, _) else {
    fail("expected solution")
  }
  assert_eq(verify(site, paths), Valid(metrics))
  assert_true(report.optimal_within_horizon)
  assert_true(
    expansion_count(report.priority) + expansion_count(report.cbs) <= 12,
  )
}

///|
test "hybrid does not turn a failed priority ordering into an infeasibility claim" {
  let site = Problem::new(
    ["...", "#.#"],
    [{ id: "A", start: 0, goal: 2, }, { id: "B", start: 2, goal: 0, }],
    [],
    8,
  )
  let report = solve_hybrid(site, 1000)
  assert_true(report.priority is PriorityFailed(_, _))
  assert_true(report.cbs is Solved(_, _, _))
  assert_true(report.optimal_within_horizon)
}
