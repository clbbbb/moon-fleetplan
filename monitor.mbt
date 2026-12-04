///|
#derive(Debug, Eq)
pub(all) struct PositionReport {
  vehicle : String
  cell : Int32
}

///|
#derive(Debug, Eq)
pub(all) struct ObservationFrame {
  tick : Int32
  positions : Array[PositionReport]
}

///|
#derive(Debug, Eq)
pub(all) enum ObservationKind {
  MissingPosition
  InvalidPosition
  ScheduleDeviation
  IllegalTransition
  ObservedCollision
  ObservedSwap
}

///|
#derive(Debug, Eq)
pub(all) struct ObservationIssue {
  kind : ObservationKind
  tick : Int32
  vehicle : String
  other : String?
  observed : Int32?
  expected : Int32?
}

///|
#derive(Debug, Eq)
pub(all) struct MonitorAgent {
  vehicle : String
  valid_reports : Int32
  missing_reports : Int32
  invalid_reports : Int32
  schedule_deviations : Int32
  checked_transitions : Int32
  illegal_transitions : Int32
  first_deviation : Int32?
  last_seen : Int32?
}

///|
pub(all) struct MonitorReport {
  first_tick : Int32
  last_tick : Int32
  frames_received : Int32
  missing_frames : Int32
  collisions : Int32
  swaps : Int32
  trails : Array[MonitorAgent]
  issues : Array[ObservationIssue]
  issue_count : Int32
}

///|
priv struct ObservationCounter {
  mut valid : Int32
  mut missing : Int32
  mut invalid : Int32
  mut differences : Int32
  mut transitions : Int32
  mut illegal : Int32
  mut first_difference : Int32?
  mut last_seen : Int32?
}

///|
priv struct MonitorState {
  agents : Array[ObservationCounter]
  previous : Array[Int32?]
  issues : Array[ObservationIssue]
  issue_limit : Int32
  mut issue_count : Int32
  mut collisions : Int32
  mut swaps : Int32
}

///|
fn MonitorState::add_issue(
  state : MonitorState,
  issue : ObservationIssue,
) -> Unit {
  state.issue_count += 1
  if state.issues.length() < state.issue_limit {
    state.issues.push(issue)
  }
}

///|
fn validate_frames(
  problem : Problem,
  frames : Array[ObservationFrame],
  first : Int32,
  last : Int32,
) -> Map[String, Int32] raise InputError {
  let index : Map[String, Int32] = Map([])
  for i in 0..<problem.agents.length() {
    index[problem.agents[i].id] = i
  }
  let mut latest = first - 1
  for frame in frames {
    guard frame.tick > latest && frame.tick <= last else {
      raise Invalid(
        "observation ticks must be increasing and inside the selected range",
      )
    }
    latest = frame.tick
    let unique : Set[String] = Set([])
    for report in frame.positions {
      guard index.contains(report.vehicle) && !unique.contains(report.vehicle) else {
        raise Invalid("unknown or repeated reported vehicle: " + report.vehicle)
      }
      unique.insert(report.vehicle)
    }
  }
  index
}

///|
fn inspect_position(
  state : MonitorState,
  problem : Problem,
  rides : Array[Array[Int32]],
  agent : Int32,
  tick : Int32,
  observed : Int32?,
) -> Unit {
  let counter = state.agents[agent]
  let vehicle = problem.agents[agent].id
  let expected = Some(location(rides[agent], tick))
  match observed {
    None => {
      counter.missing += 1
      state.add_issue({
        kind: MissingPosition,
        tick,
        vehicle,
        other: None,
        observed,
        expected,
      })
    }
    Some(cell) => {
      counter.last_seen = Some(tick)
      if !problem.open_at(cell, tick) {
        counter.invalid += 1
        state.add_issue({
          kind: InvalidPosition,
          tick,
          vehicle,
          other: None,
          observed,
          expected,
        })
      } else {
        counter.valid += 1
        if observed != expected {
          counter.differences += 1
          if counter.first_difference is None {
            counter.first_difference = Some(tick)
          }
          state.add_issue({
            kind: ScheduleDeviation,
            tick,
            vehicle,
            other: None,
            observed,
            expected,
          })
        }
        if state.previous[agent] is Some(previous) &&
          problem.open_at(previous, tick - 1) {
          counter.transitions += 1
          if previous != cell && !problem.links[previous].contains(cell) {
            counter.illegal += 1
            state.add_issue({
              kind: IllegalTransition,
              tick,
              vehicle,
              other: None,
              observed,
              expected,
            })
          }
        }
      }
    }
  }
}

