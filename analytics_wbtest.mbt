///|
test "traffic report separates waits, movement and terminal parking" {
  let problem = Problem::new(
    ["...", "#.#"],
    [{ id: "A", start: 0, goal: 2, }, { id: "B", start: 2, goal: 0, }],
    [],
    8,
  )
  let report = analyze_traffic(problem, [[0, 1, 4, 1, 2], [2, 2, 1, 0]])
  assert_eq(report.total_wait, 1)
  assert_eq(report.total_movement, 6)
  assert_eq(report.ticks[4].parked, 1)
  assert_eq(report.vehicles[0].extra_moves, 2)
  assert_eq(report.hotspots[0].cell, 2)
  assert_eq(report.hotspots[0].wait_ticks, 1)
  assert_eq(report.edges[0].direction_changes, 1)
}
