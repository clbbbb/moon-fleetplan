///|
#derive(Eq, Hash, Debug)
pub(all) enum Planner {
  Prioritized
  SafeIntervals
  ConflictSearch
  Hybrid
}

///|
pub(all) struct SuiteCase {
  id : String
  group : String
  problem : Problem
  budget : Int32
}

///|
pub(all) struct SuiteSpec {
  cases : Array[SuiteCase]
  planners : Array[Planner]
  reference : Planner
}

///|
#derive(Debug, Eq)
pub(all) enum TrialOutcome {
  Feasible(Metrics)
  NoFeasibleRoute
  SearchLimit
  PriorityOrderFailed(Int32)
}

///|
pub(all) struct Trial {
  scenario : String
  group : String
  vehicles : Int32
  planner : Planner
  outcome : TrialOutcome
  expansions : Int32
  elapsed_ms : Double
  optimal : Bool
}

///|
#derive(Debug)
pub(all) struct Percentiles {
  min : Double
  median : Double
  p95 : Double
  max : Double
}

///|
pub(all) struct SuiteSummary {
  group : String
  vehicles : Int32
  planner : Planner
  attempts : Int32
  feasible : Int32
  proven_infeasible : Int32
  budget_limited : Int32
  priority_failed : Int32
  certified : Int32
  elapsed : Percentiles?
  expansions : Percentiles?
}

///|
pub(all) struct PairedSummary {
  group : String
  vehicles : Int32
  planner : Planner
  reference : Planner
  pairs : Int32
  candidate_only : Int32
  reference_only : Int32
  neither : Int32
  improved : Int32
  tied : Int32
  worsened : Int32
  cost_delta : Percentiles?
  makespan_delta : Percentiles?
}

///|
pub(all) struct SuiteReport {
  trials : Array[Trial]
  summaries : Array[SuiteSummary]
  comparisons : Array[PairedSummary]
}

///|
pub fn Planner::name(self : Planner) -> String {
  match self {
    Prioritized => "priority"
    SafeIntervals => "interval"
    ConflictSearch => "cbs"
    Hybrid => "hybrid"
  }
}

///|
pub fn Planner::from_name(name : String) -> Planner raise InputError {
  match name {
    "priority" => Prioritized
    "interval" => SafeIntervals
    "cbs" => ConflictSearch
    "hybrid" => Hybrid
    _ => raise Invalid("unknown planner " + name)
  }
}

///|
fn decode_planners(value : Json) -> Array[Planner] raise InputError {
  let planners = []
  for raw in array_field(value) {
    let planner = Planner::from_name(text_field(raw))
    guard !planners.contains(planner) else {
      raise Invalid("duplicate planner")
    }
    planners.push(planner)
  }
  planners
}

///|
pub fn SuiteSpec::from_json(value : Json) -> SuiteSpec raise InputError {
  let root = object_field(value)
  guard int_field(field(root, "version")) == 1 else {
    raise Invalid("unsupported suite version")
  }
  let planners = decode_planners(field(root, "planners"))
  let reference = Planner::from_name(text_field(field(root, "reference")))
  let cases = []
  let ids : Set[String] = Set([])
  for raw in array_field(field(root, "cases")) {
    let item = object_field(raw)
    let id = text_field(field(item, "id"))
    guard !id.is_empty() && !ids.contains(id) else {
      raise Invalid("suite case ids must be unique")
    }
    ids.insert(id)
    let group = text_field(field(item, "group"))
    guard !group.is_empty() else { raise Invalid("suite group is empty") }
    let budget = int_field(field(item, "budget"))
    guard budget > 0 && budget <= 2000000 else {
      raise Invalid("suite expansion budget outside limit")
    }
    cases.push({
      id,
      group,
      budget,
      problem: Problem::from_json(field(item, "problem")),
    })
  }
  { cases, planners, reference, }
}

///|
fn timed_trial(
  case : SuiteCase,
  planner : Planner,
  now : () -> Double,
) -> Trial {
  let started = now()
  let (result, expansions, optimal) = match planner {
    Prioritized => {
      let result = solve_prioritized(case.problem, case.budget)
      (result, expansion_count(result), false)
    }
    SafeIntervals => {
      let result = solve_interval_priority(case.problem, case.budget)
      (result, expansion_count(result), false)
    }
    ConflictSearch => {
      let result = solve_cbs(case.problem, case.budget)
      (result, expansion_count(result), result is Solved(_, _, _))
    }
    Hybrid => {
      let result = solve_hybrid(case.problem, case.budget)
      (
        result.selected,
        expansion_count(result.priority) + expansion_count(result.cbs),
        result.optimal_within_horizon,
      )
    }
  }
  let elapsed_ms = now() - started
  let outcome = match result {
    Solved(paths, metrics, _) =>
      match verify(case.problem, paths) {
        Valid(observed) if observed == metrics => Feasible(metrics)
        _ => abort("solver result disagrees with independent verification")
      }
    NoSolutionWithinHorizon(_) => NoFeasibleRoute
    BudgetExceeded(_) => SearchLimit
    PriorityFailed(agent, _) => PriorityOrderFailed(agent)
  }
  {
    scenario: case.id,
    group: case.group,
    vehicles: case.problem.agents.length(),
    planner,
    outcome,
    expansions,
    elapsed_ms,
    optimal,
  }
}

