///|
test "network analysis distinguishes cuts, bridges and closures" {
  let site = Problem::new(
    ["...", "#.#"],
    [{ id: "A", start: 0, goal: 2, }],
    [{ cell: 1, start: 1, end: 2, }],
    10,
  )
  let open = analyze_network(site, 0)
  assert_eq(open.components.length(), 1)
  assert_eq(open.bottlenecks, [
    { cell: 1, partitions: 3, largest_side: 1, smallest_side: 1, },
  ])
  assert_eq(open.bridges.length(), 3)
  let closed = analyze_network(site, 1)
  assert_eq(closed.components.length(), 3)
  assert_eq(closed.closed_cells, 1)
  assert_false(closed.vehicles[0].can_cross)
}

///|
test "a square cycle has no articulation cells or bridges" {
  let site = Problem::new(
    ["..", ".."],
    [{ id: "A", start: 0, goal: 3, }],
    [],
    5,
  )
  let graph = analyze_network(site, 0)
  assert_true(graph.bottlenecks.is_empty())
  assert_true(graph.bridges.is_empty())
  assert_eq(graph.components[0].edges, 4)
}
