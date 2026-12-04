///|
test "suite pairs trials by scenario rather than execution order" {
  let passing = Problem::new(
    ["...", "#.#"],
    [{ id: "A", start: 0, goal: 2, }, { id: "B", start: 2, goal: 0, }],
    [],
    8,
  )
  let impossible = Problem::new(
    ["..."],
    [{ id: "A", start: 0, goal: 2, }, { id: "B", start: 2, goal: 0, }],
    [],
    4,
  )
  let spec : SuiteSpec = {
    cases: [
      { id: "passing", group: "aisle", problem: passing, budget: 10000, },
      { id: "blocked", group: "aisle", problem: impossible, budget: 10000, },
    ],
    planners: [Prioritized, ConflictSearch],
    reference: Prioritized,
  }
  let mut clock = 0.0
  let report = run_suite(spec, () => {
    clock += 1.0
    clock
  })
  assert_eq(report.trials.length(), 4)
  assert_eq(report.trials[2].planner, ConflictSearch)
  assert_eq(report.comparisons[0].candidate_only, 1)
  assert_eq(report.comparisons[0].neither, 1)
  assert_eq(report.comparisons[0].pairs, 0)
  assert_eq(report.summaries[1].proven_infeasible, 1)
  assert_eq(report.summaries[1].elapsed.unwrap().p95, 1.0)
}
