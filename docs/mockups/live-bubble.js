const main = document.querySelector('main');
const footer = document.querySelector('footer');

const looks = {
  ribbons: ['Ribbons', 'The colours stop swirling and run across the bubble as sound waves.', 'Same colours, another pattern. The waves also rise with the voice.'],
  lantern: ['Lantern', 'A light burns inside the bubble in Live, and breathes while nobody talks.', 'Same colours around it. Also glows outside, so it is easy to spot.'],
  petals: ['Petals', 'The drop takes the shape of a soft flower and turns slowly.', 'Same colours, another outline. It is already bumpy, so Crown stands out less.'],
  blush: ['Blush', 'Live leans to the pink and violet in today’s bubble, Text keeps the blue.', 'The only one that shifts the colours. Easy to miss without the other beside it.'],
  spark: ['Spark', 'In Live the bubble carries the star from Apollo’s logo.', 'The bubble itself stays the same. One more mark beside the droplet and the screen badge.'],
  icon: ['Icon', 'The sound wave from the Live button sits in the middle and moves with the voice.', 'Leaves the least doubt. Muting swaps it for today’s crossed-out microphone.'],
};
const recommended = 'ribbons';
let picked = recommended;

const orb = (phase, diameter, look = picked) =>
  `<canvas class="voice-orb" data-phase="${phase}" data-look="${look}" style="--size:${Math.round(diameter * orbReach)}px"></canvas>`;
const pair = (diameter, look) => orb('text', diameter, look) + orb('idle', diameter, look);
const choice = ([key, [title, detail, catches]]) => `<button class="option" data-pick="${key}">
  <div class="stage"><div>${pair(104, key)}<p>Text</p><p>Live</p></div><div>${pair(64, key)}</div></div>
  <div class="words"><b>${title}${recommended === key ? '<em class="pick">Recommended</em>' : ''}</b>${detail}<span>${catches}</span></div></button>`;

const pages = {
  looks: ['Text looks as it does today. Your voice raises the crown and Apollo’s stretches the bubble. Click one to use it in the call.', () =>
    `<section class="selected"><div class="options">${Object.entries(looks).map(choice).join('')}</div></section>`],
  call: ['Simulated, and silent. With the microphone, the bubble pretends to answer when you pause. Your voice stays on this page.', () => `<section class="selected call">
    <div class="device"><div class="screen">${status}<div class="under">${guide}</div><div class="seat-live" style="${at(corner)}">${orb('text', 64)}<i class="sat"></i></div><div class="home"></div></div></div>
    <div class="panel-side"><h2></h2><p class="said"></p><div class="closeup"><div>${orb('text', 118)}</div><div>${orb('text', 118)}</div></div>
    <div class="mix"><div role="group" aria-label="Live look">${Object.entries(looks).map(([key, [title]]) => `<button data-pick="${key}">${title}</button>`).join('')}</div></div>
    <div class="play"><button data-source="demo">Watch a call</button><button data-source="mic">Talk to it</button></div></div></section>`],
};

const rough = n => { const x = Math.sin(n * 127.1) * 43758.5453; return x - Math.floor(x); };
/** About four syllables a second, with a breath after every few words. */
function speech(t, loud) {
  const beat = t * 4.3;
  const n = Math.floor(beat);
  if (n % 11 > 8) return 0;
  return loud * (.45 + .55 * rough(n)) * Math.sin(Math.PI * (beat - n)) ** .7;
}

const beats = [
  [0, 'text', 'Text mode'],
  [3, 'listen', 'Live is on, nobody talks'],
  [6.4, 'listen', 'It hears you', 'You', 'Which stop has the best view?', .7],
  [9.2, 'listen', 'You stopped'],
  [10.2, 'talk', 'It answers', 'Apollo', 'Portas do Sol. You can see the river and the red roofs from there.', .8],
  [14.2, 'listen', 'It waits for you'],
  [16, 'listen', 'It barely hears you', 'You', 'Find me a table near there.', .22],
  [18.8, 'listen', 'You speak up', 'You', 'Find me a table near there!', 1],
  [21.4, 'talk', 'It passes the work on', 'Apollo', 'I’ll find you a table.', .7, true],
  [23.6, 'listen', 'Hermes works, and you can still talk', null, null, 0, true],
  [26.4, 'talk', 'It tells you the result', 'Apollo', 'Canto da Vila has a table at 8:15. Want me to book it?', .85],
  [30.4, 'listen', 'It waits for you'],
  [32.4, 'text', 'You hung up'],
];
const callLength = 35;

let mode;
let moment = 'idle';
let source = 'demo';
let began = null;
let microphone = null;
let answersFrom = null;
let quietSince = null;

