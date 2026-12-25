const main = document.querySelector('main');
const footer = document.querySelector('footer');
const sourceBar = document.querySelector('.source');
const heardText = sourceBar.querySelector('output');
const meter = sourceBar.querySelector('.meter i');

const roomy = 'Needs a larger window around the bubble than today’s 5 dp.';
const fits = 'Fits in the bubble’s window as it is.';
const options = {
  looks: {
    dawn: ['Dawn', 'Live turns the liquid from blue to coral and gold, and it breathes.', `Seen at a glance, and orange against blue also works for most colour-blind people. ${fits}`],
    glass: ['Glass', 'In Live the bubble is clear glass with a little liquid at the bottom.', `Differs in shape and not only in colour. Fainter over busy pages. ${fits}`],
    ring: ['Ring', 'The colours stay. In Live a thin ring floats around a smaller bubble.', `The quietest change. The open chat above the sheet already has a ring. ${fits}`],
  },
  hearing: {
    swell: ['Swell', 'The whole bubble grows with your voice and shrinks when you stop.', `The simplest. Its size is your loudness. ${roomy}`],
    crown: ['Crown', 'Your voice raises peaks all around the rim. Louder makes them taller.', `The hardest to miss, and nothing else looks like it. ${roomy}`],
    fill: ['Fill', 'Liquid rises inside as you get louder. In silence it is nearly empty.', `Shows best how well you are heard. ${fits}`],
    halo: ['Halo', 'A thin ring opens and thickens with your voice. The bubble keeps still.', `Clear, but it moves beside the bubble and not in it. ${roomy}`],
  },
  talking: {
    stretch: ['Stretch', 'The body itself speaks. It opens tall on each syllable and springs back.', `Stays one drop of liquid. ${roomy}`],
    waves: ['Waves', 'Each syllable pushes a ring off the bubble and out into the page.', `Sound visibly leaves the bubble. ${roomy}`],
    split: ['Split', 'The drop parts into three that bounce like a sound meter, then joins again.', `Says “audio” the most plainly and is the least like a bubble. ${fits}`],
  },
};
const recommended = { looks: 'dawn', hearing: 'crown', talking: 'stretch' };
const names = { looks: 'Live look', hearing: 'Hearing you', talking: 'Talking back' };
const picks = { ...recommended };

const orb = (phase, diameter, { looks, hearing, talking } = picks) =>
  `<canvas class="voice-orb" data-phase="${phase}" data-look="${looks}" data-hear="${hearing}" data-talk="${talking}" style="--size:${Math.round(diameter * orbReach)}px"></canvas>`;
const stage = (phase, look) => `<div class="stage"><div>${orb(phase, 118, look)}</div><div>${orb(phase, 64, look)}</div></div>`;
const today = (title, phase, detail) => `<div class="option">${stage(phase, { looks: 'today', hearing: 'today', talking: 'today' })}<div class="words"><b>${title}<em>Today</em></b>${detail}</div></div>`;
const phases = { looks: 'idle', hearing: 'listen', talking: 'talk' };
const choice = kind => ([key, [title, detail, catches]]) => `<button class="option" data-kind="${kind}" data-pick="${key}">${stage(phases[kind], { ...picks, [kind]: key })}
  <div class="words"><b>${title}${recommended[kind] === key ? '<em class="pick">Recommended</em>' : ''}</b>${detail}<span>${catches}</span></div></button>`;
const choices = kind => Object.entries(options[kind]).map(choice(kind)).join('');

const pages = {
  looks: ['Nobody is talking in any of these. Click one to use it on the other pages.', () =>
    today('Text', 'text', 'Swirls slowly, and sloshes now and then. This one stays as it is.') + today('Live', 'idle', 'The same colours, shape and movement as in Text.') + choices('looks')],
  hearing: ['All of them follow the same voice. Click one to use it in the call.', () =>
    today('Moves a little', 'listen', 'Silence already gets 35% of the movement, so your voice adds little to it.') + choices('hearing')],
  talking: ['All of them follow the same voice. Click one to use it in the call.', () =>
    today('Ripples', 'talk', 'A pattern on top of the colours. It has its own rhythm and doesn’t follow the voice.') + choices('talking')],
  call: ['Simulated, and silent. With the microphone, the bubble pretends to answer when you pause. Your voice stays on this page.', () => `<section class="selected call">
    <div class="device"><div class="screen">${status}<div class="under">${guide}</div><div class="seat-live" style="${at(corner)}">${orb('text', 64)}<i class="sat"></i></div><div class="home"></div></div></div>
    <div class="panel-side"><h2></h2><p class="said"></p><div class="closeup"><div>${orb('text', 118)}</div><div>${orb('text', 118)}</div></div>
    <div class="mix">${Object.entries(options).map(([kind, all]) => `<div role="group" aria-label="${names[kind]}"><span>${names[kind]}</span>${Object.entries(all).map(([key, [title]]) => `<button data-kind="${kind}" data-pick="${key}">${title}</button>`).join('')}</div>`).join('')}</div>
    <div class="play"><button data-source="demo">Watch a call</button><button data-source="mic">Talk to it</button></div></div></section>`],
};

