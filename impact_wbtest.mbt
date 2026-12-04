///|
test "closure comparison reports impact and locates obsolete route" {
  let site = Problem::new(
    ["...", "#.#"],
    [{ id: "A", start: 0, goal: 2, }, { id: "B", start: 2, goal: 0, }],
    [],
    8,
  )
  let report = compare_closure_impact(
    site,
    [{ cell: 4, start: 2, end: 3, }],
    10000,
  )
  guard report.previous_routes is Some(Violation(issue)) else {
    fail("old plan escaped closure check")
  }
  assert_eq(issue.kind, "blocked")
  assert_eq(issue.tick, 2)
  assert_eq(issue.cell, 4)
  assert_eq(report.changes.length(), 2)
  guard report.before is Solved(_, before, _) &&
    report.after is Solved(_, after, _) else {
    fail("expected paired solutions")
  }
  assert_eq(before.makespan, 4)
  assert_eq(after.makespan, 6)
  assert_eq(after.sum_of_costs - before.sum_of_costs, 4)
}

///|
test "closure impact remains unavailable if the planning budget is zero" {
  let site = Problem::new([".."], [{ id: "A", start: 0, goal: 1, }], [], 8)
  let report = compare_closure_impact(site, [], 0)
  assert_true(report.previous_routes is None)
  assert_true(report.changes.is_empty())
  assert_true(report.before is BudgetExceeded(_))
}
