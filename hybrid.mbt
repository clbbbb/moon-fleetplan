///|
#derive(Debug)
pub(all) struct HybridResult {
  priority : SolveResult
  cbs : SolveResult
  selected : SolveResult
  optimal_within_horizon : Bool
}

///|
fn expansion_count(result : SolveResult) -> Int32 {
  match result {
    Solved(_, _, count)
    | PriorityFailed(_, count)
    | BudgetExceeded(count)
    | NoSolutionWithinHorizon(count) => count
  }
}

///|
/// Spend at most a quarter of the budget on a fast feasible incumbent.
/// CBS uses the remaining budget to seek and certify an optimal plan.
pub fn solve_hybrid(
  problem : Problem,
  maximum_expansions : Int32,
) -> HybridResult {
  let budget = @cmp.maximum(0, maximum_expansions)
  let priority = solve_prioritized(problem, budget / 4)
  let remaining = budget - expansion_count(priority)
  let cbs = solve_cbs(problem, remaining)
  let (selected, optimal_within_horizon) = match (priority, cbs) {
    (_, Solved(_, _, _)) => (cbs, true)
    (Solved(_, _, _), _) => (priority, false)
    _ => (cbs, false)
  }
  { priority, cbs, selected, optimal_within_horizon, }
}

///|
pub fn HybridResult::json(self : HybridResult) -> Json {
  guard self.selected.json() is Object(fields) else {
    abort("expected routing result")
  }
  fields["optimal_within_horizon"] = Json::boolean(self.optimal_within_horizon)
  fields["priority_result"] = self.priority.json()
  fields["cbs_result"] = self.cbs.json()
  fields["total_expansions"] = number(
    expansion_count(self.priority) + expansion_count(self.cbs),
  )
  Json::object(fields)
}
