///|
#derive(Debug)
pub(all) struct ReplanAgent {
  id : String
  cell : Int32
  old_arrival : Int32
  new_arrival : Int32?
  first_changed_tick : Int32?
}

///|
#derive(Debug)
pub(all) enum RepairStatus {
  Preserved
  Replanned
  SearchLimited
  Infeasible
  SnapshotBlocked(Issue)
}

///|
pub(all) struct RepairReport {
  from_tick : Int32
  scenario : Problem
  status : RepairStatus
  routes : Array[Array[Int32]]?
  metrics : Metrics?
  first_obstruction : Issue?
  agents : Array[ReplanAgent]
  expansions : Int32
}

///|
fn first_change(before : Array[Int32], after : Array[Int32]) -> Int32? {
  let end = @cmp.maximum(before.length(), after.length())
  for tick in 0..<end {
    if location(before, tick) != location(after, tick) {
      return Some(tick)
    }
  }
  None
}

///|
fn describe_repair_agents(
  site : Problem,
  before : Array[Array[Int32]],
  after : Array[Array[Int32]]?,
  from_tick : Int32,
) -> Array[ReplanAgent] {
  let agents = []
  for index in 0..<site.agents.length() {
    let old = before[index]
    let current = after.map(paths => paths[index])
    agents.push({
      id: site.agents[index].id,
      cell: location(old, from_tick),
      old_arrival: old.length() - 1,
      new_arrival: current.map(path => path.length() - 1),
      first_changed_tick: current.bind(path => first_change(old, path)),
    })
  }
  agents
}

///|
fn shifted_closures(
  closures : ArrayView[Closure],
  from_tick : Int32,
) -> Array[Closure] {
  let shifted = []
  for closure in closures {
    if closure.end >= from_tick {
      shifted.push({
        cell: closure.cell,
        start: @cmp.maximum(0, closure.start - from_tick),
        end: closure.end - from_tick,
      })
    }
  }
  shifted
}

///|
fn stitch_preserved_prefix(
  before : Array[Array[Int32]],
  suffix : Array[Array[Int32]],
  from_tick : Int32,
) -> Array[Array[Int32]] {
  Array::makei(before.length(), agent => {
    let path = []
    let old = before[agent]
    for tick in 0..<from_tick {
      path.push(location(old, tick))
    }
    path.append(suffix[agent][:])
    // A vehicle that never left an already reached goal keeps its actual
    // arrival time. Repeated terminal waits belong to horizon occupancy.
    while path.length() > 1 &&
          path[path.length() - 1] == path[path.length() - 2] {
      ignore(path.pop())
    }
    path
  })
}

///|
/// Keep every position through from_tick and recompute the remaining plan.
pub fn repair_routes(
  original : Problem,
  before : Array[Array[Int32]],
  from_tick : Int32,
  additions : Array[Closure],
  budget : Int32,
) -> RepairReport raise InputError {
  guard from_tick >= 0 && from_tick <= original.horizon else {
    raise Invalid("repair tick is outside the horizon")
  }
  guard verify(original, before) is Valid(_) else {
    raise Invalid("repair requires a valid previously accepted plan")
  }
  for closure in additions {
    guard closure.start >= from_tick else {
      raise Invalid("a new closure cannot precede the repair snapshot")
    }
  }
  let scenario = with_closures(original, additions)
  let obstruction = match verify(scenario, before) {
    Valid(metrics) => {
      let routes = Some(before.map(path => path.copy()))
      return {
        from_tick,
        scenario,
        status: Preserved,
        routes,
        metrics: Some(metrics),
        first_obstruction: None,
        agents: describe_repair_agents(original, before, routes, from_tick),
        expansions: 0,
      }
    }
    Violation(issue) => issue
  }
  let fixed = {
    from_tick,
    scenario,
    status: Infeasible,
    routes: None,
    metrics: None,
    first_obstruction: Some(obstruction),
    agents: describe_repair_agents(original, before, None, from_tick),
    expansions: 0,
  }
  if obstruction.tick == from_tick {
    return { ..fixed, status: SnapshotBlocked(obstruction), }
  }
  let agents = original.agents
    .to_owned()
    .mapi((index, agent) => {
      id: agent.id,
      start: location(before[index], from_tick),
      goal: agent.goal,
    })
  let remaining = Problem::new(
    original.rows.to_owned(),
    agents,
    shifted_closures(scenario.closures, from_tick),
    original.horizon - from_tick,
  )
  match solve_cbs(remaining, budget) {
    Solved(suffix, _, expansions) => {
      let stitched = stitch_preserved_prefix(before, suffix, from_tick)
      guard verify(scenario, stitched) is Valid(metrics) else {
        abort("verified suffix produced an invalid repaired plan")
      }
      let routes = Some(stitched)
      {
        ..fixed,
        status: Replanned,
        routes,
        metrics: Some(metrics),
        agents: describe_repair_agents(original, before, routes, from_tick),
        expansions,
      }
    }
    BudgetExceeded(expansions) =>
      { ..fixed, status: SearchLimited, expansions, }
    NoSolutionWithinHorizon(expansions) => { ..fixed, expansions, }
    PriorityFailed(_, _) => abort("CBS returned a priority failure")
  }
}

///|
fn optional_tick(value : Int32?) -> Json {
  value.map(number).unwrap_or(Json::null())
}

///|
fn RepairStatus::json(self : RepairStatus) -> Json {
  match self {
    Preserved => Json::string("preserved")
    Replanned => Json::string("replanned")
    SearchLimited => Json::string("budget_exceeded")
    Infeasible => Json::string("no_solution_within_horizon")
    SnapshotBlocked(_) => Json::string("snapshot_blocked")
  }
}

///|
pub fn RepairReport::json(self : RepairReport) -> Json {
  let records = self.agents.map(agent => {
    Json::object(
      Map([
        ("id", Json::string(agent.id)),
        ("cell", number(agent.cell)),
        ("old_arrival", number(agent.old_arrival)),
        ("new_arrival", optional_tick(agent.new_arrival)),
        ("first_changed_tick", optional_tick(agent.first_changed_tick)),
      ]),
    )
  })
  let obstacle = match self.first_obstruction {
    Some(issue) => Violation(issue).json()
    None => Json::null()
  }
  let paths = self.routes
    .map(routes => {
      Json::array(routes.map(route => Json::array(route.map(number))))
    })
    .unwrap_or(Json::null())
  let metrics = self.metrics
    .map(item => Json::object(Map(item.fields())))
    .unwrap_or(Json::null())
  Json::object(
    Map([
      ("version", number(1)),
      ("from_tick", number(self.from_tick)),
      ("scenario", self.scenario.json()),
      ("status", self.status.json()),
      ("first_obstruction", obstacle),
      ("expansions", number(self.expansions)),
      ("paths", paths),
      ("metrics", metrics),
      ("agents", Json::array(records)),
    ]),
  )
}
