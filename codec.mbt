///|
fn number(value : Int32) -> Json {
  Json::number(value.to_double())
}

///|
fn field(fields : Map[String, Json], name : String) -> Json raise InputError {
  guard fields.get(name) is Some(value) else {
    raise Invalid("missing field: \{name}")
  }
  value
}

///|
fn int_field(value : Json) -> Int32 raise InputError {
  guard value is Number(n, ..) &&
    n >= -2147483648.0 &&
    n <= 2147483647.0 &&
    n == n.floor() else {
    raise Invalid("expected an Int32")
  }
  n.to_int()
}

///|
fn text_field(value : Json) -> String raise InputError {
  guard value is String(text) else { raise Invalid("expected a string") }
  text
}

///|
fn object_field(value : Json) -> Map[String, Json] raise InputError {
  guard value is Object(fields) else { raise Invalid("expected an object") }
  fields
}

///|
fn array_field(value : Json) -> Array[Json] raise InputError {
  guard value is Array(items) else { raise Invalid("expected an array") }
  items
}

///|
pub fn Problem::from_json(value : Json) -> Problem raise InputError {
  let root = object_field(value)
  guard int_field(field(root, "version")) == 1 else {
    raise Invalid("unsupported scenario version")
  }
  let rows = []
  for row in array_field(field(root, "rows")) {
    rows.push(text_field(row))
  }
  let agents = []
  for item in array_field(field(root, "agents")) {
    let agent = object_field(item)
    agents.push({
      id: text_field(field(agent, "id")),
      start: int_field(field(agent, "start")),
      goal: int_field(field(agent, "goal")),
    })
  }
  let closures = []
  for item in array_field(root.get("closures").unwrap_or(Json::array([]))) {
    let closure = object_field(item)
    closures.push({
      cell: int_field(field(closure, "cell")),
      start: int_field(field(closure, "start")),
      end: int_field(field(closure, "end")),
    })
  }
  Problem::new(rows, agents, closures, int_field(field(root, "horizon")))
}

///|
pub fn Problem::json(self : Problem) -> Json {
  Json::object(
    Map([
      ("version", number(1)),
      ("rows", Json::array(self.rows.to_owned().map(Json::string))),
      ("horizon", number(self.horizon)),
      (
        "agents",
        Json::array(
          self.agents
          .to_owned()
          .map(agent => {
            Json::object(
              Map([
                ("id", Json::string(agent.id)),
                ("start", number(agent.start)),
                ("goal", number(agent.goal)),
              ]),
            )
          }),
        ),
      ),
      (
        "closures",
        Json::array(
          self.closures
          .to_owned()
          .map(closure => {
            Json::object(
              Map([
                ("cell", number(closure.cell)),
                ("start", number(closure.start)),
                ("end", number(closure.end)),
              ]),
            )
          }),
        ),
      ),
    ]),
  )
}

///|
pub fn paths_from_json(value : Json) -> Array[Array[Int32]] raise InputError {
  let fields = object_field(value)
  guard int_field(field(fields, "version")) == 1 else {
    raise Invalid("unsupported trajectory version")
  }
  let paths = []
  for row in array_field(field(fields, "paths")) {
    let path = []
    for cell in array_field(row) {
      path.push(int_field(cell))
    }
    paths.push(path)
  }
  paths
}

///|
fn Metrics::fields(self : Metrics) -> Array[(String, Json)] {
  [
    ("sum_of_costs", number(self.sum_of_costs)),
    ("makespan", number(self.makespan)),
  ]
}

///|
pub fn Verification::json(self : Verification) -> Json {
  match self {
    Valid(metrics) => {
      let fields = metrics.fields()
      fields.push(("valid", Json::boolean(true)))
      Json::object(Map(fields))
    }
    Violation(issue) =>
      Json::object(
        Map([
          ("valid", Json::boolean(false)),
          ("kind", Json::string(issue.kind)),
          ("tick", number(issue.tick)),
          ("agent", number(issue.agent)),
          ("other", number(issue.other)),
          ("cell", number(issue.cell)),
        ]),
      )
  }
}

///|
pub fn SolveResult::json(self : SolveResult) -> Json {
  let (status, expansions, details) = match self {
    Solved(paths, metrics, count) => {
      let fields = metrics.fields()
      fields.push(
        ("paths", Json::array(paths.map(path => Json::array(path.map(number))))),
      )
      ("solved", count, fields)
    }
    NoSolutionWithinHorizon(count) => ("no_solution_within_horizon", count, [])
    BudgetExceeded(count) => ("budget_exceeded", count, [])
    PriorityFailed(agent, count) =>
      ("priority_failed", count, [("agent", number(agent))])
  }
  details.push(("version", number(1)))
  details.push(("status", Json::string(status)))
  details.push(("expansions", number(expansions)))
  Json::object(Map(details))
}
