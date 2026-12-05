///|
fn words(line : String) -> Array[String] {
  let out = []
  let mut token = StringBuilder()
  for c in line {
    if c == ' ' || c == '\t' || c == '\r' {
      let text = token.to_string()
      if !text.is_empty() {
        out.push(text)
        token = StringBuilder()
      }
    } else {
      token.write_char(c)
    }
  }
  let tail = token.to_string()
  if !tail.is_empty() {
    out.push(tail)
  }
  out
}

///|
fn decimal(text : String) -> Int32 raise InputError {
  guard !text.is_empty() else { raise Invalid("expected unsigned decimal") }
  let mut total = 0
  for digit in text {
    guard digit >= '0' && digit <= '9' && total <= 10000000 else {
      raise Invalid("invalid unsigned decimal: \{text}")
    }
    total = total * 10 + digit.to_int() - '0'.to_int()
  }
  total
}

///|
fn header(line : String, name : String) -> Int32 raise InputError {
  guard words(line) is [label, value] && label == name else {
    raise Invalid("expected map header " + name)
  }
  decimal(value)
}

///|
pub fn import_movingai(
  map : String,
  scenario : String,
  count : Int32,
  horizon : Int32,
  map_name? : String,
) -> Problem raise InputError {
  guard count > 0 && count <= 128 else { raise Invalid("invalid agent count") }
  let lines = map.split("\n").map(line => line.to_owned()).collect()
  guard lines.length() >= 5 &&
    words(lines[0]) == ["type", "octile"] &&
    words(lines[3]) == ["map"] else {
    raise Invalid("invalid Moving AI map header")
  }
  let height = header(lines[1], "height")
  let width = header(lines[2], "width")
  guard width > 0 &&
    width <= 512 &&
    height > 0 &&
    height <= 512 &&
    lines.length() >= height + 4 else {
    raise Invalid("invalid Moving AI map dimensions")
  }
  let rows = []
  for y in 0..<height {
    guard words(lines[y + 4]) is [row] && row.length() == width else {
      raise Invalid("invalid map row")
    }
    let rendered = StringBuilder()
    for c in row {
      match c {
        '.' | 'G' | 'S' => rendered.write_char('.')
        '@' | 'O' | 'T' | 'W' => rendered.write_char('#')
        _ => raise Invalid("unknown terrain symbol")
      }
    }
    rows.push(rendered.to_string())
  }
  for extra in (height + 4)..<lines.length() {
    guard words(lines[extra]).is_empty() else {
      raise Invalid("map contains extra rows beyond its declared height")
    }
  }
  let records = scenario.split("\n").map(line => line.to_owned()).collect()
  guard !records.is_empty() && words(records[0]) == ["version", "1"] else {
    raise Invalid("expected Moving AI scenario version 1")
  }
  let agents = []
  for offset in 1..<records.length() {
    let columns = words(records[offset])
    if columns.is_empty() {
      continue
    }
    guard columns.length() == 9 &&
      decimal(columns[2]) == width &&
      decimal(columns[3]) == height else {
      raise Invalid("scenario row dimensions do not match map")
    }
    if map_name is Some(expected) && columns[1] != expected {
      raise Invalid("scenario row names a different map: " + columns[1])
    }
    let sx = decimal(columns[4])
    let sy = decimal(columns[5])
    let gx = decimal(columns[6])
    let gy = decimal(columns[7])
    guard sx < width && gx < width && sy < height && gy < height else {
      raise Invalid("scenario coordinate is outside map")
    }
    agents.push({
      id: "agent-\{offset}",
      start: sy * width + sx,
      goal: gy * width + gx,
    })
    if agents.length() == count {
      break
    }
  }
  guard agents.length() == count else {
    raise Invalid("scenario contains too few agents")
  }
  Problem::new(rows, agents, [], horizon)
}
