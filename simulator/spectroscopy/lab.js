'use strict';

const gases = {
  hydrogen: [
    { name: 'Hδ', rest: 410.17, depth: 0.43 },
    { name: 'Hγ', rest: 434.05, depth: 0.56 },
    { name: 'Hβ', rest: 486.13, depth: 0.76 },
    { name: 'Hα', rest: 656.28, depth: 0.91 },
  ],
  sodium: [
    { name: 'Na D₂', rest: 588.995, depth: 0.83 },
    { name: 'Na D₁', rest: 589.592, depth: 0.61 },
  ],
  none: [],
};

const lower = 380;
const upper = 750;
const lightSpeed = 299792.458; // km/s, also gives THz when divided by nm
const gas = document.querySelector('#gas');
const shift = document.querySelector('#shift');
const reference = document.querySelector('#reference');
const spectrum = document.querySelector('#spectrum');
const plot = document.querySelector('#plot');
const optics = document.querySelector('#optics');

const fraction = wavelength => (wavelength - lower) / (upper - lower);
const wavelengthAt = position => lower + position * (upper - lower);

const colors = [
  [380, 82, 36, 143], [430, 82, 59, 242], [470, 25, 106, 255],
  [495, 14, 210, 238], [530, 60, 226, 109], [565, 193, 240, 62],
  [590, 255, 216, 67], [620, 255, 111, 57], [665, 237, 41, 62],
  [750, 123, 15, 37],
];

function color(wavelength, transmission = 1) {
  const right = Math.max(1, colors.findIndex(stop => stop[0] >= wavelength));
  const [start, ...from] = colors[right - 1];
  const [end, ...to] = colors[right];
  const amount = (wavelength - start) / (end - start);
  return 'rgb(' + from.map((channel, index) =>
    Math.round((channel + (to[index] - channel) * amount) * transmission)).join(' ') + ')';
}

function transmissionAt(wavelength, lines, width) {
  return lines.reduce((value, line) => {
    const distance = (wavelength - line.observed) / width;
    return value * (1 - line.depth * Math.exp(-0.5 * distance ** 2));
  }, 1);
}

function drawOptics(band, width) {
  const ctx = optics.getContext('2d');
  ctx.clearRect(0, 0, optics.width, optics.height);
  const beam = ctx.createLinearGradient(25, 0, 540, 0);
  beam.addColorStop(0, '#fff3bd');
  beam.addColorStop(1, '#c7eaff');
  ctx.fillStyle = beam;
  ctx.fillRect(32, 117, 505, 13);
  ctx.fillStyle = '#89dbff32';
  ctx.strokeStyle = '#9ddfff';
  ctx.lineWidth = 2;
  ctx.beginPath();
  ctx.roundRect(210, 77, 149, 92, 15);
  ctx.fill();
  ctx.stroke();

  for (let y = 48; y <= 221; y++) {
    const wavelength = wavelengthAt(1 - (y - 48) / 173);
    ctx.strokeStyle = color(wavelength, transmissionAt(wavelength, band, width));
    ctx.beginPath();
    ctx.moveTo(540, 123);
    ctx.lineTo(974, y);
    ctx.stroke();
  }

  ctx.fillStyle = '#8cbaff3d';
  ctx.strokeStyle = '#c2deff';
  ctx.beginPath();
  ctx.moveTo(504, 21);
  ctx.lineTo(610, 221);
  ctx.lineTo(411, 221);
  ctx.closePath();
  ctx.fill();
  ctx.stroke();
}

function render() {
  const change = Number(shift.value);
  const factor = 1 + change / 100;
  const velocity = lightSpeed * (1 - factor ** 2) / (1 + factor ** 2);
  const band = gases[gas.value].map(line => ({ ...line, observed: line.rest / factor }));
  // Broaden the displayed dips to keep them visible at this wavelength scale.
  const width = gas.value === 'sodium' ? 0.73 : 1.22;
  document.querySelector('#shift-value').value = (change > 0 ? '+' : '') + change.toFixed(1) + '%';
  document.querySelector('#velocity').textContent = change === 0 ? 'At rest relative to the observer' :
    'Equivalent radial speed: ' + Math.abs(Math.round(velocity)).toLocaleString() +
    ' km/s ' + (velocity > 0 ? 'away' : 'toward the observer');

  drawOptics(band, width);
  const strip = spectrum.getContext('2d');
  const chart = plot.getContext('2d');
  chart.clearRect(0, 0, plot.width, plot.height);
  chart.strokeStyle = '#2d405b';
  for (const y of [12, 72, 132]) {
    chart.beginPath();
    chart.moveTo(0, y);
    chart.lineTo(plot.width, y);
    chart.stroke();
  }
  if (reference.checked) {
    chart.strokeStyle = '#8ba6c8';
    chart.setLineDash([5, 6]);
    for (const line of band) {
      const x = fraction(line.rest) * plot.width;
      chart.beginPath();
      chart.moveTo(x, 0);
      chart.lineTo(x, plot.height);
      chart.stroke();
    }
    chart.setLineDash([]);
  }
  chart.beginPath();
  for (let x = 0; x < spectrum.width; x++) {
    const wavelength = wavelengthAt(x / (spectrum.width - 1));
    const transmission = transmissionAt(wavelength, band, width);
    strip.fillStyle = color(wavelength, transmission);
    strip.fillRect(x, 0, 1, spectrum.height);
    const y = 12 + (1 - transmission) * 120;
    if (x === 0) chart.moveTo(x, y);
    else chart.lineTo(x, y);
  }
  chart.strokeStyle = '#92ecdb';
  chart.lineWidth = 2.5;
  chart.stroke();

  const rows = band.map(line => {
    const row = document.createElement('tr');
    const outside = line.observed < lower || line.observed > upper;
    const cells = [line.name, line.rest.toFixed(2) + ' nm', line.observed.toFixed(2) + ' nm' +
      (outside ? ' (off scale)' : ''), (lightSpeed / line.observed).toFixed(2) + ' THz'];
    for (const value of cells) row.insertCell().textContent = value;
    return row;
  });
  if (rows.length === 0) {
    const row = document.createElement('tr');
    const cell = row.insertCell();
    cell.colSpan = 4;
    cell.textContent = 'No absorption lines in the white-light continuum.';
    rows.push(row);
  }
  document.querySelector('#lines').replaceChildren(...rows);
}

gas.addEventListener('change', render);
shift.addEventListener('input', render);
reference.addEventListener('change', render);
document.querySelector('#reset').addEventListener('click', () => {
  shift.value = 0;
  render();
});
render();
