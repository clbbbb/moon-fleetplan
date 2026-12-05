///|
test "Moving AI import accepts CRLF and rejects inconsistent dimensions" {
  let map = "type octile\r\nheight 2\r\nwidth 3\r\nmap\r\n...\r\nT.T\r\n"
  let raw = "version 1\r\n0\texample.map\t3\t2\t0\t0\t2\t0\t2.0\r\n"
  let problem = import_movingai(map, raw, 1, 8)
  assert_eq(problem.rows.to_owned(), ["...", "#.#"])
  assert_eq(problem.agents[0].start, 0)
  assert_eq(problem.agents[0].goal, 2)
  assert_eq(Problem::from_json(problem.json()).json(), problem.json())
  let invalid = try {
    ignore(import_movingai(map, "version 1\n0 m 4 2 0 0 2 0 2.0", 1, 8))
    false
  } catch {
    Invalid(_) => true
  }
  assert_true(invalid)
}

///|
test "replay reconstructs valid routes and flags waiting ticks" {
  let problem = Problem::new([".."], [{ id: "A", start: 0, goal: 1, }], [], 3)
  let replay = replay_json(problem, [[0, 0, 1]])
  guard replay is Object(result) && result["tracks"] is Array([Object(track)]) else {
    fail("unexpected replay shape")
  }
  assert_eq(track["wait_ticks"], Json::array([Json::number(1.0)]))
}

///|
test "Moving AI rejects extra rows but accepts trailing blank lines" {
  let head = "type octile\nheight 1\nwidth 2\nmap\n..\n"
  let scene = "version 1\n0 test.map 2 1 0 0 1 0 1.0\n"
  assert_eq(import_movingai(head + "\n", scene, 1, 3).height, 1)
  let invalid = try {
    ignore(import_movingai(head + "..\n", scene, 1, 3))
    false
  } catch {
    Invalid(_) => true
  }
  assert_true(invalid)
}
