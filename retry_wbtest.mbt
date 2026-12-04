///|
test "retry restores the caller's vehicle order and respects the shared budget" {
  let site = Problem::new(
    ["...", "..."],
    [{ id: "A", start: 0, goal: 5, }, { id: "B", start: 3, goal: 2, }],
    [],
    10,
  )
  let result = solve_priority_retries(site, 200, [
    ReverseInput,
    InputOrder,
    BottleneckFirst,
  ])
  guard result.result is Solved(paths, metrics, expansions) else {
    fail("expected route")
  }
  assert_eq(paths[0][0], 0)
  assert_eq(paths[1][0], 3)
  assert_eq(verify(site, paths), Valid(metrics))
  assert_true(expansions <= 200)
  assert_true(result.attempts.length() <= 3)
}
