///|
priv struct Constraint {
  agent : Int32
  from : Int32
  cell : Int32
  tick : Int32
}

///|
priv struct Branch {
  constraints : Array[Constraint]
  paths : Array[Array[Int32]]
  cost : Int32
  order : Int32
}

///|
fn constraint_key(constraints : Array[Constraint]) -> String {
  let parts = constraints.map(c => "\{c.agent}:\{c.from}:\{c.cell}:\{c.tick}")
  parts.sort()
  parts.join(";")
}

///|
fn constraints_for(constraints : Array[Constraint], agent : Int32) -> Rules {
  let rules = Rules::empty()
  for c in constraints {
    if c.agent != agent {
      continue
    }
    if c.from == -1 {
      rules.vertices.insert((c.cell, c.tick))
    } else {
      rules.edges.insert((c.from, c.cell, c.tick))
    }
  }
  rules
}

///|
fn cost(paths : Array[Array[Int32]]) -> Int32 {
  let mut total = 0
  for path in paths {
    total += path.length() - 1
  }
  total
}

///|
pub fn solve_cbs(problem : Problem, maximum_expansions : Int32) -> SolveResult {
  let limits = { expansions: 0, maximum: maximum_expansions, }
  let distances = problem.agents
    .to_owned()
    .map(agent => distance(problem, agent.goal))
  let initial = []
  for i in 0..<problem.agents.length() {
    match
      shortest(problem, problem.agents[i], distances[i], Rules::empty(), limits) {
      Route(path) => initial.push(path)
      Limited => return BudgetExceeded(limits.expansions)
      Exhausted => return NoSolutionWithinHorizon(limits.expansions)
    }
  }
  let open : Heap[Branch] = {
    data: [],
    less: (a, b) => {
      if a.cost == b.cost {
        a.order < b.order
      } else {
        a.cost < b.cost
      }
    },
  }
  open.push({ paths: initial, constraints: [], cost: cost(initial), order: 0, })
  let seen : Set[String] = Set([])
  let mut sequence = 0
  while open.pop() is Some(branch) {
    if limits.expansions >= limits.maximum {
      return BudgetExceeded(limits.expansions)
    }
    limits.expansions += 1
    let issue = match verify(problem, branch.paths) {
      Valid(metrics) => return Solved(branch.paths, metrics, limits.expansions)
      Violation(issue) => issue
    }
    for i in [issue.agent, issue.other] {
      let path = branch.paths[i]
      let tick = issue.tick
      let cell = location(path, tick)
      let from = if issue.kind == "swap" {
        location(path, tick - 1)
      } else {
        -1
      }
      let constraints = branch.constraints.copy()
      constraints.push({ agent: i, from, cell, tick, })
      let key = constraint_key(constraints)
      if seen.contains(key) {
        continue
      }
      seen.insert(key)
      let rules = constraints_for(constraints, i)
      match shortest(problem, problem.agents[i], distances[i], rules, limits) {
        Exhausted => ()
        Limited => return BudgetExceeded(limits.expansions)
        Route(updated) => {
          let paths = branch.paths.copy()
          paths[i] = updated
          sequence += 1
          open.push({ paths, constraints, cost: cost(paths), order: sequence, })
        }
      }
    }
  }
  NoSolutionWithinHorizon(limits.expansions)
}