/** Android's bubble maps the loudest sample to the same range, from -45 to -10 decibels. */
function microphoneLevel() {
  microphone.analyser.getFloatTimeDomainData(microphone.samples);
  const peak = microphone.samples.reduce((most, sample) => Math.max(most, Math.abs(sample)), 0);
  return clamp((20 * Math.log10(Math.max(peak, 1e-6)) + 45) / 35);
}
async function openMicrophone() {
  const stream = await navigator.mediaDevices.getUserMedia({ audio: true });
  const audio = new AudioContext();
  const analyser = audio.createAnalyser();
  analyser.fftSize = 2048;
  audio.createMediaStreamSource(stream).connect(analyser);
  microphone = { stream, audio, analyser, samples: new Float32Array(analyser.fftSize) };
}
function closeMicrophone() {
  microphone?.stream.getTracks().forEach(track => track.stop());
  microphone?.audio.close();
  microphone = null;
}

/** Answers for a few seconds once the user has said something and paused. */
function pretendCall(t) {
  const level = microphoneLevel();
  if (answersFrom !== null) {
    if (t - answersFrom < 3.6) return { phase: 'talk', title: 'It pretends to answer', level: speech(t, .8) };
    answersFrom = quietSince = null;
  }
  if (level > .35) quietSince = t;
  if (quietSince !== null && t - quietSince > 1.1) answersFrom = t;
  return { phase: 'listen', title: level > .12 ? 'It hears you' : 'It hears nothing', level };
}
function playedCall(t) {
  const now = t % callLength;
  const [from, phase, title, who, text, loud = 0, task = false] = beats.findLast(beat => beat[0] <= now);
  return { phase, title, who, text, task, level: speech(now - from, loud) };
}
function showCall(t, { phase, title, who, text, task }) {
  main.querySelectorAll('canvas').forEach(canvas => { canvas.dataset.phase = phase; });
  const said = who ? `<small>${who.toUpperCase()}</small>${text}` : '';
  const heading = main.querySelector('h2');
  if (heading.textContent !== title) {
    heading.textContent = title;
    main.querySelector('.said').innerHTML = said;
  }
  const seat = main.querySelector('.seat-live');
  seat.toggleAttribute('data-task', Boolean(task));
  circle(seat, t);
}

function draw(t, elapsed) {
  began ??= t;
  const played = t - began;
  let level = 0;
  if (mode === 'call') {
    const call = microphone ? pretendCall(t) : playedCall(played);
    level = call.level;
    showCall(t, call);
  } else {
    level = moment === 'idle' ? 0 : speech(t, .85);
    main.querySelectorAll('canvas + canvas').forEach(canvas => { canvas.dataset.phase = moment; });
  }
  drawVoiceOrbs(t, elapsed, level);
}

const press = (name, value) => document.querySelectorAll(`[data-${name}]:not(body)`).forEach(button => button.setAttribute('aria-pressed', button.dataset[name] === value));
function mark() {
  press('pick', picked);
  press('source', source);
  press('moment', moment);
  press('mode', mode);
}
const address = (to = mode) => `#${to}/${picked}`;
function show() {
  const [wanted, chosen] = location.hash.slice(1).split('/');
  if (chosen in looks) picked = chosen;
  const next = wanted in pages ? wanted : 'looks';
  if (next !== mode) {
    mode = document.body.dataset.mode = next;
    const [note, body] = pages[mode];
    main.innerHTML = body();
    footer.textContent = note;
    began = null;
    closeMicrophone();
    source = 'demo';
  }
  if (mode === 'call') main.querySelectorAll('canvas').forEach(canvas => { canvas.dataset.look = picked; });
  mark();
}
async function listenTo(wanted) {
  closeMicrophone();
  answersFrom = quietSince = null;
  source = wanted;
  began = null;
  mark();
  if (wanted !== 'mic') return;
  try {
    await openMicrophone();
  } catch (error) {
    source = 'demo';
    mark();
    footer.textContent = `The browser didn’t allow the microphone (${error.name}).`;
  }
}
document.onclick = event => {
  const button = event.target.closest('button');
  if (!button) return;
  const { mode: to, source: wanted, moment: shown, pick } = button.dataset;
  if (to) location.hash = address(to);
  if (wanted) listenTo(wanted);
  if (shown) {
    moment = shown;
    mark();
  }
  if (pick) {
    picked = pick;
    location.hash = address();
  }
};

let previous = 0;
let isFrozen = false;
function frame(now) {
  if (isFrozen) return;
  const t = now / 1000;
  draw(t, Math.min(.05, t - previous));
  previous = t;
  requestAnimationFrame(frame);
}
/** For pictures of the page: moves on by a step that doesn't depend on the clock. */
document.addEventListener('step', event => {
  if (!isFrozen) { isFrozen = true; began = null; previous = 0; }
  previous += event.detail;
  draw(previous, event.detail);
});
window.onhashchange = show;
show();
requestAnimationFrame(frame);
