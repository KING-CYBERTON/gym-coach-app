// The live board at the top of the landing page, working like the app's: a
// tick marks a set done, and the last set moves the client to their next
// exercise. The clients are made up.
const CLIENTS = [
  { name: 'Brian Otieno', stage: 'week1', time: 'Week 1', done: 0, plan: [['Goblet squat', 4, 3, 3], ['Push-up', 0, 3, 2]] },
  { name: 'Faith Wanjiru', stage: 'month3', time: 'Month 4', done: 2, plan: [['Goblet squat', 20, 20, 4], ['Bench press', 35, 12, 4]] },
  { name: 'Kevin Mwangi', stage: 'weeks2to4', time: 'Week 3', done: 1, plan: [['Goblet squat', 10, 8, 3], ['Push-up', 0, 6, 3]] },
  { name: 'Amina Hassan', stage: 'month2', time: 'Month 2', done: 3, plan: [['Bench press', 30, 10, 4], ['Lat pulldown', 35, 12, 3]] },
  { name: 'Dennis Kiprop', stage: 'week1', time: 'Week 1', done: 1, plan: [['Push-up', 0, 3, 2], ['Goblet squat', 4, 3, 3]] },
  { name: 'Mercy Chebet', stage: 'month2', time: 'Month 2', done: 2, plan: [['Lat pulldown', 35, 12, 3], ['Bench press', 30, 10, 4]] },
].map((c) => ({ ...c, at: 0 }));

const $ = (id) => document.getElementById(id);
const history = [];

// One arc per set, starting at the top, as in lib/widgets/plate.dart.
const plate = (reps, sets, done) => {
  const arcs = Array.from({ length: sets }, (_, i) =>
    `<circle ${i < done ? 'class="done"' : ''} cx="50" cy="50" r="44" pathLength="${sets * 100}"
      stroke-dasharray="94 ${sets * 100 - 94}" stroke-dashoffset="${-(i * 100 + 3)}" transform="rotate(-90 50 50)"/>`);
  return `<svg viewBox="0 0 100 100" aria-hidden="true">${arcs.join('')}<text x="50" y="64">${reps}</text></svg>`;
};

const row = (c, i) => {
  const finished = c.at === c.plan.length;
  const [exercise, kg, reps, sets] = c.plan[finished ? c.at - 1 : c.at];
  const done = finished ? sets : c.done;
  return `<li class="${c.stage}">
    ${plate(reps, sets, done)}
    <div>
      <p class="who">${c.name} <span>${c.time}</span></p>
      <p>${finished ? 'Done for today' : `${exercise}${kg ? ` · ${kg} kg` : ''}`}</p>
      <p>${finished ? 'All sets finished' : `${reps} reps · set ${done + 1} of ${sets}`}</p>
    </div>
    <button type="button" data-client="${i}" aria-label="Set done for ${c.name}" ${finished ? 'disabled' : ''}>
      <svg viewBox="0 0 24 24" aria-hidden="true"><path d="M6 12.5l4 4 8-9"/></svg>
    </button>
  </li>`;
};

const draw = () => {
  $('clients').innerHTML = CLIENTS.map(row).join('');
  $('undo').disabled = !history.length;
};

$('clients').addEventListener('click', (e) => {
  const button = e.target.closest('button');
  if (!button) return;
  const i = Number(button.dataset.client);
  const c = CLIENTS[i];
  const [exercise, , , sets] = c.plan[c.at];
  history.push([c, c.at, c.done]);
  c.done += 1;
  let said = `${c.name}: set ${c.done} of ${sets} done.`;
  if (c.done === sets) {
    c.at += 1;
    c.done = 0;
    said = c.at < c.plan.length
      ? `${c.name} finished ${exercise.toLowerCase()}. Next: ${c.plan[c.at][0].toLowerCase()}.`
      : `${c.name} is done for today.`;
  }
  draw();
  $('board-note').textContent = said;
  // Drawing replaced the button that was pressed.
  const next = $('clients').querySelectorAll('button')[i];
  (next.disabled ? $('undo') : next).focus({ preventScroll: true });
});

$('undo').addEventListener('click', () => {
  const [c, at, done] = history.pop();
  Object.assign(c, { at, done });
  draw();
  $('board-note').textContent = `Took back the last set for ${c.name}.`;
});

draw();