///|
fn inspect_joint_observation(
  state : MonitorState,
  problem : Problem,
  current : Array[Int32?],
  tick : Int32,
) -> Unit {
  let occupied : Map[Int32, Array[Int32]] = Map([])
  let edges : Map[(Int32, Int32), Array[Int32]] = Map([])
  for agent in 0..<current.length() {
    guard current[agent] is Some(cell) && problem.walkable(cell) else {
      continue
    }
    let name = problem.agents[agent].id
    match occupied.get(cell) {
      Some(others) => {
        for other in others {
          state.collisions += 1
          state.add_issue({
            kind: ObservedCollision,
            tick,
            vehicle: name,
            other: Some(problem.agents[other].id),
            observed: Some(cell),
            expected: None,
          })
        }
        others.push(agent)
      }
      None => occupied[cell] = [agent]
    }
    guard state.previous[agent] is Some(previous) &&
      previous != cell &&
      problem.walkable(previous) &&
      problem.links[previous].contains(cell) else {
      continue
    }
    if edges.get((cell, previous)) is Some(others) {
      for other in others {
        state.swaps += 1
        state.add_issue({
          kind: ObservedSwap,
          tick,
          vehicle: name,
          other: Some(problem.agents[other].id),
          observed: Some(cell),
          expected: None,
        })
      }
    }
    let step = (previous, cell)
    match edges.get(step) {
      Some(others) => others.push(agent)
      None => edges[step] = [agent]
    }
  }
}

///|
fn summarize_observations(
  problem : Problem,
  state : MonitorState,
) -> Array[MonitorAgent] {
  problem.agents
  .to_owned()
  .mapi((i, agent) => {
    let counter = state.agents[i]
    {
      vehicle: agent.id,
      valid_reports: counter.valid,
      missing_reports: counter.missing,
      invalid_reports: counter.invalid,
      schedule_deviations: counter.differences,
      checked_transitions: counter.transitions,
      illegal_transitions: counter.illegal,
      first_deviation: counter.first_difference,
      last_seen: counter.last_seen,
    }
  })
}

///|
/// Compare recorded integer grid positions to a verified plan. Missing telemetry
/// remains unknown. Transitions are checked only between consecutive samples.
pub fn monitor_execution(
  problem : Problem,
  planned : Array[Array[Int32]],
  frames : Array[ObservationFrame],
  first_tick : Int32,
  last_tick : Int32,
  issue_limit : Int32,
) -> MonitorReport raise InputError {
  guard verify(problem, planned) is Valid(_) else {
    raise Invalid("execution monitoring requires a valid reference trajectory")
  }
  guard first_tick >= 0 &&
    last_tick >= first_tick &&
    last_tick <= problem.horizon &&
    issue_limit >= 0 &&
    issue_limit <= 100000 else {
    raise Invalid("invalid monitoring range or issue limit")
  }
  let index = validate_frames(problem, frames, first_tick, last_tick)
  let count = problem.agents.length()
  let state = {
    agents: Array::makei(count, _ => {
      valid: 0,
      missing: 0,
      invalid: 0,
      differences: 0,
      transitions: 0,
      illegal: 0,
      first_difference: None,
      last_seen: None,
    }),
    previous: Array::make(count, None),
    issues: [],
    issue_count: 0,
    collisions: 0,
    swaps: 0,
    issue_limit,
  }
  let mut cursor = 0
  let mut missing_frames = 0
  for tick in first_tick..<=last_tick {
    let current : Array[Int32?] = Array::make(count, None)
    if cursor < frames.length() && frames[cursor].tick == tick {
      for position in frames[cursor].positions {
        current[index[position.vehicle]] = Some(position.cell)
      }
      cursor += 1
    } else {
      missing_frames += 1
    }
    for agent in 0..<count {
      inspect_position(state, problem, planned, agent, tick, current[agent])
    }
    inspect_joint_observation(state, problem, current, tick)
    for agent in 0..<count {
      state.previous[agent] = current[agent]
    }
  }
  {
    first_tick,
    last_tick,
    frames_received: frames.length(),
    missing_frames,
    collisions: state.collisions,
    swaps: state.swaps,
    trails: summarize_observations(problem, state),
    issues: state.issues,
    issue_count: state.issue_count,
  }
}

