///|
#derive(Eq, Debug)
pub(all) struct Vehicle {
  id : String
  start : Int32
}

///|
#derive(Eq, Debug)
pub(all) struct Destination {
  id : String
  cell : Int32
  eligible : Array[String]
}

///|
pub(all) struct Dispatch {
  rows : Array[String]
  vehicles : Array[Vehicle]
  jobs : Array[Destination]
  closures : Array[Closure]
  horizon : Int32
}

///|
#derive(Eq, Debug)
pub(all) enum AssignmentObjective {
  MinimumTotalDistance
  MinimumWorstDistance
}

///|
#derive(Eq, Debug)
pub(all) struct AssignedJob {
  vehicle : String
  job : String
  start : Int32
  goal : Int32
  static_distance : Int32
}

///|
pub(all) struct DispatchResult {
  assigned : Array[AssignedJob]
  min_total : Int32?
  max_distance : Int32?
  expansions : Int32
  routes : SolveResult?
  scenario : Problem?
}

///|
fn eligible(vehicle : Vehicle, job : Destination) -> Bool {
  job.eligible.is_empty() || job.eligible.contains(vehicle.id)
}

///|
fn validate_dispatch(input : Dispatch) -> Problem raise InputError {
  guard input.vehicles.length() == input.jobs.length() &&
    !input.vehicles.is_empty() &&
    input.jobs.length() <= 128 else {
    raise Invalid("dispatch expects one destination for each vehicle")
  }
  let vehicle_ids : Set[String] = Set([])
  for vehicle in input.vehicles {
    guard !vehicle.id.is_empty() && !vehicle_ids.contains(vehicle.id) else {
      raise Invalid("vehicle identifiers must be unique and nonempty")
    }
    vehicle_ids.insert(vehicle.id)
  }
  let job_ids : Set[String] = Set([])
  for job in input.jobs {
    guard !job.id.is_empty() && !job_ids.contains(job.id) else {
      raise Invalid("job identifiers must be unique and nonempty")
    }
    job_ids.insert(job.id)
    let seen : Set[String] = Set([])
    for id in job.eligible {
      guard vehicle_ids.contains(id) && !seen.contains(id) else {
        raise Invalid(
          "job eligibility must reference a unique known vehicle: " + id,
        )
      }
      seen.insert(id)
    }
  }
  let agents = input.vehicles.mapi((index, vehicle) => {
    id: vehicle.id,
    start: vehicle.start,
    goal: input.jobs[index].cell,
  })
  Problem::new(input.rows, agents, input.closures, input.horizon)
}

///|
fn assignment_costs(site : Problem, input : Dispatch) -> Array[Array[Int32]] {
  let per_job = input.jobs.map(job => distance(site, job.cell))
  input.vehicles.map(vehicle => {
    input.jobs.mapi((index, job) => {
      let steps = per_job[index][vehicle.start]
      if steps < 0 || steps > site.horizon || !eligible(vehicle, job) {
        -1
      } else {
        steps
      }
    })
  })
}

///|
/// Hungarian shortest augmenting paths with dual potentials.
/// Index zero is the temporary unmatched column. Negative arcs are absent.
fn minimum_matching(
  costs : Array[Array[Int32]],
  ceiling : Int32,
) -> Array[Int32]? {
  let size = costs.length()
  let infinite = 1 << 28
  let row_potential = FixedArray::make(size + 1, 0)
  let col_potential = FixedArray::make(size + 1, 0)
  let col_to_row = FixedArray::make(size + 1, 0)
  let previous = FixedArray::make(size + 1, 0)
  for row in 1..<=size {
    col_to_row[0] = row
    let minimum = FixedArray::make(size + 1, infinite)
    let visited = FixedArray::make(size + 1, false)
    let mut column = 0
    while true {
      visited[column] = true
      let current_row = col_to_row[column]
      let mut delta = infinite
      let mut next_column = 0
      for candidate in 1..<=size {
        if visited[candidate] {
          continue
        }
        let cost = costs[current_row - 1][candidate - 1]
        if cost >= 0 && cost <= ceiling {
          let reduced = cost -
            row_potential[current_row] -
            col_potential[candidate]
          if reduced < minimum[candidate] {
            minimum[candidate] = reduced
            previous[candidate] = column
          }
        }
        if minimum[candidate] < delta {
          delta = minimum[candidate]
          next_column = candidate
        }
      }
      if next_column == 0 {
        return None
      }
      for candidate in 0..<=size {
        if visited[candidate] {
          row_potential[col_to_row[candidate]] += delta
          col_potential[candidate] -= delta
        } else if minimum[candidate] != infinite {
          minimum[candidate] -= delta
        }
      }
      column = next_column
      if col_to_row[column] == 0 {
        break
      }
    }
    while column != 0 {
      let predecessor = previous[column]
      col_to_row[column] = col_to_row[predecessor]
      column = predecessor
    }
  }
  let assignment = Array::make(size, -1)
  for column in 1..<=size {
    assignment[col_to_row[column] - 1] = column - 1
  }
  Some(assignment)
}

