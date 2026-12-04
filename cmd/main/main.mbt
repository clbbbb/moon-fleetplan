///|
extern "js" fn input(path : String) -> Bytes? =
  #| path => {
  #|   const fs = require("node:fs");
  #|   let fd;
  #|   try {
  #|     fd = fs.openSync(path, fs.constants.O_RDONLY | fs.constants.O_NONBLOCK);
  #|     const stat = fs.fstatSync(fd);
  #|     if (!stat.isFile() || stat.size > 16000000) return undefined;
  #|     const bytes = Buffer.alloc(stat.size);
  #|     let offset = 0;
  #|     while (offset < bytes.length) {
  #|       const read = fs.readSync(fd, bytes, offset, bytes.length - offset);
  #|       if (!read) return undefined;
  #|       offset += read;
  #|     }
  #|     return bytes;
  #|   } catch (_) {
  #|     return undefined;
  #|   } finally {
  #|     if (fd !== undefined) fs.closeSync(fd);
  #|   }
  #| }

///|
extern "js" fn fail_command(message : String, status : Int32) -> Unit =
  #| (message, status) => { process.stderr.write(message + "\n"); process.exitCode = status; }

///|
extern "js" fn basename(path : String) -> String =
  #| path => require("node:path").basename(path)

///|
extern "js" fn now_ms() -> Double =
  #| () => performance.now()

///|
fn read_text(path : String) -> String raise @fleet.InputError {
  guard input(path) is Some(bytes) else {
    raise @fleet.Invalid("unable to read bounded regular file: " + path)
  }
  @utf8.decode(bytes[:]) catch {
    _ => raise @fleet.Invalid("file is not UTF-8: " + path)
  }
}

///|
fn load_json(path : String) -> Json raise @fleet.InputError {
  @json.parse(read_text(path)) catch {
    _ => raise @fleet.Invalid("invalid JSON: " + path)
  }
}

///|
fn parse_nat(text : String) -> Int32 raise @fleet.InputError {
  let mut value = 0
  guard !text.is_empty() else {
    raise @fleet.Invalid("expected unsigned integer")
  }
  for c in text {
    guard c >= '0' && c <= '9' && value < 100000000 else {
      raise @fleet.Invalid("invalid unsigned integer: " + text)
    }
    value = value * 10 + c.to_int() - '0'.to_int()
  }
  value
}

///|
fn measure(
  problem : @fleet.Problem,
  algorithm : String,
  budget : Int32,
) -> Json raise @fleet.InputError {
  let start = now_ms()
  let result = match algorithm {
    "cbs" => @fleet.solve_cbs(problem, budget).json()
    "priority" => @fleet.solve_prioritized(problem, budget).json()
    "interval" => @fleet.solve_interval_priority(problem, budget).json()
    "hybrid" => @fleet.solve_hybrid(problem, budget).json()
    _ =>
      raise @fleet.Invalid("solver must be cbs, priority, interval or hybrid")
  }
  let elapsed = now_ms() - start
  guard result is Object(fields) else { abort("expected result") }
  fields["algorithm"] = Json::string(algorithm)
  fields["elapsed_ms"] = Json::number(elapsed)
  Json::object(fields)
}

///|
fn compare(
  problem : @fleet.Problem,
  budget : Int32,
) -> Json raise @fleet.InputError {
  Json::object(
    Map([
      ("agents", Json::number(problem.agents.length().to_double())),
      ("horizon", Json::number(problem.horizon.to_double())),
      ("priority", measure(problem, "priority", budget)),
      ("cbs", measure(problem, "cbs", budget)),
    ]),
  )
}