///|
pub(all) struct ObservationLog {
  first_tick : Int32
  last_tick : Int32
  issue_limit : Int32
  frames : Array[ObservationFrame]
}

///|
pub fn ObservationLog::from_json(
  value : Json,
) -> ObservationLog raise InputError {
  let root = object_field(value)
  guard int_field(field(root, "version")) == 1 else {
    raise Invalid("unsupported observation log version")
  }
  let frames = []
  for raw in array_field(field(root, "frames")) {
    let fields = object_field(raw)
    let positions = []
    for entry in array_field(field(fields, "positions")) {
      let row = object_field(entry)
      positions.push({
        vehicle: text_field(field(row, "vehicle")),
        cell: int_field(field(row, "cell")),
      })
    }
    frames.push({ tick: int_field(field(fields, "tick")), positions, })
  }
  {
    first_tick: int_field(field(root, "first_tick")),
    last_tick: int_field(field(root, "last_tick")),
    issue_limit: int_field(root.get("issue_limit").unwrap_or(number(1000))),
    frames,
  }
}

///|
fn ObservationKind::name(self : ObservationKind) -> String {
  match self {
    MissingPosition => "missing_position"
    InvalidPosition => "invalid_position"
    ScheduleDeviation => "schedule_deviation"
    IllegalTransition => "illegal_transition"
    ObservedCollision => "observed_collision"
    ObservedSwap => "observed_swap"
  }
}

///|
fn ObservationIssue::json(self : ObservationIssue) -> Json {
  Json::object(
    Map([
      ("kind", Json::string(self.kind.name())),
      ("tick", number(self.tick)),
      ("vehicle", Json::string(self.vehicle)),
      ("other", self.other.map(Json::string).unwrap_or(Json::null())),
      ("observed", optional_tick(self.observed)),
      ("expected", optional_tick(self.expected)),
    ]),
  )
}

///|
fn MonitorAgent::json(self : MonitorAgent) -> Json {
  Json::object(
    Map([
      ("vehicle", Json::string(self.vehicle)),
      ("valid_reports", number(self.valid_reports)),
      ("missing_reports", number(self.missing_reports)),
      ("invalid_reports", number(self.invalid_reports)),
      ("schedule_deviations", number(self.schedule_deviations)),
      ("checked_transitions", number(self.checked_transitions)),
      ("illegal_transitions", number(self.illegal_transitions)),
      ("first_deviation", optional_tick(self.first_deviation)),
      ("last_seen", optional_tick(self.last_seen)),
    ]),
  )
}

///|
pub fn MonitorReport::json(self : MonitorReport) -> Json {
  Json::object(
    Map([
      ("version", number(1)),
      ("first_tick", number(self.first_tick)),
      ("last_tick", number(self.last_tick)),
      ("frames_received", number(self.frames_received)),
      ("missing_frames", number(self.missing_frames)),
      ("collisions", number(self.collisions)),
      ("swaps", number(self.swaps)),
      ("vehicles", Json::array(self.trails.map(agent => agent.json()))),
      ("issue_count", number(self.issue_count)),
      ("omitted_issues", number(self.issue_count - self.issues.length())),
      ("issues", Json::array(self.issues.map(issue => issue.json()))),
    ]),
  )
}
