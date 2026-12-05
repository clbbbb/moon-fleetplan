///|
#derive(Eq, Debug)
pub(all) struct Metrics {
  sum_of_costs : Int32
  makespan : Int32
}

///|
#derive(Debug, Eq)
pub(all) struct Issue {
  kind : String
  tick : Int32
  agent : Int32
  other : Int32
  cell : Int32
}

///|
#derive(Debug, Eq)
pub(all) enum Verification {
  Valid(Metrics)
  Violation(Issue)
}

///|
fn location(path : Array[Int32], tick : Int32) -> Int32 {
  if tick >= path.length() {
    path[path.length() - 1]
  } else {
    path[tick]
  }
}

///|
pub fn verify(problem : Problem, paths : Array[Array[Int32]]) -> Verification {
  if paths.length() != problem.agents.length() {
    return Violation({
      kind: "route_count",
      tick: 0,
      agent: -1,
      other: -1,
      cell: -1,
    })
  }
  let mut sum_of_costs = 0
  let mut makespan = 0
  for i in 0..<paths.length() {
    let path = paths[i]
    if path.is_empty() || path.length() > problem.horizon + 1 {
      return Violation({
        kind: "route_length",
        tick: 0,
        agent: i,
        other: -1,
        cell: -1,
      })
    }
    let finish = path.length() - 1
    sum_of_costs += finish
    makespan = @cmp.maximum(makespan, finish)
  }
  // Once every candidate is stationary and closures have expired, the
  // checked positions and edges remain valid for the rest of the horizon.
  let mut final_tick = makespan
  for closure in problem.closures {
    final_tick = @cmp.maximum(final_tick, closure.end)
  }
  let occupied : Map[Int32, Int32] = Map([])
  let edges : Map[(Int32, Int32), Int32] = Map([])
  for tick in 0..<=final_tick {
    occupied.clear()
    edges.clear()
    for i in 0..<paths.length() {
      let path = paths[i]
      let cell = location(path, tick)
      let agent = problem.agents[i]
      if (tick == 0 && cell != agent.start) ||
        (tick == path.length() - 1 && cell != agent.goal) {
        return Violation({
          kind: "wrong_endpoint",
          tick,
          agent: i,
          other: -1,
          cell,
        })
      }
      if !problem.open_at(cell, tick) {
        return Violation({ kind: "blocked", tick, agent: i, other: -1, cell, })
      }
      if occupied.get(cell) is Some(other) {
        return Violation({ kind: "vertex", tick, agent: i, other, cell, })
      }
      occupied[cell] = i
      if tick > 0 {
        let previous = location(paths[i], tick - 1)
        if previous != cell {
          let dx = (previous % problem.width - cell % problem.width).abs()
          let dy = (previous / problem.width - cell / problem.width).abs()
          if dx + dy != 1 {
            return Violation({
              kind: "illegal_move",
              tick,
              agent: i,
              other: -1,
              cell,
            })
          }
          if edges.get((cell, previous)) is Some(other) {
            return Violation({ kind: "swap", tick, agent: i, other, cell, })
          }
          edges[(previous, cell)] = i
        }
      }
    }
  }
  Valid({ sum_of_costs, makespan, })
}
