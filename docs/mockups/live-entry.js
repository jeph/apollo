const main = document.querySelector('main');
const footer = document.querySelector('footer');

const orb = '<canvas class="orb" data-mood="resting"></canvas>';
const pill = (extra = '') => `<button class="live-pill ${extra}" data-do="live">${icon('wave')}Live</button>`;
const chat = (emoji, color, open) => `<span class="chat ${open ? 'open' : ''}" style="background:${color}">${emoji}</span>`;
const all = `<span class="all">${icon('notes')}</span>`;

const row = (concept, { open, held }) => {
  const chats = chat('🍲', '#ffe6a8', open) + chat('🪴', '#b7ead8');
  const start = concept === 'C'
    ? `<button class="orb-live" data-do="live">${orb}Live</button><span class="new ${open ? '' : 'open'}">${icon('plus')}</span>`
    : `${open ? '' : '<i class="ring"></i>'}${orb}`;
  return `<div class="row-up">${start}${chats}${concept === 'A' ? pill(held ? 'pressed' : '') : ''}${all}</div>`;
};
const heading = (concept, open) => {
  if (!open && concept !== 'D') return '';
  return `<div class="top"><b>${open ? 'Dinner in Alfama' : 'New chat'}</b>${concept === 'D' ? pill() : ''}${round('expand', 'Open in Apollo')}</div>`;
};
const switcher = talking => `<div class="switcher"><button class="${talking ? '' : 'on'}" data-do="text">${icon('notes')}Text</button><button class="${talking ? 'on' : ''}" data-do="talk">${icon('wave')}Live</button></div>`;
const field = open => `<div class="input">${round('plus', 'Add')}<span class="words ghost">${open ? 'Ask a follow-up' : 'Ask Apollo'}</span></div>`;
const said = '<div class="said"><p class="me">Find a table for two near Portas do Sol</p><p class="them">Canto da Vila has one at 8:15 PM, four minutes on foot from the tram stop.</p></div>';
const shareOption = `<button class="option" data-do="option">${icon('share')}<span>Share my screen<small>Android asks which app</small></span><i class="switch off"></i></button>`;
const startButton = `<button class="btn primary" data-do="live">${icon('wave')}Start talking</button>`;

const letters = ['qwertyuiop', 'asdfghjkl', 'zxcvbnm'];
const keyboard = `<div class="keys" aria-hidden="true">${letters.map((keys, i) => `<div>${i === 2 ? '<i class="wide">⇧</i>' : ''}${[...keys].map(key => `<i>${key}</i>`).join('')}${i === 2 ? '<i class="wide">⌫</i>' : ''}</div>`).join('')}<div><i class="wide">?123</i><i>,</i><i class="space"></i><i>.</i><i class="wide">↵</i></div></div>`;

const card = (concept, { open = false, talking = false, typing = false, held = false } = {}) => {
  const body = talking
    ? `<div class="talk-side">${orb}${shareOption}${startButton}</div>`
    : `${open ? said : ''}${field(open)}`;
  const popup = held ? `<ul class="popup"><li>${icon('wave')}Live</li><li>${icon('share')}Live with my screen</li></ul>` : '';
  return `<div class="dock ${typing ? 'keyed' : ''}">${popup}${row(concept, { open, held })}<div class="card">${concept === 'B' ? switcher(talking) : ''}${heading(concept, open)}${body}</div>${typing ? keyboard : ''}</div>`;
};
const askFirst = `<div class="dock">${row('A', {})}<div class="card"><h4>Talk live</h4>${shareOption}${startButton}</div></div>`;

const chip = `<span class="chip">${icon('share')}</span>`;
const screen = (over, { theme = 'light', sharing = false } = {}) => `<div class="screen" data-theme="${theme}">${sharing ? status.replace('<svg', `${chip}<svg`) : status}<div class="under">${guide}</div>${over}<div class="home"></div></div>`;
const beside = (name, text, place = corner) => `<div class="beside one" data-do="share" style="${at(place)}">${icon(name)}${text}</div>`;
const badge = `<span class="shared">${icon('share')}</span>`;
const muted = `<span class="off">${icon('micoff')}</span>`;