const loudness = { silent: 0, quiet: .3, normal: .65, loud: 1 };
const rough = n => { const x = Math.sin(n * 127.1) * 43758.5453; return x - Math.floor(x); };
/** About four syllables a second, with a breath after every few words. */
function speech(t, loud) {
  const beat = t * 4.3;
  const n = Math.floor(beat);
  if (n % 11 > 8) return 0;
  return loud * (.45 + .55 * rough(n)) * Math.sin(Math.PI * (beat - n)) ** .7;
}

const tour = [['silent', 2.6], ['quiet', 3.4], ['normal', 3.4], ['loud', 3.4]];
const tourLength = tour.reduce((sum, [, seconds]) => sum + seconds, 0);
function tourAt(t) {
  let left = t % tourLength;
  for (const [name, seconds] of tour) {
    if (left < seconds) return name;
    left -= seconds;
  }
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
let source = 'demo';
let began = 0;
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
  const played = t - began;
  let level = 0;
  if (mode === 'call') {
    const call = microphone ? pretendCall(t) : playedCall(played);
    level = call.level;
    showCall(t, call);
  } else if (mode !== 'looks') {
    const name = source === 'demo' ? tourAt(played) : source;
    level = microphone ? microphoneLevel() : speech(t, loudness[name] ?? 0);
    heardText.textContent = microphone ? 'Your voice' : `${name[0].toUpperCase()}${name.slice(1)} voice`;
    if (name === 'silent') heardText.textContent = 'Nobody talks';
    meter.style.transform = `scaleX(${level})`;
  }
  drawVoiceOrbs(t, elapsed, level);
}

function mark() {
  document.querySelectorAll('[data-pick]').forEach(button => button.setAttribute('aria-pressed', picks[button.dataset.kind] === button.dataset.pick));
  document.querySelectorAll('[data-source]').forEach(button => button.setAttribute('aria-pressed', button.dataset.source === source));
  document.querySelectorAll('nav button').forEach(button => button.setAttribute('aria-pressed', button.dataset.mode === mode));
}
const address = (to = mode) => `#${to}/${Object.values(picks).join('/')}`;
function show() {
  const [wanted, ...chosen] = location.hash.slice(1).split('/');
  Object.keys(picks).forEach((kind, i) => { if (chosen[i] in options[kind]) picks[kind] = chosen[i]; });
  const next = wanted in pages ? wanted : 'looks';
  if (next !== mode) {
    mode = document.body.dataset.mode = next;
    const [note, body] = pages[mode];
    main.innerHTML = mode === 'call' ? body() : `<section class="selected"><div class="options">${body()}</div></section>`;
    footer.textContent = note;
    began = performance.now() / 1000;
  }
  const canvases = mode === 'call' ? main.querySelectorAll('canvas') : [];
  canvases.forEach(canvas => Object.assign(canvas.dataset, { look: picks.looks, hear: picks.hearing, talk: picks.talking }));
  mark();
}
async function listenTo(wanted) {
  closeMicrophone();
  answersFrom = quietSince = null;
  source = wanted;
  began = performance.now() / 1000;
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
  const { mode: to, source: wanted, kind, pick } = button.dataset;
  if (to) location.hash = address(to);
  if (wanted) listenTo(wanted);
  if (kind) {
    picks[kind] = pick;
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
  if (!isFrozen) { isFrozen = true; began = previous = 0; }
  previous += event.detail;
  draw(previous, event.detail);
});
window.onhashchange = show;
show();
requestAnimationFrame(frame);