///|
fn distribution(values : Array[Double]) -> Percentiles? {
  if values.is_empty() {
    return None
  }
  values.sort()
  let count = values.length()
  let middle = (values[(count - 1) / 2] + values[count / 2]) / 2.0
  let p95 = (95 * count + 99) / 100 - 1
  Some({
    min: values[0],
    median: middle,
    p95: values[p95],
    max: values[count - 1],
  })
}

///|
fn trial_summary(
  group : String,
  vehicles : Int32,
  planner : Planner,
  trials : Array[Trial],
) -> SuiteSummary {
  let mut feasible = 0
  let mut proven_infeasible = 0
  let mut budget_limited = 0
  let mut priority_failed = 0
  let mut certified = 0
  let elapsed = []
  let expansions = []
  for trial in trials {
    match trial.outcome {
      Feasible(_) => feasible += 1
      NoFeasibleRoute => proven_infeasible += 1
      SearchLimit => budget_limited += 1
      PriorityOrderFailed(_) => priority_failed += 1
    }
    if trial.optimal {
      certified += 1
    }
    elapsed.push(trial.elapsed_ms)
    expansions.push(trial.expansions.to_double())
  }
  {
    group,
    vehicles,
    planner,
    attempts: trials.length(),
    feasible,
    proven_infeasible,
    budget_limited,
    priority_failed,
    certified,
    elapsed: distribution(elapsed),
    expansions: distribution(expansions),
  }
}

///|
fn pair_summary(
  group : String,
  vehicles : Int32,
  planner : Planner,
  reference : Planner,
  current : Array[Trial],
  base : Array[Trial],
) -> PairedSummary {
  let mut pairs = 0
  let mut candidate_only = 0
  let mut reference_only = 0
  let mut neither = 0
  let mut improved = 0
  let mut tied = 0
  let mut worsened = 0
  let costs = []
  let times = []
  for index in 0..<current.length() {
    match (current[index].outcome, base[index].outcome) {
      (Feasible(a), Feasible(b)) => {
        pairs += 1
        let delta = a.sum_of_costs - b.sum_of_costs
        costs.push(delta.to_double())
        times.push((a.makespan - b.makespan).to_double())
        if delta < 0 {
          improved += 1
        } else if delta > 0 {
          worsened += 1
        } else {
          tied += 1
        }
      }
      (Feasible(_), _) => candidate_only += 1
      (_, Feasible(_)) => reference_only += 1
      _ => neither += 1
    }
  }
  {
    group,
    vehicles,
    planner,
    reference,
    pairs,
    candidate_only,
    reference_only,
    neither,
    improved,
    tied,
    worsened,
    cost_delta: distribution(costs),
    makespan_delta: distribution(times),
  }
}

///|
/// Rotate the starting planner between cases to reduce systematic warmup
/// bias. The caller supplies a monotonic millisecond clock.
pub fn run_suite(
  spec : SuiteSpec,
  now : () -> Double,
) -> SuiteReport raise InputError {
  guard !spec.cases.is_empty() && spec.cases.length() <= 256 else {
    raise Invalid("suite expects 1 to 256 cases")
  }
  guard !spec.planners.is_empty() &&
    spec.planners.length() <= 4 &&
    spec.planners.contains(spec.reference) else {
    raise Invalid("suite reference must be one of the requested planners")
  }
  let seen : Set[Planner] = Set([])
  for planner in spec.planners {
    guard !seen.contains(planner) else {
      raise Invalid("duplicate suite planner")
    }
    seen.insert(planner)
  }
  let trials = []
  let groups : Map[(String, Int32, Planner), Array[Trial]] = Map([])
  let grouping : Array[(String, Int32)] = []
  let keys : Set[(String, Int32)] = Set([])
  let ids : Set[String] = Set([])
  for case_number in 0..<spec.cases.length() {
    let case = spec.cases[case_number]
    guard !case.id.is_empty() &&
      !case.group.is_empty() &&
      !ids.contains(case.id) &&
      case.budget > 0 &&
      case.budget <= 2000000 else {
      raise Invalid("invalid or duplicate suite case")
    }
    ids.insert(case.id)
    let count = case.problem.agents.length()
    let key = (case.group, count)
    if !keys.contains(key) {
      keys.insert(key)
      grouping.push(key)
    }
    for offset in 0..<spec.planners.length() {
      let planner = spec.planners[(offset + case_number) %
        spec.planners.length()]
      let trial = timed_trial(case, planner, now)
      trials.push(trial)
      let subgroup = (case.group, count, planner)
      match groups.get(subgroup) {
        Some(items) => items.push(trial)
        None => groups[subgroup] = [trial]
      }
    }
  }
  let summaries = []
  let comparisons = []
  for (group, count) in grouping {
    let reference = groups[(group, count, spec.reference)]
    for planner in spec.planners {
      let entries = groups[(group, count, planner)]
      summaries.push(trial_summary(group, count, planner, entries))
      if planner != spec.reference {
        comparisons.push(
          pair_summary(
            group,
            count,
            planner,
            spec.reference,
            entries,
            reference,
          ),
        )
      }
    }
  }
  { trials, summaries, comparisons, }
}

