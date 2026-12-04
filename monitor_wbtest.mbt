///|
test "execution monitoring detects real swaps and avoids inferring jumps across missing frames" {
  let site = Problem::new(
    ["..", ".."],
    [{ id: "A", start: 0, goal: 1, }, { id: "B", start: 1, goal: 0, }],
    [],
    5,
  )
  let reference = [[0, 2, 3, 1], [1, 0]]
  let frames = [
    {
      tick: 0,
      positions: [{ vehicle: "A", cell: 0, }, { vehicle: "B", cell: 1, }],
    },
    {
      tick: 1,
      positions: [{ vehicle: "A", cell: 1, }, { vehicle: "B", cell: 0, }],
    },
    {
      tick: 3,
      positions: [{ vehicle: "A", cell: 2, }, { vehicle: "B", cell: 2, }],
    },
  ]
  let report = monitor_execution(site, reference, frames, 0, 3, 1)
  assert_eq(report.swaps, 1)
  assert_eq(report.collisions, 1)
  assert_eq(report.missing_frames, 1)
  assert_eq(report.trails[0].checked_transitions, 1)
  assert_eq(report.trails[0].illegal_transitions, 0)
  assert_eq(report.issues.length(), 1)
  assert_true(report.issue_count > report.issues.length())
}
