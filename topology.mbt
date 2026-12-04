///|
#derive(Debug, Eq)
pub(all) struct CutCell {
  cell : Int32
  partitions : Int32
  largest_side : Int32
  smallest_side : Int32
}

///|
#derive(Debug, Eq)
pub(all) struct Bridge {
  first : Int32
  second : Int32
  smaller_side : Int32
  larger_side : Int32
}

///|
#derive(Debug, Eq)
pub(all) struct RoadComponent {
  first_cell : Int32
  cells : Int32
  edges : Int32
  dead_ends : Int32
  junctions : Int32
}

///|
#derive(Debug, Eq)
pub(all) struct AgentReachability {
  id : String
  start_component : Int32?
  goal_component : Int32?
  can_cross : Bool
}

///|
#derive(Debug)
pub(all) struct NetworkReport {
  tick : Int32
  components : Array[RoadComponent]
  bottlenecks : Array[CutCell]
  bridges : Array[Bridge]
  vehicles : Array[AgentReachability]
  open_cells : Int32
  closed_cells : Int32
}

///|
priv struct WalkFrame {
  cell : Int32
  mut next : Int32
}

///|
priv struct WalkState {
  discovery : FixedArray[Int32]
  low : FixedArray[Int32]
  parent : FixedArray[Int32]
  subtree : FixedArray[Int32]
  labels : FixedArray[Int32]
  separation : Array[Array[Int32]]
  mut clock : Int32
}

///|
fn visit_cell(
  state : WalkState,
  cell : Int32,
  component : Int32,
  parent : Int32,
) -> Unit {
  state.discovery[cell] = state.clock
  state.low[cell] = state.clock
  state.clock += 1
  state.parent[cell] = parent
  state.subtree[cell] = 1
  state.labels[cell] = component
}

///|
fn snapshot_network(problem : Problem, tick : Int32) -> Array[Array[Int32]] {
  Array::makei(problem.links.length(), cell => {
    if !problem.open_at(cell, tick) {
      []
    } else {
      problem.links[cell].filter(next => problem.open_at(next, tick))
    }
  })
}

///|
fn describe_component(
  state : WalkState,
  network : Array[Array[Int32]],
  root : Int32,
  component : Int32,
  cuts : Array[CutCell],
  bridges : Array[Bridge],
) -> RoadComponent {
  visit_cell(state, root, component, -1)
  let pending : Array[WalkFrame] = [{ cell: root, next: 0, }]
  let nodes = [root]
  let cut_edges : Array[(Int32, Int32, Int32)] = []
  let mut edge_ends = 0
  let mut dead_ends = 0
  let mut junctions = 0
  while !pending.is_empty() {
    let frame = pending[pending.length() - 1]
    let cell = frame.cell
    let links = network[cell]
    if frame.next < links.length() {
      let neighbor = links[frame.next]
      frame.next += 1
      if neighbor == state.parent[cell] {
        continue
      }
      if state.discovery[neighbor] < 0 {
        visit_cell(state, neighbor, component, cell)
        nodes.push(neighbor)
        pending.push({ cell: neighbor, next: 0, })
      } else {
        state.low[cell] = @cmp.minimum(
          state.low[cell],
          state.discovery[neighbor],
        )
      }
    } else {
      ignore(pending.pop())
      let degree = links.length()
      edge_ends += degree
      if degree == 1 {
        dead_ends += 1
      } else if degree >= 3 {
        junctions += 1
      }
      let parent = state.parent[cell]
      if parent >= 0 {
        state.subtree[parent] += state.subtree[cell]
        state.low[parent] = @cmp.minimum(state.low[parent], state.low[cell])
        if state.low[cell] >= state.discovery[parent] {
          state.separation[parent].push(state.subtree[cell])
        }
        if state.low[cell] > state.discovery[parent] {
          cut_edges.push((parent, cell, state.subtree[cell]))
        }
      }
    }
  }
  let total = nodes.length()
  for cell in nodes {
    let detached = state.separation[cell]
    if detached.is_empty() {
      continue
    }
    let mut attached = total - 1
    for size in detached {
      attached -= size
    }
    let partitions = detached.length() + (if attached > 0 { 1 } else { 0 })
    if partitions <= 1 {
      continue
    }
    let mut smallest = if attached > 0 { attached } else { total }
    let mut largest = attached
    for size in detached {
      smallest = @cmp.minimum(smallest, size)
      largest = @cmp.maximum(largest, size)
    }
    cuts.push({
      cell,
      partitions,
      largest_side: largest,
      smallest_side: smallest,
    })
  }
  for (parent, child, child_size) in cut_edges {
    let remaining = total - child_size
    bridges.push({
      first: @cmp.minimum(parent, child),
      second: @cmp.maximum(parent, child),
      smaller_side: @cmp.minimum(remaining, child_size),
      larger_side: @cmp.maximum(remaining, child_size),
    })
  }
  {
    first_cell: root,
    cells: total,
    edges: edge_ends / 2,
    dead_ends,
    junctions,
  }
}