///|
fn Percentiles::json(self : Percentiles) -> Json {
  Json::object(
    Map([
      ("min", Json::number(self.min)),
      ("median", Json::number(self.median)),
      ("p95", Json::number(self.p95)),
      ("max", Json::number(self.max)),
    ]),
  )
}

///|
fn optional_distribution(values : Percentiles?) -> Json {
  values.map(item => item.json()).unwrap_or(Json::null())
}

///|
fn TrialOutcome::json(self : TrialOutcome) -> Json {
  match self {
    Feasible(metrics) => {
      let fields = metrics.fields()
      fields.push(("status", Json::string("solved")))
      Json::object(Map(fields))
    }
    NoFeasibleRoute =>
      Json::object(
        Map([("status", Json::string("no_solution_within_horizon"))]),
      )
    SearchLimit =>
      Json::object(Map([("status", Json::string("budget_exceeded"))]))
    PriorityOrderFailed(agent) =>
      Json::object(
        Map([
          ("status", Json::string("priority_failed")),
          ("agent", number(agent)),
        ]),
      )
  }
}

///|
fn Trial::json(self : Trial) -> Json {
  Json::object(
    Map([
      ("scenario", Json::string(self.scenario)),
      ("group", Json::string(self.group)),
      ("vehicles", number(self.vehicles)),
      ("planner", Json::string(self.planner.name())),
      ("outcome", self.outcome.json()),
      ("expansions", number(self.expansions)),
      ("elapsed_ms", Json::number(self.elapsed_ms)),
      ("optimal", Json::boolean(self.optimal)),
    ]),
  )
}

///|
fn SuiteSummary::json(self : SuiteSummary) -> Json {
  Json::object(
    Map([
      ("group", Json::string(self.group)),
      ("vehicles", number(self.vehicles)),
      ("planner", Json::string(self.planner.name())),
      ("attempts", number(self.attempts)),
      ("feasible", number(self.feasible)),
      ("proven_infeasible", number(self.proven_infeasible)),
      ("budget_limited", number(self.budget_limited)),
      ("priority_failed", number(self.priority_failed)),
      ("certified", number(self.certified)),
      ("elapsed_ms", optional_distribution(self.elapsed)),
      ("expansions", optional_distribution(self.expansions)),
    ]),
  )
}

///|
fn PairedSummary::json(self : PairedSummary) -> Json {
  Json::object(
    Map([
      ("group", Json::string(self.group)),
      ("vehicles", number(self.vehicles)),
      ("planner", Json::string(self.planner.name())),
      ("reference", Json::string(self.reference.name())),
      ("pairs", number(self.pairs)),
      ("candidate_only", number(self.candidate_only)),
      ("reference_only", number(self.reference_only)),
      ("neither", number(self.neither)),
      ("improved", number(self.improved)),
      ("tied", number(self.tied)),
      ("worsened", number(self.worsened)),
      ("cost_delta", optional_distribution(self.cost_delta)),
      ("makespan_delta", optional_distribution(self.makespan_delta)),
    ]),
  )
}

///|
pub fn SuiteReport::json(self : SuiteReport) -> Json {
  Json::object(
    Map([
      ("version", number(1)),
      ("trials", Json::array(self.trials.map(trial => trial.json()))),
      ("summaries", Json::array(self.summaries.map(summary => summary.json()))),
      (
        "comparisons",
        Json::array(self.comparisons.map(comparison => comparison.json())),
      ),
    ]),
  )
}
