///|
#derive(Eq, Hash)
priv struct Joint {
  left : Int32
  right : Int32
  finished : Int32
}

///|
fn oracle_min(
  problem : Problem,
  state : Joint,
  tick : Int32,
  memo : Map[(Joint, Int32), Int32],
) -> Int32 {
  if state.finished == 3 {
    return 0
  }
  if tick >= problem.horizon {
    return -1
  }
  if memo.get((state, tick)) is Some(cost) {
    return cost
  }
  let left = [state.left]
  let right = [state.right]
  if (state.finished & 1) == 0 {
    left.append(problem.links[state.left][:])
  }
  if (state.finished & 2) == 0 {
    right.append(problem.links[state.right][:])
  }
  let mut best = -1
  for a in left {
    for b in right {
      if a == b ||
        (a == state.right && b == state.left) ||
        !problem.open_at(a, tick + 1) ||
        !problem.open_at(b, tick + 1) {
        continue
      }
      let mut may_end = state.finished
      for
        (bit, cell, goal) in [
          (1, a, problem.agents[0].goal),
          (2, b, problem.agents[1].goal),
        ] {
        if cell != goal {
          continue
        }
        let mut clear = true
        for future in (tick + 1)..<=problem.horizon {
          if !problem.open_at(cell, future) {
            clear = false
            break
          }
        }
        if clear {
          may_end = may_end | bit
        }
      }
      for finished in 0..<=4 {
        if (finished & state.finished) != state.finished ||
          (finished & may_end) != finished {
          continue
        }
        let future = oracle_min(
          problem,
          { left: a, right: b, finished, },
          tick + 1,
          memo,
        )
        if future < 0 {
          continue
        }
        let running = (if (state.finished & 1) == 0 { 1 } else { 0 }) +
          (if (state.finished & 2) == 0 { 1 } else { 0 })
        let total = running + future
        if best < 0 || total < best {
          best = total
        }
      }
    }
  }
  memo[(state, tick)] = best
  best
}

///|
test "CBS agrees with exhaustive joint search on all two-car swaps of a small map" {
  for rows in [["...", "#.#"], ["..", ".."], ["...", "..."]] {
    let cells = []
    for y in 0..<rows.length() {
      for x in 0..<rows[0].length() {
        if rows[y][x] == '.' {
          cells.push(y * rows[0].length() + x)
        }
      }
    }
    for i in 0..<cells.length() {
      for j in (i + 1)..<cells.length() {
        let a = cells[i]
        let b = cells[j]
        for horizon in [3, 5] {
          let problem = Problem::new(
            rows,
            [{ id: "A", start: a, goal: b, }, { id: "B", start: b, goal: a, }],
            [],
            horizon,
          )
          let expected = oracle_min(
            problem,
            { left: a, right: b, finished: 0, },
            0,
            Map([]),
          )
          match solve_cbs(problem, 50000) {
            Solved(paths, metrics, _) => {
              assert_eq(expected, metrics.sum_of_costs)
              assert_eq(verify(problem, paths), Valid(metrics))
            }
            NoSolutionWithinHorizon(_) => assert_eq(expected, -1)
            _ => fail("exhaustive test exceeded CBS budget")
          }
        }
      }
    }
  }
}