///|
fn execute(args : ArrayView[String]) -> Unit raise @fleet.InputError {
  match args {
    ["plan", solver, problem, limit] =>
      println(
        measure(
          @fleet.Problem::from_json(load_json(problem)),
          solver,
          parse_nat(limit),
        ).stringify(),
      )
    ["verify", problem, routes] => {
      let checked = @fleet.verify(
        @fleet.Problem::from_json(load_json(problem)),
        @fleet.paths_from_json(load_json(routes)),
      )
      println(checked.json().stringify())
      if checked is Violation(_) {
        fail_command("trajectory rejected", 2)
      }
    }
    ["compare", problem, limit] =>
      println(
        compare(@fleet.Problem::from_json(load_json(problem)), parse_nat(limit)).stringify(),
      )
    ["impact", problem, closures, limit] =>
      println(
        @fleet.compare_closure_impact(
          @fleet.Problem::from_json(load_json(problem)),
          @fleet.closures_from_json(load_json(closures)),
          parse_nat(limit),
        )
        .json()
        .stringify(),
      )
    ["waves", input, limit] =>
      println(
        @fleet.run_waves(
          @fleet.WaveProgram::from_json(load_json(input)),
          MinimumTotalDistance,
          parse_nat(limit),
        )
        .json()
        .stringify(),
      )
    ["dispatch", objective, input, limit] => {
      let criterion : @fleet.AssignmentObjective = match objective {
        "total" => MinimumTotalDistance
        "worst" => MinimumWorstDistance
        _ => raise @fleet.Invalid("assignment objective must be total or worst")
      }
      println(
        @fleet.dispatch(
          @fleet.Dispatch::from_json(load_json(input)),
          criterion,
          parse_nat(limit),
        )
        .json()
        .stringify(),
      )
    }
    ["repair", problem, routes, tick, closures, limit] =>
      println(
        @fleet.repair_routes(
          @fleet.Problem::from_json(load_json(problem)),
          @fleet.paths_from_json(load_json(routes)),
          parse_nat(tick),
          @fleet.closures_from_json(load_json(closures)),
          parse_nat(limit),
        )
        .json()
        .stringify(),
      )
    ["retry", problem, limit, .. orders] => {
      let sequence = []
      for order in orders {
        sequence.push(@fleet.FleetOrder::from_name(order))
      }
      println(
        @fleet.solve_priority_retries(
          @fleet.Problem::from_json(load_json(problem)),
          parse_nat(limit),
          sequence,
        )
        .json()
        .stringify(),
      )
    }
    ["monitor", problem, routes, observed] => {
      let log = @fleet.ObservationLog::from_json(load_json(observed))
      println(
        @fleet.monitor_execution(
          @fleet.Problem::from_json(load_json(problem)),
          @fleet.paths_from_json(load_json(routes)),
          log.frames,
          log.first_tick,
          log.last_tick,
          log.issue_limit,
        )
        .json()
        .stringify(),
      )
    }
    ["suite", input] =>
      println(
        @fleet.run_suite(@fleet.SuiteSpec::from_json(load_json(input)), now_ms)
        .json()
        .stringify(),
      )
    ["network", problem, tick] =>
      println(
        @fleet.analyze_network(
          @fleet.Problem::from_json(load_json(problem)),
          parse_nat(tick),
        )
        .json()
        .stringify(),
      )
    ["traffic", problem, routes] =>
      println(
        @fleet.analyze_traffic(
          @fleet.Problem::from_json(load_json(problem)),
          @fleet.paths_from_json(load_json(routes)),
        )
        .json()
        .stringify(),
      )
    ["replay", problem, routes] =>
      println(
        @fleet.replay_json(
          @fleet.Problem::from_json(load_json(problem)),
          @fleet.paths_from_json(load_json(routes)),
        ).stringify(),
      )
    ["movingai", map, scene, count, horizon] =>
      println(
        @fleet.import_movingai(
          read_text(map),
          read_text(scene),
          parse_nat(count),
          parse_nat(horizon),
          map_name=basename(map),
        )
        .json()
        .stringify(),
      )
    ["benchmark", map, scene, count, horizon, limit] => {
      let problem = @fleet.import_movingai(
        read_text(map),
        read_text(scene),
        parse_nat(count),
        parse_nat(horizon),
        map_name=basename(map),
      )
      println(compare(problem, parse_nat(limit)).stringify())
    }
    [] | ["--help"] =>
      println(
        "plan SOLVER PROBLEM LIMIT\nverify PROBLEM ROUTES\ncompare PROBLEM LIMIT\nimpact PROBLEM CLOSURES LIMIT\ndispatch OBJECTIVE INPUT LIMIT\nwaves INPUT LIMIT\nrepair PROBLEM ROUTES TICK CLOSURES LIMIT\nretry PROBLEM LIMIT ORDER...\nmonitor PROBLEM ROUTES OBSERVATIONS\nsuite INPUT\nnetwork PROBLEM TICK\ntraffic PROBLEM ROUTES\nreplay PROBLEM ROUTES\nmovingai MAP SCENE COUNT HORIZON\nbenchmark MAP SCENE COUNT HORIZON LIMIT",
      )
    _ => raise @fleet.Invalid("unknown command or argument count; use --help")
  }
}

///|
fn main {
  execute(@env.args()[2:]) catch {
    @fleet.Invalid(message) => fail_command(message, 1)
  }
}
