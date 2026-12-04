///|
test "matching can reroute an earlier assignment via an augmenting path" {
  assert_eq(minimum_matching([[1, 2], [1, -1]], 9), Some([1, 0]))
  assert_eq(minimum_matching([[1, -1], [1, -1]], 9), None)
  assert_eq(
    matching_for([[0, 4], [4, 7]], 9, MinimumTotalDistance),
    Some([0, 1]),
  )
  assert_eq(
    matching_for([[0, 4], [4, 7]], 9, MinimumWorstDistance),
    Some([1, 0]),
  )
}

///|
test "dispatch honors eligibility and the generated paths verify" {
  let input : Dispatch = {
    rows: [".....", "....."],
    vehicles: [{ id: "A", start: 0, }, { id: "B", start: 4, }],
    jobs: [
      { id: "east", cell: 9, eligible: [], },
      { id: "west", cell: 5, eligible: ["A"], },
    ],
    closures: [],
    horizon: 10,
  }
  let result = dispatch(input, MinimumTotalDistance, 1000)
  assert_eq(result.assigned[0].job, "west")
  assert_eq(result.min_total, Some(2))
  guard result.scenario is Some(site) &&
    result.routes is Some(Solved(paths, metrics, _)) else {
    fail("missing verified route")
  }
  assert_eq(verify(site, paths), Valid(metrics))
}
