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

///|
test "safe interval fast path honors both reservations and closures" {
  let site = Problem::new(
    ["..."],
    [{ id: "A", start: 0, goal: 2, }],
    [{ cell: 1, start: 2, end: 3, }],
    8,
  )
  let rules = Rules::empty()
  rules.forbid_cell(1, 4)
  rules.forbid_cell(2, 0)
  assert_eq(safe_windows(site, rules, 0).length(), 1)
  let combined = safe_windows(site, rules, 1)
  assert_eq(combined.map(window => (window.first, window.last)), [
    (0, 1),
    (5, 8),
  ])
  let reserved = safe_windows(site, rules, 2)
  assert_eq(reserved.map(window => (window.first, window.last)), [(1, 8)])
}
