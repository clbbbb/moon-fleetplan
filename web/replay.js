"use strict";
const byId = id => document.getElementById(id);
const canvas = byId("map");
const time = byId("time");
const play = byId("play");
const colors = ["#087f5b", "#b34d21", "#275caa", "#963d81", "#443e91"];
let report;
let timer;

function stop() {
  clearInterval(timer);
  timer = undefined;
  play.textContent = "播放";
}

function load(value) {
  const { scenario, tracks, metrics } = value;
  if (value.version !== 1 || !scenario || !Array.isArray(scenario.rows) ||
      !scenario.rows.length || scenario.rows.length > 512 ||
      typeof scenario.rows[0] !== "string" || !scenario.rows[0].length ||
      scenario.rows[0].length > 512 ||
      scenario.rows.some(row => typeof row !== "string" || row.length !== scenario.rows[0].length) ||
      !Array.isArray(tracks) || !tracks.length || tracks.length > 128 || !metrics ||
      !Number.isInteger(metrics.makespan) || metrics.makespan < 0 || metrics.makespan > 4096) {
    throw new Error("回放文件格式无效。");
  }
  const bound = scenario.rows.length * scenario.rows[0].length;
  if (tracks.some(track => typeof track?.id !== "string" || !Array.isArray(track.cells) ||
      !track.cells.length || track.cells.length > metrics.makespan + 1 ||
      track.cells.some(cell => !Number.isInteger(cell) || cell < 0 || cell >= bound))) {
    throw new Error("回放中有无效的车辆轨迹。");
  }
  stop();
  report = value;
  time.max = metrics.makespan;
  time.value = 0;
  time.disabled = false;
  play.disabled = false;
  byId("status").textContent = `总到达时间 ${metrics.sum_of_costs} 步 · 最晚到达 ${metrics.makespan} 步`;
  draw();
}

function draw() {
  const { scenario, tracks } = report;
  const width = scenario.rows[0].length;
  const height = scenario.rows.length;
  const size = Math.max(1, Math.min(48, Math.floor(850 / Math.max(width, height))));
  const tick = Number(time.value);
  byId("tick").textContent = `${tick} / ${time.max}`;
  canvas.width = width * size;
  canvas.height = height * size;
  const ctx = canvas.getContext("2d");
  for (let y = 0; y < height; y++) {
    for (let x = 0; x < width; x++) {
      ctx.fillStyle = scenario.rows[y][x] === "#" ? "#243b33" : "#dae6de";
      ctx.fillRect(x * size, y * size, Math.max(1, size - 1), Math.max(1, size - 1));
    }
  }
  const paint = (cell, color) => {
    ctx.fillStyle = color;
    ctx.fillRect(cell % width * size, Math.floor(cell / width) * size, size, size);
  };
  for (const closure of scenario.closures ?? []) {
    if (closure.start <= tick && tick <= closure.end) paint(closure.cell, "#eab75a");
  }
  const items = tracks.map((track, index) => {
    const cells = track.cells;
    const at = cells[Math.min(tick, cells.length - 1)];
    paint(at, colors[index % colors.length]);
    const row = document.createElement("tr");
    const motion = tick >= cells.length - 1 ? "已到达" :
      tick > 0 && cells[tick - 1] === at ? "等待" : "行驶";
    for (const value of [track.id, `(${at % width}, ${Math.floor(at / width)})`, motion]) {
      const td = document.createElement("td");
      td.textContent = value;
      row.append(td);
    }
    return row;
  });
  byId("vehicles").replaceChildren(...items);
}

time.addEventListener("input", draw);
play.addEventListener("click", () => {
  if (timer !== undefined) { stop(); return; }
  if (Number(time.value) >= Number(time.max)) time.value = 0;
  draw();
  play.textContent = "暂停";
  timer = setInterval(() => {
    if (Number(time.value) >= Number(time.max)) { stop(); return; }
    time.value = Number(time.value) + 1;
    draw();
  }, 480);
});
byId("file").addEventListener("change", async event => {
  try {
    const file = event.target.files[0];
    if (!file) return;
    if (file.size > 16_000_000) throw new Error("回放文件过大。");
    load(JSON.parse(await file.text()));
  } catch (error) {
    byId("status").textContent = error.message;
  } finally {
    event.target.value = "";
  }
});
byId("sample").addEventListener("click", () => load({
  version: 1, scenario: { rows: ["...", "#.#"] },
  metrics: { makespan: 4, sum_of_costs: 7 },
  tracks: [{ id: "A", cells: [0, 1, 4, 1, 2] }, { id: "B", cells: [2, 2, 1, 0] }],
}));
