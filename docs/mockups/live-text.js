const main = document.querySelector('main');
const footer = document.querySelector('footer');

const orb = mood => `<canvas class="orb" data-mood="${mood}"></canvas>`;
const call = (name, label, extra = '') => `<button class="round ${extra}" aria-label="${label}">${icon(name)}</button>`;
const callButtons = ({ chat = false, muted = false } = {}) => [
  call('talk', chat ? 'Hide chat' : 'Show chat', chat ? 'on' : ''),
  call(muted ? 'micoff' : 'mic', muted ? 'Unmute' : 'Mute', muted ? 'on' : ''),
  call('share', 'Share screen'),
  call('hangup', 'Hang up', 'end'),
].join('');
const muteBadge = `<i class="muted">${icon('micoff')}</i>`;

const asked = text => `<p class="me">${text}</p>`;
const chatted = text => `<p class="me aside-talk">${text}</p>`;
const spoke = text => `<p class="voice">${icon('wave')}<span>${text}</span></p>`;
const hermes = text => `<p>${text}</p>`;
const worked = steps => `<div class="act">${icon('done')}<span>Done · ${steps} steps</span>${icon('down')}</div>`;

const start = [
  chatted('Hey, how’s it going'),
  spoke('Doing well. What can I do for you?'),
  asked('Find a table for two near Portas do Sol tonight'),
  worked(4),
  hermes('Canto da Vila has a table for two at 8:15 PM. It’s four minutes on foot from the tram stop.'),
];
const followUp = [
  asked('Table by the window, and tell them it’s for Inês Conceição'),
  worked(2),
  hermes('Booked for 8:15 PM by the window, under Inês Conceição.'),
];

const letters = ['qwertyuiop', 'asdfghjkl', 'zxcvbnm'];
const keyboard = `<div class="keys" aria-hidden="true">${letters.map((keys, i) => `<div>${i === 2 ? '<i class="wide">⇧</i>' : ''}${[...keys].map(key => `<i>${key}</i>`).join('')}${i === 2 ? '<i class="wide">⌫</i>' : ''}</div>`).join('')}<div><i class="wide">?123</i><i>,</i><i class="space"></i><i>.</i><i class="wide">↵</i></div></div>`;

const card = ({ mood, muted = false, typed = '', lines }, side) => {
  const field = typed
    ? `<span class="words typed">${typed}<i class="caret"></i></span>${round('up', 'Send', true)}`
    : '<span class="words ghost">Ask a follow-up</span>';
  return `<div class="dock ${typed ? 'keyed' : ''}">
    <div class="row-up" data-side="${side}"><i class="ring"></i><div class="held">${orb(mood)}${muted ? muteBadge : ''}</div><div class="calls">${callButtons({ chat: true, muted })}</div></div>
    <div class="card"><div class="top"><b>Dinner in Alfama</b>${round('expand', 'Open in Apollo')}</div><div class="said">${lines.join('')}</div><div class="input">${round('plus', 'Add')}${field}</div></div>
    ${typed ? keyboard : ''}</div>`;
};
const places = { right: corner, left: [27, 734] };
const unfolded = side => `<div class="calls beside-calls" data-side="${side}" style="${at(places[side])}">${callButtons()}</div>${ball('listening', places[side])}${finger([places[side][0] + (side === 'right' ? 6 : -6), 727])}`;
const screen = (over, theme) => `<div class="screen" data-theme="${theme}">${status}<div class="under">${guide}</div>${over}<div class="home"></div></div>`;

const steps = [
  ['1', 'Tap the bubble', 'Chat is the fourth button, closest to the bubble. It’s off at the start of every call', unfolded],
  ['2', 'Tap Chat', 'The card opens and the call goes on. What’s said appears as you talk', side => card({ mood: 'listening', lines: start }, side)],
  ['3', 'Mute and type', 'The microphone is off, the bubble keeps its color. What you type goes to Hermes', side => card({ mood: 'listening', muted: true, typed: 'Table by the window, and…', lines: start.slice(2) }, side)],
  ['4', 'It reads the answer to you', 'Also while you’re muted. Tap the bubble or outside to fold the card', side => card({ mood: 'speaking', muted: true, lines: [...start.slice(3), ...followUp] }, side)],
];
const phones = (theme, side = 'right') => steps.map(([mark, name, detail, over]) => `<section><h2><span>${mark}</span>${name}</h2><div class="device">${screen(over(side), theme)}</div><p>${detail}</p></section>`).join('');

const spot = [127, 85];
const bubbles = (body, theme = 'light') => `<div class="bubbles" data-theme="${theme}">${body}</div>`;
const looks = [
  ['Listening', 'As today', ball('listening', spot)],
  ['Muted', 'In color, with a small sign', ball('resting', spot, '', muteBadge)],
  ['Muted, and reading an answer', 'It moves with the voice', ball('speaking', spot, '', muteBadge), 'dark'],
  ['Muted, while Hermes works', 'The droplet circles as usual', ball('resting', spot, 'data-task', muteBadge), 'dark'],
  ['Another app has the sound', 'Only this stays gray, because the voice can’t talk now', ball('resting', spot, 'data-muted', `<span class="off">${icon('micoff')}</span>`)],
  ['After two quiet minutes', 'Says why the call ended. Today it just disappears', `<div class="gone-note">Live hung up after 2 quiet minutes</div>`],
];
const tile = ([name, detail, body, theme]) => `<div class="tile">${bubbles(body, theme)}<p><b>${name}</b>${detail}</p></div>`;

const modes = {
  flow: ['Pale bubbles and quieter lines are what you and the voice said without Hermes. When the voice reads Hermes’s answer out, it isn’t written twice.', () => phones('light')],
  left: ['The bubble stays on the side where it was, and the buttons run from it towards the middle.', () => phones('light', 'left')],
  dark: ['', () => phones('dark')],
  looks: ['Pip works the same way: in color while muted, gray only when something else has the sound.', () => `<section class="selected"><div class="tiles">${looks.map(tile).join('')}</div></section>`],
};

function show() {
  const mode = location.hash.slice(1) in modes ? location.hash.slice(1) : 'flow';
  const [note, body] = modes[mode];
  main.dataset.mode = mode;
  main.innerHTML = body();
  footer.textContent = note;
  document.querySelectorAll('header nav button').forEach(button => button.setAttribute('aria-pressed', button.dataset.mode === mode));
}
document.querySelector('header nav').onclick = event => {
  const { mode } = event.target.dataset;
  if (mode) location.hash = mode;
};
function frame(now) {
  main.querySelectorAll('.ball').forEach(el => circle(el, now / 1000));
  requestAnimationFrame(frame);
}
window.onhashchange = show;
show();
requestAnimationFrame(frame);
