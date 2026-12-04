///|
test "safe intervals handle waiting through a long closure" {
  let site = Problem::new(
    ["..."],
    [{ id: "A", start: 0, goal: 2, }],
    [{ cell: 1, start: 1, end: 40, }],
    50,
  )
  guard solve_interval_priority(site, 20) is Solved(paths, metrics, expansions) else {
    fail("safe interval route is missing")
  }
  assert_eq(metrics.makespan, 42)
  assert_eq(verify(site, paths), Valid(metrics))
  assert_true(expansions < 10)
  assert_true(solve_prioritized(site, 20) is BudgetExceeded(_))
}

///|
test "safe intervals agree with time expansion across closure timings" {
  for first in 1..<=5 {
    for last in first..<=6 {
      let site = Problem::new(
        ["...", "..."],
        [{ id: "A", start: 0, goal: 2, }, { id: "B", start: 5, goal: 3, }],
        [{ cell: 1, start: first, end: last, }],
        10,
      )
      match
        (solve_prioritized(site, 10000), solve_interval_priority(site, 10000)) {
        (Solved(_, expected, _), Solved(paths, actual, _)) => {
          assert_eq(expected.sum_of_costs, actual.sum_of_costs)
          assert_eq(verify(site, paths), Valid(actual))
        }
        (PriorityFailed(_, _), PriorityFailed(_, _)) => ()
        _ => fail("inconsistent priority planner")
      }
    }
  }
}