///|
fn label_for(labels : FixedArray[Int32], cell : Int32) -> Int32? {
  if labels[cell] < 0 {
    None
  } else {
    Some(labels[cell])
  }
}

///|
/// Evaluate the static network at one tick with closures applied.
/// This describes instantaneous connectivity, independently of vehicle timing.
pub fn analyze_network(
  problem : Problem,
  tick : Int32,
) -> NetworkReport raise InputError {
  guard tick >= 0 && tick <= problem.horizon else {
    raise Invalid("network snapshot tick is outside the horizon")
  }
  let network = snapshot_network(problem, tick)
  let size = network.length()
  let state : WalkState = {
    discovery: FixedArray::make(size, -1),
    low: FixedArray::make(size, -1),
    parent: FixedArray::make(size, -1),
    subtree: FixedArray::make(size, 0),
    labels: FixedArray::make(size, -1),
    separation: Array::makei(size, _ => []),
    clock: 0,
  }
  let components = []
  let cuts = []
  let bridges = []
  let mut open_cells = 0
  let mut closed_cells = 0
  for cell in 0..<size {
    if !problem.walkable(cell) {
      continue
    }
    if !problem.open_at(cell, tick) {
      closed_cells += 1
      continue
    }
    open_cells += 1
    if state.discovery[cell] < 0 {
      components.push(
        describe_component(
          state,
          network,
          cell,
          components.length(),
          cuts,
          bridges,
        ),
      )
    }
  }
  cuts.sort_by((a, b) => {
    if a.partitions != b.partitions {
      b.partitions.compare(a.partitions)
    } else if a.smallest_side != b.smallest_side {
      b.smallest_side.compare(a.smallest_side)
    } else {
      a.cell.compare(b.cell)
    }
  })
  bridges.sort_by((a, b) => {
    if a.smaller_side != b.smaller_side {
      b.smaller_side.compare(a.smaller_side)
    } else if a.first != b.first {
      a.first.compare(b.first)
    } else {
      a.second.compare(b.second)
    }
  })
  let vehicles = problem.agents
    .to_owned()
    .map(agent => {
      let start = label_for(state.labels, agent.start)
      let goal = label_for(state.labels, agent.goal)
      {
        id: agent.id,
        start_component: start,
        goal_component: goal,
        can_cross: start is Some(_) && start == goal,
      }
    })
  {
    tick,
    components,
    bottlenecks: cuts,
    bridges,
    vehicles,
    open_cells,
    closed_cells,
  }
}

///|
fn RoadComponent::json(self : RoadComponent) -> Json {
  Json::object(
    Map([
      ("first_cell", number(self.first_cell)),
      ("cells", number(self.cells)),
      ("edges", number(self.edges)),
      ("dead_ends", number(self.dead_ends)),
      ("junctions", number(self.junctions)),
    ]),
  )
}

///|
fn CutCell::json(self : CutCell) -> Json {
  Json::object(
    Map([
      ("cell", number(self.cell)),
      ("partitions", number(self.partitions)),
      ("largest_side", number(self.largest_side)),
      ("smallest_side", number(self.smallest_side)),
    ]),
  )
}

///|
fn Bridge::json(self : Bridge) -> Json {
  Json::object(
    Map([
      ("first", number(self.first)),
      ("second", number(self.second)),
      ("smaller_side", number(self.smaller_side)),
      ("larger_side", number(self.larger_side)),
    ]),
  )
}

///|
fn AgentReachability::json(self : AgentReachability) -> Json {
  Json::object(
    Map([
      ("id", Json::string(self.id)),
      ("start_component", optional_tick(self.start_component)),
      ("goal_component", optional_tick(self.goal_component)),
      ("can_cross", Json::boolean(self.can_cross)),
    ]),
  )
}

///|
pub fn NetworkReport::json(self : NetworkReport) -> Json {
  Json::object(
    Map([
      ("version", number(1)),
      ("tick", number(self.tick)),
      ("open_cells", number(self.open_cells)),
      ("closed_cells", number(self.closed_cells)),
      ("components", Json::array(self.components.map(item => item.json()))),
      ("bottlenecks", Json::array(self.bottlenecks.map(item => item.json()))),
      ("bridges", Json::array(self.bridges.map(item => item.json()))),
      ("vehicles", Json::array(self.vehicles.map(item => item.json()))),
    ]),
  )
}