///|
fn matching_for(
  costs : Array[Array[Int32]],
  ceiling : Int32,
  objective : AssignmentObjective,
) -> Array[Int32]? {
  match objective {
    MinimumTotalDistance => minimum_matching(costs, ceiling)
    MinimumWorstDistance => {
      let mut left = 0
      let mut right = ceiling
      let mut best = None
      while left <= right {
        let mid = left + (right - left) / 2
        match minimum_matching(costs, mid) {
          None => left = mid + 1
          Some(assignment) => {
            best = Some(assignment)
            right = mid - 1
          }
        }
      }
      best
    }
  }
}

///|
/// Static matching is followed by a conflict-aware feasibility check.
/// A routing failure applies to the chosen assignment.
pub fn dispatch(
  input : Dispatch,
  objective : AssignmentObjective,
  budget : Int32,
) -> DispatchResult raise InputError {
  let topology = validate_dispatch(input)
  let costs = assignment_costs(topology, input)
  guard matching_for(costs, input.horizon, objective) is Some(selected) else {
    return {
      assigned: [],
      min_total: None,
      max_distance: None,
      expansions: 0,
      routes: None,
      scenario: None,
    }
  }
  let mut min_total = 0
  let mut max_distance = 0
  let assigned = []
  let agents = []
  for row in 0..<selected.length() {
    let vehicle = input.vehicles[row]
    let job = input.jobs[selected[row]]
    let static_distance = costs[row][selected[row]]
    min_total += static_distance
    max_distance = @cmp.maximum(max_distance, static_distance)
    assigned.push({
      vehicle: vehicle.id,
      job: job.id,
      start: vehicle.start,
      goal: job.cell,
      static_distance,
    })
    agents.push({ id: vehicle.id, start: vehicle.start, goal: job.cell, })
  }
  let scenario = Problem::new(input.rows, agents, input.closures, input.horizon)
  let solution = solve_hybrid(scenario, budget)
  {
    assigned,
    min_total: Some(min_total),
    max_distance: Some(max_distance),
    expansions: expansion_count(solution.priority) +
    expansion_count(solution.cbs),
    routes: Some(solution.selected),
    scenario: Some(scenario),
  }
}

///|
pub fn Dispatch::from_json(value : Json) -> Dispatch raise InputError {
  let root = object_field(value)
  guard int_field(field(root, "version")) == 1 else {
    raise Invalid("unsupported dispatch version")
  }
  let rows = []
  for row in array_field(field(root, "rows")) {
    rows.push(text_field(row))
  }
  let vehicles = []
  for raw in array_field(field(root, "vehicles")) {
    let item = object_field(raw)
    vehicles.push({
      id: text_field(field(item, "id")),
      start: int_field(field(item, "start")),
    })
  }
  let jobs = []
  for raw in array_field(field(root, "jobs")) {
    let item = object_field(raw)
    let eligible = []
    for id in array_field(item.get("eligible").unwrap_or(Json::array([]))) {
      eligible.push(text_field(id))
    }
    jobs.push({
      id: text_field(field(item, "id")),
      cell: int_field(field(item, "cell")),
      eligible,
    })
  }
  let closures = closures_from_json(
    root.get("closures").unwrap_or(Json::array([])),
  )
  {
    rows,
    vehicles,
    jobs,
    closures,
    horizon: int_field(field(root, "horizon")),
  }
}

///|
pub fn DispatchResult::json(self : DispatchResult) -> Json {
  let assigned = self.assigned.map(item => {
    Json::object(
      Map([
        ("vehicle", Json::string(item.vehicle)),
        ("job", Json::string(item.job)),
        ("start", number(item.start)),
        ("goal", number(item.goal)),
        ("static_distance", number(item.static_distance)),
      ]),
    )
  })
  Json::object(
    Map([
      ("version", number(1)),
      ("expansions", number(self.expansions)),
      ("assigned", Json::array(assigned)),
      ("static_total_distance", optional_tick(self.min_total)),
      ("static_worst_distance", optional_tick(self.max_distance)),
      (
        "scenario",
        self.scenario.map(site => site.json()).unwrap_or(Json::null()),
      ),
      (
        "routes",
        self.routes.map(result => result.json()).unwrap_or(Json::null()),
      ),
    ]),
  )
}
