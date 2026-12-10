"use strict";

const solarGM = 4 * Math.PI ** 2; // AU³/yr²
const lightSpeed = 63241.077; // AU/yr
const innerEdge = 0.05; // AU
const driftConstant = 4 * solarGM / lightSpeed;
const number = new Intl.NumberFormat("en", { maximumFractionDigits: 0 });
const byId = (id) => document.getElementById(id);
const canvas = byId("view");
const context = canvas.getContext("2d");
const play = byId("play");
const status = byId("status");

let elapsed = 0;
let lastFrame;
let running = false;

function readModel() {
  return {
    start: Number(byId("start").value),
    beta: byId("drag").checked ? Number(byId("beta").value) : 0
  };
}

function arrivalTime(start, beta) {
  return beta === 0 ? Infinity : (start ** 2 - innerEdge ** 2) / (driftConstant * beta);
}

function radiusAt(start, beta, time) {
  return Math.sqrt(Math.max(innerEdge ** 2, start ** 2 - driftConstant * beta * time));
}

function draw(start, selectedRadius, comparisonRadius) {
  const width = canvas.clientWidth;
  const height = canvas.clientHeight;
  const pixelRatio = Math.min(devicePixelRatio || 1, 2);
  const pixelWidth = Math.round(width * pixelRatio);
  const pixelHeight = Math.round(height * pixelRatio);
  if (canvas.width !== pixelWidth || canvas.height !== pixelHeight) {
    canvas.width = pixelWidth;
    canvas.height = pixelHeight;
  }
  context.setTransform(pixelRatio, 0, 0, pixelRatio, 0, 0);
  context.clearRect(0, 0, width, height);
  const x = width / 2;
  const y = height / 2;
  const scale = Math.min(width, height) * 0.41 / start;

  function ring(radius, color, lineWidth, dash = []) {
    context.beginPath();
    context.arc(x, y, radius * scale, 0, 2 * Math.PI);
    context.strokeStyle = color;
    context.lineWidth = lineWidth;
    context.setLineDash(dash);
    context.stroke();
    context.setLineDash([]);
  }

  for (let radius = 0.5; radius < start; radius += 0.5) {
    ring(radius, "#99b8da29", 1);
  }
  ring(start, "#91a7c580", 1);
  ring(comparisonRadius, "#f5be78", 2);
  ring(selectedRadius, "#92ecdb", 2, [5, 4]);

  context.fillStyle = "#ffd997";
  context.shadowColor = "#ffb550";
  context.shadowBlur = 19;
  context.beginPath();
  context.arc(x, y, 5, 0, 2 * Math.PI);
  context.fill();
  context.shadowBlur = 0;

  context.font = "13px system-ui";
  context.fillStyle = "#92ecdb";
  context.fillText("Selected β · dashed", 16, 25);
  context.fillStyle = "#f5be78";
  context.fillText("Half β · solid", 16, 45);
}

function render() {
  const { start, beta } = readModel();
  const selectedRadius = radiusAt(start, beta, elapsed);
  const comparisonRadius = radiusAt(start, beta / 2, elapsed);
  byId("elapsed").textContent = number.format(elapsed) + " yr";
  byId("radius").textContent = selectedRadius.toFixed(2) + " AU";
  byId("comparison").textContent = comparisonRadius.toFixed(2) + " AU";
  byId("lifetime").textContent = beta === 0 ? "Drag off" : number.format(arrivalTime(start, beta)) + " yr";
  draw(start, selectedRadius, comparisonRadius);
}

function setRunning(next) {
  running = next;
  lastFrame = undefined;
  play.textContent = running ? "Pause" : "Play";
}

function reset() {
  setRunning(false);
  status.hidden = true;
  elapsed = 0;
  render();
}

function frame(now) {
  if (!running) return;
  const seconds = lastFrame === undefined ? 0 : Math.min((now - lastFrame) / 1000, 0.1);
  lastFrame = now;
  const { start, beta } = readModel();
  const end = arrivalTime(start, beta / 2);
  elapsed = Math.min(end, elapsed + seconds * Number(byId("speed").value));
  render();
  if (elapsed >= end) {
    setRunning(false);
    status.textContent = "Both dust populations reached the inner edge.";
    status.hidden = false;
  } else {
    pendingFrame = requestAnimationFrame(frame);
  }
}

let pendingFrame;
play.addEventListener("click", () => {
  cancelAnimationFrame(pendingFrame);
  if (running) {
    setRunning(false);
    return;
  }
  if (!status.hidden) reset();
  setRunning(true);
  pendingFrame = requestAnimationFrame(frame);
});
byId("reset").addEventListener("click", reset);
byId("drag").addEventListener("change", reset);
byId("beta").addEventListener("input", (event) => {
  byId("beta-value").value = Number(event.target.value).toFixed(2);
  reset();
});
byId("start").addEventListener("input", (event) => {
  byId("start-value").value = Number(event.target.value).toFixed(1) + " AU";
  reset();
});
byId("speed").addEventListener("input", (event) => {
  byId("speed-value").value = number.format(Number(event.target.value)) + " yr/s";
});
new ResizeObserver(render).observe(canvas);
reset();
