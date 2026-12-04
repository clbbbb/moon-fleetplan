///|
#derive(Debug)
pub(all) struct AgentImpact {
  id : String
  before_arrival : Int32
  after_arrival : Int32
  before_waits : Int32
  after_waits : Int32
  before_movement : Int32
  after_movement : Int32
  changed : Bool
}

///|
#derive(Debug)
pub(all) struct ClosureImpact {
  before : SolveResult
  after : SolveResult
  previous_routes : Verification?
  changes : Array[AgentImpact]
}

///|
fn wait_steps(path : Array[Int32]) -> Int32 {
  let mut waits = 0
  for tick in 1..<path.length() {
    if path[tick] == path[tick - 1] {
      waits += 1
    }
  }
  waits
}

///|
/// Compare the same start, goal and budget with the additional closures.
pub fn compare_closure_impact(
  original : Problem,
  additions : Array[Closure],
  maximum_expansions : Int32,
) -> ClosureImpact raise InputError {
  let restricted = with_closures(original, additions)
  let before = solve_cbs(original, maximum_expansions)
  let after = solve_cbs(restricted, maximum_expansions)
  let previous_routes = match before {
    Solved(paths, _, _) => Some(verify(restricted, paths))
    _ => None
  }
  let changes = []
  if (before, after) is (Solved(before_paths, _, _), Solved(after_paths, _, _)) {
    for i in 0..<original.agents.length() {
      let old = before_paths[i]
      let new = after_paths[i]
      let before_waits = wait_steps(old)
      let after_waits = wait_steps(new)
      let before_arrival = old.length() - 1
      let after_arrival = new.length() - 1
      changes.push({
        id: original.agents[i].id,
        before_waits,
        after_waits,
        before_arrival,
        after_arrival,
        before_movement: before_arrival - before_waits,
        after_movement: after_arrival - after_waits,
        changed: old != new,
      })
    }
  }
  { before, after, previous_routes, changes, }
}

///|
pub fn ClosureImpact::json(self : ClosureImpact) -> Json {
  let items = self.changes.map(change => {
    Json::object(
      Map([
        ("id", Json::string(change.id)),
        ("changed", Json::boolean(change.changed)),
        ("before_arrival", number(change.before_arrival)),
        ("after_arrival", number(change.after_arrival)),
        ("arrival_delta", number(change.after_arrival - change.before_arrival)),
        ("before_waits", number(change.before_waits)),
        ("after_waits", number(change.after_waits)),
        ("before_movement", number(change.before_movement)),
        ("after_movement", number(change.after_movement)),
      ]),
    )
  })
  let summary = match (self.before, self.after) {
    (Solved(_, before, _), Solved(_, after, _)) =>
      Json::object(
        Map([
          ("makespan_delta", number(after.makespan - before.makespan)),
          (
            "sum_of_costs_delta",
            number(after.sum_of_costs - before.sum_of_costs),
          ),
        ]),
      )
    _ => Json::null()
  }
  Json::object(
    Map([
      ("before", self.before.json()),
      ("after", self.after.json()),
      (
        "previous_routes",
        self.previous_routes
        .map(result => result.json())
        .unwrap_or(Json::null()),
      ),
      ("changes", Json::array(items)),
      ("summary", summary),
    ]),
  )
}

///|
pub fn closures_from_json(value : Json) -> Array[Closure] raise InputError {
  let closures = []
  for item in array_field(value) {
    let fields = object_field(item)
    closures.push({
      cell: int_field(field(fields, "cell")),
      start: int_field(field(fields, "start")),
      end: int_field(field(fields, "end")),
    })
  }
  closures
}
