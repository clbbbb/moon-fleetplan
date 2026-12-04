///|
pub(all) struct Wave {
  id : String
  end : Int32
  jobs : Array[Destination]
}

///|
pub(all) struct WaveProgram {
  rows : Array[String]
  vehicles : Array[Vehicle]
  closures : Array[Closure]
  waves : Array[Wave]
}

///|
pub(all) struct WaveExecution {
  id : String
  starts_at : Int32
  ends_at : Int32
  assignment : DispatchResult
  completed_at : Int32?
}

///|
#derive(Debug)
pub(all) enum ProgramStatus {
  Complete
  AssignmentUnavailable(String)
  RouteUnavailable(String)
  WorkBudgetExhausted(String)
}

///|
pub(all) struct WaveReport {
  status : ProgramStatus
  executions : Array[WaveExecution]
  completed_waves : Int32
  expenses : Int32
  timeline : Array[Array[Int32]]
  final_time : Int32
}

///|
fn parse_vehicle_list(value : Json) -> Array[Vehicle] raise InputError {
  let vehicles = []
  for raw in array_field(value) {
    let item = object_field(raw)
    vehicles.push({
      id: text_field(field(item, "id")),
      start: int_field(field(item, "start")),
    })
  }
  vehicles
}

///|
fn parse_job_list(value : Json) -> Array[Destination] raise InputError {
  let jobs = []
  for raw in array_field(value) {
    let item = object_field(raw)
    let allowed = []
    for id in array_field(item.get("eligible").unwrap_or(Json::array([]))) {
      allowed.push(text_field(id))
    }
    jobs.push({
      id: text_field(field(item, "id")),
      cell: int_field(field(item, "cell")),
      eligible: allowed,
    })
  }
  jobs
}

///|
pub fn WaveProgram::from_json(value : Json) -> WaveProgram raise InputError {
  let root = object_field(value)
  guard int_field(field(root, "version")) == 1 else {
    raise Invalid("unsupported wave program version")
  }
  let rows = []
  for row in array_field(field(root, "rows")) {
    rows.push(text_field(row))
  }
  let vehicles = parse_vehicle_list(field(root, "vehicles"))
  let closures = closures_from_json(
    root.get("closures").unwrap_or(Json::array([])),
  )
  let waves = []
  for raw in array_field(field(root, "waves")) {
    let item = object_field(raw)
    waves.push({
      id: text_field(field(item, "id")),
      end: int_field(field(item, "end")),
      jobs: parse_job_list(field(item, "jobs")),
    })
  }
  { rows, vehicles, closures, waves, }
}

///|
fn validate_wave_program(program : WaveProgram) -> Unit raise InputError {
  guard !program.waves.is_empty() && program.waves.length() <= 128 else {
    raise Invalid("expected 1 to 128 waves")
  }
  let names : Set[String] = Set([])
  let mut previous_end = 0
  let final_end = program.waves[program.waves.length() - 1].end
  let mut positions = program.vehicles
  for wave in program.waves {
    guard !wave.id.is_empty() && !names.contains(wave.id) else {
      raise Invalid("wave ids must be nonempty and unique")
    }
    names.insert(wave.id)
    guard wave.end > previous_end && wave.end <= 4096 else {
      raise Invalid("wave deadlines must be increasing and at most 4096")
    }
    // Positions from the previous wave are used here only as a set of cells
    // to check global input shape. Routing uses the actual assigned arrivals.
    ignore(
      validate_dispatch({
        rows: program.rows,
        vehicles: positions,
        jobs: wave.jobs,
        closures: [],
        horizon: wave.end - previous_end,
      }),
    )
    positions = positions.mapi((index, vehicle) => {
      ..vehicle,
      start: wave.jobs[index].cell,
    })
    previous_end = wave.end
  }
  let starts = program.vehicles.map(vehicle => {
    id: vehicle.id,
    start: vehicle.start,
    goal: vehicle.start,
  })
  ignore(Problem::new(program.rows, starts, program.closures, final_end))
}

///|
fn clip_closures(
  closures : Array[Closure],
  start : Int32,
  end : Int32,
) -> Array[Closure] {
  let result = []
  for closure in closures {
    let first = @cmp.maximum(start, closure.start)
    let last = @cmp.minimum(end, closure.end)
    if first <= last {
      result.push({
        cell: closure.cell,
        start: first - start,
        end: last - start,
      })
    }
  }
  result
}

