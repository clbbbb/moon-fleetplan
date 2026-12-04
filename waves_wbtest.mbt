///|
test "two waves carry positions and absolute ticks across the deadline" {
  let program : WaveProgram = {
    rows: [".....", "....."],
    vehicles: [{ id: "A", start: 0, }, { id: "B", start: 4, }],
    closures: [{ cell: 2, start: 2, end: 4, }],
    waves: [
      {
        id: "out",
        end: 4,
        jobs: [
          { id: "L", cell: 5, eligible: [], },
          { id: "R", cell: 9, eligible: [], },
        ],
      },
      {
        id: "back",
        end: 9,
        jobs: [
          { id: "GA", cell: 0, eligible: ["A"], },
          { id: "GB", cell: 4, eligible: ["B"], },
        ],
      },
    ],
  }
  let result = run_waves(program, MinimumTotalDistance, 1000)
  assert_true(result.status is Complete)
  assert_eq(result.completed_waves, 2)
  assert_eq(result.executions[1].starts_at, 4)
  assert_eq(result.timeline[0][4], 5)
  assert_eq(result.timeline[0][9], 0)
  assert_eq(result.final_time, 9)
  assert_true(result.expenses <= 1000)
}
