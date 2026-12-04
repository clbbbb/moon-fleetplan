///|
#derive(Debug)
pub(all) struct VehicleLoad {
  id : String
  arrival : Int32
  moves : Int32
  waits : Int32
  turns : Int32
  baseline_distance : Int32
  extra_moves : Int32
  longest_wait : Int32
}

///|
#derive(Debug)
pub(all) struct CellLoad {
  cell : Int32
  visits : Int32
  active_ticks : Int32
  wait_ticks : Int32
  parked_ticks : Int32
  distinct_vehicles : Int32
  first_tick : Int32
  last_tick : Int32
}

///|
#derive(Debug)
pub(all) struct EdgeLoad {
  first : Int32
  second : Int32
  forward : Int32
  reverse : Int32
  direction_changes : Int32
  shortest_gap : Int32?
}

///|
#derive(Debug)
pub(all) struct TickLoad {
  tick : Int32
  moving : Int32
  waiting : Int32
  parked : Int32
  arrivals : Int32
}

///|
pub(all) struct TrafficReport {
  metrics : Metrics
  vehicles : Array[VehicleLoad]
  hotspots : Array[CellLoad]
  edges : Array[EdgeLoad]
  ticks : Array[TickLoad]
  total_wait : Int32
  total_movement : Int32
  peak_waiting : Int32
  peak_wait_tick : Int32
}

///|
priv struct CellCounter {
  mut visits : Int32
  mut active : Int32
  mut waiting : Int32
  mut parked : Int32
  agents : Set[Int32]
  first : Int32
  mut last : Int32
}

///|
priv struct EdgeCounter {
  mut forward : Int32
  mut reverse : Int32
  mut flips : Int32
  mut last_tick : Int32
  mut last_forward : Bool
  mut gap : Int32?
}

///|
fn track_cell(
  cells : Map[Int32, CellCounter],
  cell : Int32,
  agent : Int32,
  tick : Int32,
  entered : Bool,
  waiting : Bool,
  parked : Bool,
) -> Unit {
  let counter = match cells.get(cell) {
    Some(previous) => previous
    None => {
      let fresh = {
        visits: 0,
        active: 0,
        waiting: 0,
        parked: 0,
        agents: Set([]),
        first: tick,
        last: tick,
      }
      cells[cell] = fresh
      fresh
    }
  }
  if entered {
    counter.visits += 1
  }
  if parked {
    counter.parked += 1
  } else {
    counter.active += 1
  }
  if waiting {
    counter.waiting += 1
  }
  counter.agents.insert(agent)
  counter.last = tick
}

///|
fn track_edge(
  edges : Map[(Int32, Int32), EdgeCounter],
  from : Int32,
  into : Int32,
  tick : Int32,
) -> Unit {
  let first = @cmp.minimum(from, into)
  let second = @cmp.maximum(from, into)
  let forward = from == first
  let key = (first, second)
  let counter = match edges.get(key) {
    Some(previous) => {
      let gap = tick - previous.last_tick
      if previous.last_forward != forward {
        previous.flips += 1
      }
      previous.gap = Some(@cmp.minimum(gap, previous.gap.unwrap_or(gap)))
      previous.last_tick = tick
      previous.last_forward = forward
      previous
    }
    None => {
      let fresh = {
        forward: 0,
        reverse: 0,
        flips: 0,
        last_tick: tick,
        last_forward: forward,
        gap: None,
      }
      edges[key] = fresh
      fresh
    }
  }
  if forward {
    counter.forward += 1
  } else {
    counter.reverse += 1
  }
}

///|
fn describe_vehicle(
  problem : Problem,
  index : Int32,
  path : Array[Int32],
) -> VehicleLoad {
  let agent = problem.agents[index]
  let mut moves = 0
  let mut waits = 0
  let mut turns = 0
  let mut streak = 0
  let mut longest_wait = 0
  let mut heading : Int32? = None
  for tick in 1..<path.length() {
    let prev = path[tick - 1]
    let next = path[tick]
    if prev == next {
      waits += 1
      streak += 1
      longest_wait = @cmp.maximum(longest_wait, streak)
    } else {
      let direction = if next / problem.width == prev / problem.width {
        if next > prev {
          0
        } else {
          1
        }
      } else if next > prev {
        2
      } else {
        3
      }
      if heading is Some(old) && old != direction {
        turns += 1
      }
      heading = Some(direction)
      streak = 0
      moves += 1
    }
  }
  let baseline_distance = distance(problem, agent.goal)[agent.start]
  {
    id: agent.id,
    arrival: path.length() - 1,
    moves,
    waits,
    turns,
    baseline_distance,
    extra_moves: moves - baseline_distance,
    longest_wait,
  }
}

///|
fn gather_hotspots(counters : Map[Int32, CellCounter]) -> Array[CellLoad] {
  let result = []
  for cell, counter in counters {
    result.push({
      cell,
      visits: counter.visits,
      active_ticks: counter.active,
      wait_ticks: counter.waiting,
      parked_ticks: counter.parked,
      distinct_vehicles: counter.agents.length(),
      first_tick: counter.first,
      last_tick: counter.last,
    })
  }
  result.sort_by((a, b) => {
    if a.wait_ticks != b.wait_ticks {
      b.wait_ticks.compare(a.wait_ticks)
    } else if a.distinct_vehicles != b.distinct_vehicles {
      b.distinct_vehicles.compare(a.distinct_vehicles)
    } else if a.visits != b.visits {
      b.visits.compare(a.visits)
    } else {
      a.cell.compare(b.cell)
    }
  })
  result
}