const pick = '<em class="pick">Recommended</em>';
const label = (mark, text, best) => `${mark ? `<span>${mark}</span>` : ''}${text}${best ? pick : ''}`;
const tile = ([mark, text, best, detail, over, look]) => `<div class="tile ${best ? 'on' : ''}"><div class="crop">${screen(over, look)}</div><p><b>${label(mark, text, best)}</b>${detail}</p></div>`;
const phones = shown => shown.map(([mark, text, best, detail, over, look]) => `<section><h2>${label(mark, text, best)}</h2><div class="device">${screen(over, look)}</div><p>${detail}</p></section>`).join('');

const names = { A: 'Beside the chats', B: 'Text or Live', C: 'Apollo’s bubble', D: 'At the top of the card' };
const concepts = (details, options, look) => Object.keys(names).map(key => [key, names[key], key === 'A', details[key], card(key, options(key)), look]);

const starting = {
  A: 'One tap. Always there, also while you type. The card stays as small as today',
  B: 'Live gets a side of its own, with room for sharing. One more tap for every call',
  C: 'The bubble you tap is the one that stays. New chat moves to its own +',
  D: 'Like the call button in a messenger. A new chat’s card gets a line taller',
};
const continuing = {
  A: 'Same button, same place. The call goes on in this chat',
  B: 'The switch takes a line away from the answer',
  C: 'Same button, but it no longer starts a new chat',
  D: 'Clearest that the call belongs to this chat',
};

const sharing = [
  ['1', 'Offered at the start', true, 'Beside the bubble for five seconds, then it folds away', beside('share', 'Share screen') + ball('listening', corner)],
  ['1', 'Later, on a hold', true, 'Hold the bubble, as today. Or just say “look at my screen”', beside('share', 'Share screen') + ball('listening', corner) + finger([369, 727])],
  ['2', 'Asked before every call', false, 'Nothing to discover, but one more tap each time', askFirst],
  ['3', 'Hold the Live button', false, 'Sharing from the first second, but nothing tells you it’s there', card('A', { held: true })],
];
const ending = [
  ['', 'Tap', false, 'Mutes. Tap again to go on', ball('resting', corner, 'data-muted', muted) + finger([346, 754])],
  ['', 'Hold', false, 'Shares the screen, or stops sharing', beside('unshare', 'Stop sharing') + ball('listening', corner, '', badge) + finger([369, 727]), { sharing: true }],
  ['', 'Drag onto the X', false, 'Hangs up. The only touch that does', `<div class="dim"></div>${drop}${ghosts([corner, [322, 706]])}${ball('listening', [262, 690])}${finger([262, 690])}`],
  ['', 'Afterwards', false, 'Open the assistant again, and the call’s chat is in view', card('A', { open: true })],
];

const part = (no, name, text, tiles) => `<div class="part"><div><span>0${no}</span><h2>${name}</h2><p>${text}</p></div><div class="four">${tiles.map(tile).join('')}</div></div>`;
const modes = {
  overview: ['', () => `<section class="selected parts">${[
    ['One way to start', 'The text field is only for text. Send appears in it once you type.', concepts(starting, () => ({}))],
    ['With a chat open', 'Live goes on in the open chat, as today.', concepts(continuing, () => ({ open: true }))],
    ['Sharing the screen', 'Part of a call, not a second way to start one. Works with any of the four.', sharing],
    ['During a call', 'Without the double tap, every touch does one thing.', ending],
  ].map(([name, text, tiles], i) => part(i + 1, name, text, tiles)).join('')}</section>`],
  start: ['As the power button opens it, with the keyboard up. B is shown after a tap on Live.', () => phones(concepts(starting, key => (key === 'B' ? { talking: true } : { typing: true })))],
  chat: ['The call goes on in the open chat, as today.', () => phones(concepts(continuing, () => ({ open: true })))],
  share: ['1 is one idea in two moments. All of them work with any way to start.', () => phones(sharing)],
  dark: ['', () => phones(concepts(starting, () => ({ typing: true }), { theme: 'dark' }))],
  try: ['Nothing here connects to Hermes or uses your microphone.', trial],
};

const hints = {
  card: 'Start Live.',
  live: 'Tap the bubble to mute, hold it to share the screen, or drag it onto the X to hang up.',
};
const longPress = 400;
const offerTime = 5000;
const catchDistance = 60;
let tried = 'A';
let offerTimer;