///|
fn append_wave(
  timeline : Array[Array[Int32]],
  paths : Array[Array[Int32]],
  duration : Int32,
) -> Unit {
  for row in 0..<timeline.length() {
    for tick in 1..<=duration {
      timeline[row].push(location(paths[row], tick))
    }
  }
}

///|
/// Every wave starts at the last deadline and parks finished vehicles until
/// the next wave. A shared expansion budget spans all waves.
pub fn run_waves(
  program : WaveProgram,
  objective : AssignmentObjective,
  maximum_expansions : Int32,
) -> WaveReport raise InputError {
  validate_wave_program(program)
  let executions = []
  let vehicles = program.vehicles.copy()
  let timeline = vehicles.map(vehicle => [vehicle.start])
  let mut expenses = 0
  let mut time = 0
  let mut completed_waves = 0
  let mut status = Complete
  for wave in program.waves {
    let duration = wave.end - time
    let phase_budget = @cmp.maximum(0, maximum_expansions - expenses)
    if phase_budget == 0 {
      status = WorkBudgetExhausted(wave.id)
      break
    }
    let phase = {
      rows: program.rows,
      vehicles,
      jobs: wave.jobs,
      closures: clip_closures(program.closures, time, wave.end),
      horizon: duration,
    }
    let assignment = dispatch(phase, objective, phase_budget)
    let solution = assignment.routes
    let completed_at = match solution {
      Some(Solved(_, metrics, _)) => Some(time + metrics.makespan)
      _ => None
    }
    executions.push({
      id: wave.id,
      starts_at: time,
      ends_at: wave.end,
      assignment,
      completed_at,
    })
    expenses += assignment.expansions
    match solution {
      None => {
        status = AssignmentUnavailable(wave.id)
        break
      }
      Some(BudgetExceeded(_)) => {
        status = WorkBudgetExhausted(wave.id)
        break
      }
      Some(NoSolutionWithinHorizon(_) | PriorityFailed(_, _)) => {
        status = RouteUnavailable(wave.id)
        break
      }
      Some(Solved(paths, _, _)) => {
        append_wave(timeline, paths, duration)
        for index in 0..<vehicles.length() {
          vehicles[index] = {
            ..vehicles[index],
            start: assignment.assigned[index].goal,
          }
        }
        time = wave.end
        completed_waves += 1
      }
    }
  }
  let agents = program.vehicles.mapi((index, vehicle) => {
    id: vehicle.id,
    start: vehicle.start,
    goal: vehicles[index].start,
  })
  let visited = Problem::new(
    program.rows,
    agents,
    clip_closures(program.closures, 0, time),
    time,
  )
  guard verify(visited, timeline) is Valid(_) else {
    abort("dispatch phases produced an invalid absolute timeline")
  }
  { status, executions, completed_waves, expenses, timeline, final_time: time, }
}

///|
fn ProgramStatus::json(self : ProgramStatus) -> Json {
  let (status, wave) = match self {
    Complete => ("complete", Json::null())
    AssignmentUnavailable(id) => ("assignment_unavailable", Json::string(id))
    RouteUnavailable(id) => ("route_unavailable", Json::string(id))
    WorkBudgetExhausted(id) => ("budget_exceeded", Json::string(id))
  }
  Json::object(Map([("status", Json::string(status)), ("wave", wave)]))
}

///|
pub fn WaveReport::json(self : WaveReport) -> Json {
  let waves = self.executions.map(wave => {
    Json::object(
      Map([
        ("id", Json::string(wave.id)),
        ("starts_at", number(wave.starts_at)),
        ("ends_at", number(wave.ends_at)),
        ("completed_at", optional_tick(wave.completed_at)),
        ("assignment", wave.assignment.json()),
      ]),
    )
  })
  Json::object(
    Map([
      ("version", number(1)),
      ("outcome", self.status.json()),
      ("waves", Json::array(waves)),
      ("completed_waves", number(self.completed_waves)),
      ("expansions", number(self.expenses)),
      ("final_time", number(self.final_time)),
      (
        "timeline",
        Json::array(self.timeline.map(path => Json::array(path.map(number)))),
      ),
    ]),
  )
}