///|
fn gather_edges(counters : Map[(Int32, Int32), EdgeCounter]) -> Array[EdgeLoad] {
  let result = []
  for edge, counter in counters {
    result.push({
      first: edge.0,
      second: edge.1,
      forward: counter.forward,
      reverse: counter.reverse,
      direction_changes: counter.flips,
      shortest_gap: counter.gap,
    })
  }
  result.sort_by((a, b) => {
    let left = a.forward + a.reverse
    let right = b.forward + b.reverse
    if left != right {
      right.compare(left)
    } else if a.first != b.first {
      a.first.compare(b.first)
    } else {
      a.second.compare(b.second)
    }
  })
  result
}

///|
/// Report observed occupancy only through the last arrival. The verifier
/// separately checks terminal parking for the entire planning horizon.
pub fn analyze_traffic(
  problem : Problem,
  paths : Array[Array[Int32]],
) -> TrafficReport raise InputError {
  let metrics = match verify(problem, paths) {
    Valid(metrics) => metrics
    Violation(issue) =>
      raise Invalid(
        "cannot analyze invalid trajectory: \{issue.kind} at tick \{issue.tick}",
      )
  }
  let vehicles = paths.mapi((index, path) => {
    describe_vehicle(problem, index, path)
  })
  let mut total_wait = 0
  let mut total_movement = 0
  for agent in vehicles {
    total_wait += agent.waits
    total_movement += agent.moves
  }
  let cells : Map[Int32, CellCounter] = Map([])
  let edges : Map[(Int32, Int32), EdgeCounter] = Map([])
  let ticks = []
  let mut peak_waiting = 0
  let mut peak_wait_tick = 0
  for tick in 0..<=metrics.makespan {
    let mut moving = 0
    let mut waiting = 0
    let mut parked = 0
    let mut arrivals = 0
    for index in 0..<paths.length() {
      let path = paths[index]
      let now = location(path, tick)
      let finished = tick > path.length() - 1
      let prev = if tick == 0 { now } else { location(path, tick - 1) }
      let entered = tick == 0 || now != prev
      let waiting_here = !finished && tick > 0 && now == prev
      if finished {
        parked += 1
      } else if tick > 0 {
        if entered {
          moving += 1
          track_edge(edges, prev, now, tick)
        } else {
          waiting += 1
        }
      }
      if tick == path.length() - 1 {
        arrivals += 1
      }
      track_cell(cells, now, index, tick, entered, waiting_here, finished)
    }
    if waiting > peak_waiting {
      peak_waiting = waiting
      peak_wait_tick = tick
    }
    ticks.push({ tick, moving, waiting, parked, arrivals, })
  }
  {
    metrics,
    vehicles,
    ticks,
    total_wait,
    total_movement,
    peak_waiting,
    peak_wait_tick,
    hotspots: gather_hotspots(cells),
    edges: gather_edges(edges),
  }
}

///|
fn VehicleLoad::json(self : VehicleLoad) -> Json {
  Json::object(
    Map([
      ("id", Json::string(self.id)),
      ("arrival", number(self.arrival)),
      ("moves", number(self.moves)),
      ("waits", number(self.waits)),
      ("turns", number(self.turns)),
      ("baseline_distance", number(self.baseline_distance)),
      ("extra_moves", number(self.extra_moves)),
      ("longest_wait", number(self.longest_wait)),
    ]),
  )
}

///|
fn CellLoad::json(self : CellLoad) -> Json {
  Json::object(
    Map([
      ("cell", number(self.cell)),
      ("visits", number(self.visits)),
      ("active_ticks", number(self.active_ticks)),
      ("wait_ticks", number(self.wait_ticks)),
      ("parked_ticks", number(self.parked_ticks)),
      ("distinct_vehicles", number(self.distinct_vehicles)),
      ("first_tick", number(self.first_tick)),
      ("last_tick", number(self.last_tick)),
    ]),
  )
}

///|
fn EdgeLoad::json(self : EdgeLoad) -> Json {
  Json::object(
    Map([
      ("first", number(self.first)),
      ("second", number(self.second)),
      ("forward", number(self.forward)),
      ("reverse", number(self.reverse)),
      ("direction_changes", number(self.direction_changes)),
      ("shortest_gap", optional_tick(self.shortest_gap)),
    ]),
  )
}

///|
fn TickLoad::json(self : TickLoad) -> Json {
  Json::object(
    Map([
      ("tick", number(self.tick)),
      ("moving", number(self.moving)),
      ("waiting", number(self.waiting)),
      ("parked", number(self.parked)),
      ("arrivals", number(self.arrivals)),
    ]),
  )
}

///|
pub fn TrafficReport::json(self : TrafficReport) -> Json {
  Json::object(
    Map([
      ("version", number(1)),
      ("metrics", Json::object(Map(self.metrics.fields()))),
      ("total_wait", number(self.total_wait)),
      ("total_movement", number(self.total_movement)),
      ("peak_waiting", number(self.peak_waiting)),
      ("peak_wait_tick", number(self.peak_wait_tick)),
      ("vehicles", Json::array(self.vehicles.map(agent => agent.json()))),
      ("hotspots", Json::array(self.hotspots.map(cell => cell.json()))),
      ("edges", Json::array(self.edges.map(edge => edge.json()))),
      ("ticks", Json::array(self.ticks.map(item => item.json()))),
    ]),
  )
}
