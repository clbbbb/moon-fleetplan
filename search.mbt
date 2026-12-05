///|
priv struct Heap[T] {
  data : Array[T]
  less : (T, T) -> Bool
}

///|
fn[T] Heap::push(self : Heap[T], value : T) -> Unit {
  let data = self.data
  let mut i = data.length()
  data.push(value)
  while i > 0 {
    let parent = (i - 1) / 2
    if !(self.less)(data[i], data[parent]) {
      break
    }
    data.swap(i, parent)
    i = parent
  }
}

///|
fn[T] Heap::pop(self : Heap[T]) -> T? {
  let data = self.data
  guard data.get(0) is Some(first) else { return None }
  let last = data.pop().unwrap()
  if !data.is_empty() {
    data[0] = last
    let mut i = 0
    while i * 2 + 1 < data.length() {
      let left = i * 2 + 1
      let right = left + 1
      let child = if right < data.length() &&
        (self.less)(data[right], data[left]) {
        right
      } else {
        left
      }
      if !(self.less)(data[child], data[i]) {
        break
      }
      data.swap(i, child)
      i = child
    }
  }
  Some(first)
}

///|
priv struct Limits {
  mut expansions : Int32
  maximum : Int32
}

///|
priv struct Rules {
  vertices : Set[(Int32, Int32)]
  occupied_cells : Set[Int32]
  edges : Set[(Int32, Int32, Int32)]
}

///|
fn Rules::empty() -> Rules {
  { vertices: Set([]), occupied_cells: Set([]), edges: Set([]), }
}

///|
fn Rules::forbid_cell(self : Rules, cell : Int32, tick : Int32) -> Unit {
  self.vertices.insert((cell, tick))
  self.occupied_cells.insert(cell)
}

///|
priv struct State {
  cell : Int32
  tick : Int32
  estimate : Int32
}

///|
fn distance(problem : Problem, goal : Int32) -> FixedArray[Int32] {
  let dist = FixedArray::make(problem.links.length(), -1)
  let queue = [goal]
  dist[goal] = 0
  let mut index = 0
  while index < queue.length() {
    let here = queue[index]
    index += 1
    for next in problem.links[here] {
      if dist[next] == -1 {
        dist[next] = dist[here] + 1
        queue.push(next)
      }
    }
  }
  dist
}

///|
priv enum SingleResult {
  Route(Array[Int32])
  Exhausted
  Limited
}

///|
fn shortest(
  problem : Problem,
  agent : Agent,
  dist : FixedArray[Int32],
  rules : Rules,
  limits : Limits,
) -> SingleResult {
  if dist[agent.start] < 0 || rules.vertices.contains((agent.start, 0)) {
    return Exhausted
  }
  let mut last_forbidden = -1
  for tick in 0..<=problem.horizon {
    if !problem.open_at(agent.goal, tick) ||
      rules.vertices.contains((agent.goal, tick)) ||
      rules.edges.contains((agent.goal, agent.goal, tick)) {
      last_forbidden = tick
    }
  }
  let heap : Heap[State] = {
    data: [],
    less: (a, b) => {
      if a.estimate == b.estimate {
        if a.tick == b.tick {
          a.cell < b.cell
        } else {
          a.tick > b.tick
        }
      } else {
        a.estimate < b.estimate
      }
    },
  }
  let parent : Map[(Int32, Int32), Int32] = Map([])
  heap.push({ cell: agent.start, tick: 0, estimate: dist[agent.start], })
  while heap.pop() is Some(current) {
    if limits.expansions >= limits.maximum {
      return Limited
    }
    limits.expansions += 1
    if current.cell == agent.goal && current.tick > last_forbidden {
      let result = [current.cell]
      let mut cell = current.cell
      let mut tick = current.tick
      while tick > 0 {
        cell = parent[(cell, tick)]
        tick -= 1
        result.push(cell)
      }
      result.rev_in_place()
      return Route(result)
    }
    let tick = current.tick + 1
    for step in 0..<=problem.links[current.cell].length() {
      let cell = if step == 0 {
        current.cell
      } else {
        problem.links[current.cell][step - 1]
      }
      if dist[cell] < 0 ||
        tick + dist[cell] > problem.horizon ||
        !problem.open_at(cell, tick) ||
        rules.vertices.contains((cell, tick)) ||
        rules.edges.contains((current.cell, cell, tick)) ||
        parent.contains((cell, tick)) {
        continue
      }
      parent[(cell, tick)] = current.cell
      heap.push({ cell, tick, estimate: tick + dist[cell], })
    }
  }
  Exhausted
}

///|
#derive(Debug)
pub(all) enum SolveResult {
  Solved(Array[Array[Int32]], Metrics, Int32)
  NoSolutionWithinHorizon(Int32)
  PriorityFailed(Int32, Int32)
  BudgetExceeded(Int32)
}

///|
pub fn solve_prioritized(
  problem : Problem,
  maximum_expansions : Int32,
) -> SolveResult {
  prioritize(problem, maximum_expansions, shortest)
}

///|
fn prioritize(
  problem : Problem,
  maximum_expansions : Int32,
  search : (Problem, Agent, FixedArray[Int32], Rules, Limits) -> SingleResult,
) -> SolveResult {
  let limits = { expansions: 0, maximum: maximum_expansions, }
  let rules = Rules::empty()
  let paths = []
  for i in 0..<problem.agents.length() {
    let agent = problem.agents[i]
    match search(problem, agent, distance(problem, agent.goal), rules, limits) {
      Limited => return BudgetExceeded(limits.expansions)
      Exhausted => return PriorityFailed(i, limits.expansions)
      Route(path) => {
        paths.push(path)
        for tick in 0..<=problem.horizon {
          let cell = location(path, tick)
          rules.forbid_cell(cell, tick)
          if tick > 0 {
            rules.edges.insert((cell, location(path, tick - 1), tick))
          }
        }
      }
    }
  }
  match verify(problem, paths) {
    Valid(metrics) => Solved(paths, metrics, limits.expansions)
    Violation(_) => abort("prioritized planner returned an invalid trajectory")
  }
}
