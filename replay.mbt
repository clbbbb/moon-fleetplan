///|
pub fn with_closures(
  problem : Problem,
  closures : Array[Closure],
) -> Problem raise InputError {
  let combined = problem.closures.to_owned()
  for closure in closures {
    combined.push(closure)
  }
  Problem::new(
    problem.rows.to_owned(),
    problem.agents.to_owned(),
    combined,
    problem.horizon,
  )
}

///|
pub fn replay_json(
  problem : Problem,
  paths : Array[Array[Int32]],
) -> Json raise InputError {
  let metrics = match verify(problem, paths) {
    Valid(metrics) => metrics
    Violation(issue) =>
      raise Invalid(
        "invalid replay trajectory: \{issue.kind} at tick \{issue.tick}",
      )
  }
  let vehicle_tracks = []
  for index in 0..<paths.length() {
    let waits = []
    let path = paths[index]
    for tick in 1..<path.length() {
      if path[tick] == path[tick - 1] {
        waits.push(number(tick))
      }
    }
    vehicle_tracks.push(
      Json::object(
        Map([
          ("id", Json::string(problem.agents[index].id)),
          ("cells", Json::array(path.map(number))),
          ("wait_ticks", Json::array(waits)),
        ]),
      ),
    )
  }
  Json::object(
    Map([
      ("version", number(1)),
      ("scenario", problem.json()),
      ("metrics", Json::object(Map(metrics.fields()))),
      ("tracks", Json::array(vehicle_tracks)),
    ]),
  )
}
