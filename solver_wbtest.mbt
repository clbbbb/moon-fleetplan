///|
test "CBS solves side-pocket passing at sum of costs seven" {
  let scenario = Problem::new(
    ["...", "#.#"],
    [{ id: "A", start: 0, goal: 2, }, { id: "B", start: 2, goal: 0, }],
    [],
    8,
  )
  guard solve_cbs(scenario, 10000) is Solved(paths, metrics, _) else {
    fail("no CBS solution")
  }
  assert_eq(metrics.sum_of_costs, 7)
  assert_eq(metrics.makespan, 4)
  assert_eq(verify(scenario, paths), Valid(metrics))
  assert_true(solve_prioritized(scenario, 10000) is PriorityFailed(_, _))
}

///|
test "CBS distinguishes horizon exhaustion and budget exhaustion" {
  let scenario = Problem::new(
    ["..."],
    [{ id: "A", start: 0, goal: 2, }, { id: "B", start: 2, goal: 0, }],
    [],
    4,
  )
  assert_true(solve_cbs(scenario, 0) is BudgetExceeded(_))
  assert_true(solve_cbs(scenario, 10000) is NoSolutionWithinHorizon(_))
}

///|
test "goal must remain available after the route ends" {
  let scenario = Problem::new(
    ["..."],
    [{ id: "A", start: 0, goal: 2, }],
    [{ cell: 2, start: 3, end: 4, }],
    7,
  )
  guard solve_cbs(scenario, 1000) is Solved(paths, metrics, _) else {
    fail("no solution")
  }
  assert_eq(metrics.makespan, 5)
  assert_eq(verify(scenario, paths), Valid(metrics))
}

///|
test "independent verification rejects opposite edge traversal" {
  let scenario = Problem::new(
    [".."],
    [{ id: "A", start: 0, goal: 1, }, { id: "B", start: 1, goal: 0, }],
    [],
    3,
  )
  guard verify(scenario, [[0, 1], [1, 0]]) is Violation(issue) else {
    fail("swap accepted")
  }
  assert_eq(issue.kind, "swap")
  assert_eq(issue.tick, 1)
}

///|
test "independent verifier checks closures even after the last vehicle arrives" {
  let scenario = Problem::new(
    ["..."],
    [{ id: "A", start: 0, goal: 1, }],
    [{ cell: 1, start: 50, end: 51, }],
    100,
  )
  guard verify(scenario, [[0, 1]]) is Violation(issue) else {
    fail("late closure missed")
  }
  assert_eq(issue.kind, "blocked")
  assert_eq(issue.tick, 50)
}

///|
test "verification identifies a wrong start as a tick-zero observation" {
  let problem = Problem::new(["..."], [{ id: "A", start: 0, goal: 2, }], [], 3)
  guard verify(problem, [[1, 2]]) is Violation(issue) else {
    fail("wrong start accepted")
  }
  assert_eq(issue.kind, "wrong_endpoint")
  assert_eq(issue.tick, 0)
  assert_eq(issue.cell, 1)
}

///|
test "an early trajectory violation precedes an unrelated wrong goal" {
  let problem = Problem::new(
    ["....", "...."],
    [{ id: "A", start: 0, goal: 3, }, { id: "B", start: 4, goal: 7, }],
    [],
    4,
  )
  guard verify(problem, [[0, 1, 2, 1], [4, 6, 7]]) is Violation(issue) else {
    fail("invalid paths accepted")
  }
  assert_eq(issue.kind, "illegal_move")
  assert_eq(issue.tick, 1)
  assert_eq(issue.agent, 1)
}

///|
test "verifier rejects a linear index step across a row boundary" {
  let site = Problem::new(
    ["...", "..."],
    [{ id: "A", start: 2, goal: 3, }],
    [],
    4,
  )
  guard verify(site, [[2, 3]]) is Violation(issue) else {
    fail("invalid move accepted")
  }
  assert_eq(issue.kind, "illegal_move")
  assert_eq(issue.tick, 1)
}
