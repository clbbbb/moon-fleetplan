///|
pub(all) struct Agent {
  id : String
  start : Int32
  goal : Int32
}

///|
pub(all) struct Closure {
  cell : Int32
  start : Int32
  end : Int32
}

///|
pub struct Problem {
  width : Int32
  height : Int32
  rows : ArrayView[String]
  agents : ArrayView[Agent]
  closures : ArrayView[Closure]
  horizon : Int32
  priv links : Array[Array[Int32]]
  priv blocked : FixedArray[Bool]
  priv closed : Set[(Int32, Int32)]
  priv closure_cells : Set[Int32]
}

///|
pub(all) suberror InputError {
  Invalid(String)
}

///|
pub fn Problem::new(
  rows : Array[String],
  agents : Array[Agent],
  closures : Array[Closure],
  horizon : Int32,
) -> Problem raise InputError {
  guard !rows.is_empty() && rows.length() <= 512 else {
    raise Invalid("expected 1 to 512 rows")
  }
  let width = rows[0].length()
  let height = rows.length()
  guard width > 0 && width <= 512 && horizon >= 0 && horizon <= 4096 else {
    raise Invalid("width or horizon outside supported bounds")
  }
  guard !agents.is_empty() && agents.length() <= 128 else {
    raise Invalid("expected 1 to 128 agents")
  }
  let blocked = FixedArray::make(width * height, false)
  for y in 0..<height {
    let row = rows[y]
    guard row.length() == width else { raise Invalid("ragged map") }
    for x in 0..<width {
      blocked[y * width + x] = match row[x] {
        '.' => false
        '#' => true
        _ => raise Invalid("map permits only . and #")
      }
    }
  }
  let links = Array::makei(width * height, cell => {
    let result = []
    if blocked[cell] {
      return result
    }
    let x = cell % width
    let y = cell / width
    for (dx, dy) in [(1, 0), (0, 1), (-1, 0), (0, -1)] {
      let nx = x + dx
      let ny = y + dy
      if nx >= 0 && nx < width && ny >= 0 && ny < height {
        let next = ny * width + nx
        if !blocked[next] {
          result.push(next)
        }
      }
    }
    result
  })
  let ids : Set[String] = Set([])
  let starts : Set[Int32] = Set([])
  let goals : Set[Int32] = Set([])
  for agent in agents {
    guard !agent.id.is_empty() && !ids.contains(agent.id) else {
      raise Invalid("duplicate or empty agent id")
    }
    for cell in [agent.start, agent.goal] {
      guard cell >= 0 && cell < blocked.length() && !blocked[cell] else {
        raise Invalid("agent endpoint must be a walkable cell")
      }
    }
    guard !starts.contains(agent.start) && !goals.contains(agent.goal) else {
      raise Invalid("starts and goals must each be unique")
    }
    ids.insert(agent.id)
    starts.insert(agent.start)
    goals.insert(agent.goal)
  }
  let closed : Set[(Int32, Int32)] = Set([])
  let closure_cells : Set[Int32] = Set([])
  let mut closure_steps = 0
  for item in closures {
    guard item.cell >= 0 &&
      item.cell < blocked.length() &&
      !blocked[item.cell] &&
      item.start >= 0 &&
      item.end >= item.start &&
      item.end <= horizon else {
      raise Invalid("invalid closure")
    }
    closure_steps += item.end - item.start + 1
    guard closure_steps <= 1000000 else {
      raise Invalid("closure step limit exceeded")
    }
    closure_cells.insert(item.cell)
    for t in item.start..<=item.end {
      closed.insert((item.cell, t))
    }
  }
  for agent in agents {
    guard !closed.contains((agent.start, 0)) else {
      raise Invalid("agent start is closed")
    }
  }
  {
    width,
    height,
    rows: rows.copy()[:],
    agents: agents.copy()[:],
    closures: closures.copy()[:],
    horizon,
    links,
    blocked,
    closed,
    closure_cells,
  }
}

///|
fn Problem::walkable(self : Problem, cell : Int32) -> Bool {
  cell >= 0 && cell < self.blocked.length() && !self.blocked[cell]
}

///|
fn Problem::open_at(self : Problem, cell : Int32, tick : Int32) -> Bool {
  self.walkable(cell) && !self.closed.contains((cell, tick))
}