function trial() {
  return `<section class="selected trial"><div class="device">${screen('')}</div><div class="pick-list">${Object.keys(names).map(key => `<button data-try="${key}" aria-pressed="${key === tried}">${key} &nbsp;${names[key]}<small>${starting[key]}</small></button>`).join('')}<p></p></div></section>`;
}

function openCard(state = {}) {
  clearTimeout(offerTimer);
  const root = main.querySelector('.trial .screen');
  root.outerHTML = screen(card(tried, state));
  main.querySelector('.pick-list p').textContent = hints.card;
  main.querySelector('.trial .screen').onclick = event => {
    const action = event.target.closest('[data-do]')?.dataset.do;
    if (action === 'talk') openCard({ talking: true });
    if (action === 'text') openCard();
    if (action === 'option') event.target.closest('.option').querySelector('.switch').classList.toggle('off');
    if (action === 'live') startCall(Boolean(main.querySelector('.option .switch:not(.off)')));
  };
}

function startCall(shares) {
  const root = main.querySelector('.trial .screen');
  root.onclick = null;
  root.querySelector('.dock').classList.add('away');
  root.querySelector('.home').insertAdjacentHTML('beforebegin', drop + ball('listening', corner));
  main.querySelector('.pick-list p').textContent = hints.live;
  const bubble = root.querySelector('.ball');
  const x = root.querySelector('.drop');
  const call = { shares: false, muted: false };
  const hideOffer = () => {
    clearTimeout(offerTimer);
    root.querySelector('.beside')?.remove();
  };
  const paint = () => {
    bubble.toggleAttribute('data-muted', call.muted);
    bubble.querySelectorAll('.off, .shared').forEach(mark => mark.remove());
    bubble.insertAdjacentHTML('beforeend', (call.muted ? muted : '') + (call.shares ? badge : ''));
    root.querySelector('.status .chip')?.remove();
    if (call.shares) root.querySelector('.status svg').insertAdjacentHTML('beforebegin', chip);
  };
  const share = () => {
    call.shares = !call.shares;
    hideOffer();
    paint();
  };
  const offer = () => {
    hideOffer();
    bubble.insertAdjacentHTML('beforebegin', call.shares ? beside('unshare', 'Stop sharing') : beside('share', 'Share screen'));
    root.querySelector('.beside').onclick = share;
    offerTimer = setTimeout(hideOffer, offerTime);
  };
  if (shares) share();
  else offer();

  bubble.onpointerdown = down => {
    bubble.setPointerCapture(down.pointerId);
    let moved = false;
    let held = false;
    let near = false;
    const hold = setTimeout(() => {
      held = true;
      offer();
    }, longPress);
    bubble.onpointermove = move => {
      if (held || (!moved && Math.hypot(move.clientX - down.clientX, move.clientY - down.clientY) < 8)) return;
      moved = true;
      clearTimeout(hold);
      hideOffer();
      const box = root.getBoundingClientRect();
      const spot = [(move.clientX - box.left) / box.width * 390, (move.clientY - box.top) / box.height * 800];
      near = Math.hypot(spot[0] - target[0], spot[1] - target[1]) < catchDistance;
      x.classList.add('shown');
      x.classList.toggle('near', near);
      bubble.style.cssText = at(near ? target : spot);
    };
    bubble.onpointerup = () => {
      clearTimeout(hold);
      bubble.onpointermove = null;
      bubble.onpointerup = null;
      x.classList.remove('shown', 'near');
      if (near) return openCard({ open: true });
      if (moved) bubble.style.cssText = at(corner);
      else if (!held) {
        call.muted = !call.muted;
        paint();
      }
    };
  };
}

function show() {
  clearTimeout(offerTimer);
  const mode = location.hash.slice(1) in modes ? location.hash.slice(1) : 'overview';
  const [note, body] = modes[mode];
  main.dataset.mode = mode;
  main.innerHTML = body();
  footer.textContent = note;
  document.querySelectorAll('header nav button').forEach(button => button.setAttribute('aria-pressed', button.dataset.mode === mode));
  if (mode === 'try') openCard();
}
document.querySelector('header nav').onclick = event => {
  const { mode } = event.target.dataset;
  if (mode) location.hash = mode;
};
main.addEventListener('click', event => {
  const choice = event.target.closest('[data-try]')?.dataset.try;
  if (!choice) return;
  tried = choice;
  show();
});
window.onhashchange = show;
show();
