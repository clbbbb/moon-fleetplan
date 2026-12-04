///|
#derive(Debug, Eq)
pub(all) enum FleetOrder {
  InputOrder
  LongestFirst
  BottleneckFirst
  ShortestFirst
  ReverseInput
}

///|
pub(all) struct PriorityAttempt {
  order : FleetOrder
  budget : Int32
  result : SolveResult
}

///|
pub(all) struct RetryReport {
  attempts : Array[PriorityAttempt]
  chosen : FleetOrder?
  result : SolveResult
  expansions : Int32
}

///|
priv struct OrderScore {
  agent : Int32
  distance : Int32
  endpoints : Int32
  forced_steps : Int32
}

///|
fn order_scores(problem : Problem) -> Array[OrderScore] {
  let ends : Map[Int32, Int32] = Map([])
  for agent in problem.agents {
    ends[agent.start] = ends.get(agent.start).unwrap_or(0) + 1
    ends[agent.goal] = ends.get(agent.goal).unwrap_or(0) + 1
  }
  problem.agents
  .to_owned()
  .mapi((index, agent) => {
    let dist = distance(problem, agent.goal)
    let origin = dist[agent.start]
    let mut cursor = agent.start
    let mut forced_steps = 0
    // Count the length of the forced prefix of static shortest paths.
    while dist[cursor] > 0 {
      let choices = problem.links[cursor].filter(next => {
        dist[next] == dist[cursor] - 1
      })
      if choices.length() != 1 {
        break
      }
      cursor = choices[0]
      forced_steps += 1
    }
    let endpoints = ends[agent.start] + ends[agent.goal] - 2
    { agent: index, distance: origin, endpoints, forced_steps, }
  })
}

///|
fn select_order(scores : Array[OrderScore], order : FleetOrder) -> Array[Int32] {
  let entries = scores.copy()
  match order {
    InputOrder => ()
    ReverseInput => entries.rev_in_place()
    LongestFirst =>
      entries.sort_by((a, b) => {
        if a.distance == b.distance {
          a.agent.compare(b.agent)
        } else {
          b.distance.compare(a.distance)
        }
      })
    ShortestFirst =>
      entries.sort_by((a, b) => {
        if a.distance == b.distance {
          a.agent.compare(b.agent)
        } else {
          a.distance.compare(b.distance)
        }
      })
    BottleneckFirst =>
      entries.sort_by((a, b) => {
        if a.endpoints != b.endpoints {
          b.endpoints.compare(a.endpoints)
        } else if a.forced_steps != b.forced_steps {
          b.forced_steps.compare(a.forced_steps)
        } else if a.distance != b.distance {
          b.distance.compare(a.distance)
        } else {
          a.agent.compare(b.agent)
        }
      })
  }
  entries.map(item => item.agent)
}

///|
fn original_order(
  site : Problem,
  permutation : Array[Int32],
  result : SolveResult,
) -> SolveResult {
  match result {
    Solved(paths, metrics, expansions) => {
      let ordered : Array[Array[Int32]] = Array::makei(paths.length(), _ => [])
      for i in 0..<paths.length() {
        ordered[permutation[i]] = paths[i]
      }
      guard verify(site, ordered) is Valid(observed) && observed == metrics else {
        abort("reordered plan did not verify in original vehicle order")
      }
      Solved(ordered, metrics, expansions)
    }
    PriorityFailed(i, expansions) => PriorityFailed(permutation[i], expansions)
    _ => result
  }
}

///|
fn better_route(candidate : Metrics, incumbent : Metrics) -> Bool {
  candidate.sum_of_costs < incumbent.sum_of_costs ||
  (
    candidate.sum_of_costs == incumbent.sum_of_costs &&
    candidate.makespan < incumbent.makespan
  )
}

///|
/// Try a small set of deterministic orders with one shared search budget.
/// Static distances rank orders only. Every accepted path is checked.
pub fn solve_priority_retries(
  site : Problem,
  budget : Int32,
  orders : Array[FleetOrder],
) -> RetryReport raise InputError {
  guard !orders.is_empty() && orders.length() <= 5 && budget >= 0 else {
    raise Invalid("expected 1 to 5 priority orders and nonnegative budget")
  }
  let scores = order_scores(site)
  let unique : Array[(FleetOrder, Array[Int32])] = []
  for order in orders {
    let permutation = select_order(scores, order)
    if !unique.any(item => item.1 == permutation) {
      unique.push((order, permutation))
    }
  }
  let attempts = []
  let mut expansions = 0
  let mut best : (FleetOrder, Array[Array[Int32]], Metrics)? = None
  let mut last_failed : Int32? = None
  let mut limited = false
  for i in 0..<unique.length() {
    let (order, permutation) = unique[i]
    let remaining = budget - expansions
    if remaining <= 0 {
      limited = true
      break
    }
    let allowance = @cmp.maximum(1, remaining / (unique.length() - i))
    let agents = permutation.map(index => site.agents[index])
    let ordered = { ..site, agents: agents[:], }
    let result = original_order(
      site,
      permutation,
      solve_interval_priority(ordered, allowance),
    )
    expansions += expansion_count(result)
    attempts.push({ order, budget: allowance, result, })
    match result {
      Solved(paths, metrics, _) => {
        if best is Some((_, _, incumbent)) && !better_route(metrics, incumbent) {
          continue
        }
        best = Some((order, paths, metrics))
      }
      PriorityFailed(agent, _) => last_failed = Some(agent)
      BudgetExceeded(_) => limited = true
      NoSolutionWithinHorizon(_) =>
        abort("priority ordering cannot prove global infeasibility")
    }
  }
  let (chosen, result) = match best {
    Some((order, paths, metrics)) =>
      (Some(order), Solved(paths, metrics, expansions))
    None =>
      if !limited && last_failed is Some(agent) {
        (None, PriorityFailed(agent, expansions))
      } else {
        (None, BudgetExceeded(expansions))
      }
  }
  { attempts, chosen, result, expansions, }
}

///|
pub fn FleetOrder::name(self : FleetOrder) -> String {
  match self {
    InputOrder => "input"
    ReverseInput => "reverse"
    LongestFirst => "longest"
    ShortestFirst => "shortest"
    BottleneckFirst => "bottleneck"
  }
}

///|
pub fn FleetOrder::from_name(name : String) -> FleetOrder raise InputError {
  match name {
    "input" => InputOrder
    "reverse" => ReverseInput
    "longest" => LongestFirst
    "shortest" => ShortestFirst
    "bottleneck" => BottleneckFirst
    _ => raise Invalid("unknown priority order: " + name)
  }
}

///|
pub fn RetryReport::json(self : RetryReport) -> Json {
  let attempts = self.attempts.map(attempt => {
    Json::object(
      Map([
        ("order", Json::string(attempt.order.name())),
        ("budget", number(attempt.budget)),
        ("result", attempt.result.json()),
      ]),
    )
  })
  guard self.result.json() is Object(fields) else {
    abort("expected priority result object")
  }
  fields["attempts"] = Json::array(attempts)
  fields["chosen"] = self.chosen
    .map(order => Json::string(order.name()))
    .unwrap_or(Json::null())
  fields["total_expansions"] = number(self.expansions)
  Json::object(fields)
}
