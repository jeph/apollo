const icon = name => `<svg class="ic" aria-hidden="true"><use href="#${name}"/></svg>`;
const round = (name, label, primary) => `<button class="round ${primary ? 'submit' : ''}" aria-label="${label}">${icon(name)}</button>`;
const status = `<div class="status">8:42<svg viewBox="0 0 52 14" fill="currentColor"><path d="M0 4Q8-2 16 4L8 13ZM18 13 30 1v12ZM37 2h12v10H37zm13 3h2v4h-2z"/></svg></div>`;

const route = `<svg class="route" viewBox="0 0 342 185" role="img" aria-label="Illustrated route from Graça to Sé Cathedral">
  <rect width="342" height="185" fill="#eee2ce"/>
  <path d="M0 74 38 32 70 53 52 87 14 99ZM209 0l29 42-28 34-27-20 3-56Z" fill="#b8c6a0"/>
  <path stroke="#fff8eb" stroke-width="6" fill="none" d="M-10 98 80 45 120-8M40 163 163-9M206-8 55 202M177 190 269 27 255-5M-10 21 83 55 170 105 243 126M28-9 102 24 218 87 354 30M110-12 231 51 311 27M0 117 104 155 218 183M0 151 87 187M56 0 7 65M289-2 182 188M-5 54 171 150 222 165M6 194 143 4"/>
  <path fill="#90bcc5" d="M342 42 294 68 268 103 211 177 179 185H342Z"/>
  <path d="M255 29 202 41 183 72 198 88 166 116 112 113 85 143" stroke="#b74628" fill="none" stroke-width="4" stroke-linejoin="round"/>
  <g fill="#fff9ed" stroke="#b74628" stroke-width="3"><circle cx="255" cy="29" r="5"/><circle cx="166" cy="116" r="6"/><circle cx="85" cy="143" r="5"/></g>
  <circle cx="166" cy="116" r="12" fill="#cc4a242f" stroke="#b74628"/>
  <g fill="#392e2b" font-family="system-ui" font-size="13" font-weight="600" stroke="#f7eddd" stroke-width="4" paint-order="stroke"><text x="268" y="32">Graça</text><text x="64" y="98">Portas do Sol</text><text x="15" y="166">Sé Cathedral</text></g>
  <text x="257" y="154" font-style="italic" font-size="16" fill="#285663">Tagus</text></svg>`;

const guide = `<div class="address">${icon('back')}<span>fieldnotes.travel</span>${icon('more')}</div>
  <article><div class="mast">Fieldnotes</div><img width="390" height="173" src="lisboa.svg" alt="Illustrated Lisbon at sunset">
    <div class="story-body"><small>LISBON &nbsp; / &nbsp; CITY GUIDE &nbsp; 01</small><h3>Riding Tram 28</h3>
    <p>Board at Graça and ride downhill through Alfama. Get off at Portas do Sol for a view of the river and the red rooftops below.</p>
    ${route}<h4>From the lookout</h4><p>From the terrace you can see the dome of the National Pantheon and the church towers of São Vicente de Fora.</p></div></article>`;

const main = document.querySelector('main');
const steps = document.querySelector('.steps');
const footer = document.querySelector('footer');
const corner = [363, 734];
const target = [195, 712];
const at = ([x, y]) => `--x:${x}px;--y:${y}px`;
const sheet = body => `<div class="sheet-up">${body}</div>`;
const composer = text => `<div class="input"><span class="ghost">${text}</span>${round('wave', 'Live', true)}</div>`;
const row = `<div class="row-up"><i class="ring"></i><canvas class="orb" data-mood="resting"></canvas><span style="background:#ffe6a8">🍲</span><span style="background:#b7ead8">🪴</span><span>${icon('notes')}</span></div>`;
const ball = (mood, place, extra = '', inner = '') => `<div class="ball" style="${at(place)}" ${extra}><canvas class="orb" data-mood="${mood}"></canvas><i class="sat"></i>${inner}</div>`;
const ghosts = places => places.map((place, i) => ball('resting', place, `data-ghost="${i}"`)).join('');
const finger = place => `<i class="tap" style="${at(place)};opacity:1"></i>`;
const ask = (place, side = 'right') => `<div class="ask" data-side="${side}" style="${at(place)}"><div class="question">Book Canto da Vila, 8:15 PM?</div><div class="approve">${round('close', 'Deny')}${round('check', 'Approve')}</div></div>`;
const drop = `<div class="drop" style="${at(target)}">${icon('close')}</div>`;
const look = '<div class="look"><i></i><i></i><i></i><i></i></div>';

const line = (name, title, detail, value = '') => `<li>${icon(name)}<div>${title}<small>${detail}</small></div>${value}</li>`;
const settings = `<div class="page"><b class="title">Live</b><ul>
  ${line('talk', 'ChatGPT', 'Signed in on your Hermes computer', icon('done'))}
  ${line('speaker', 'Voice', 'Juniper', '<em>Choose</em>')}</ul><ul>
  ${line('wave', 'Open in Live', 'Holding the power button starts talking right away', '<span class="switch off"></span>')}
  ${line('screen', 'Hermes can see my screen', 'One picture when you ask about something on it', '<span class="switch"></span>')}
  ${line('clock', 'Hang up when it’s quiet', 'After 2 minutes with nobody talking', '<span class="switch"></span>')}</ul>
  <p class="aside">Live counts toward your ChatGPT plan. Work that Hermes does uses the model you chose for Hermes.</p></div>`;
const phone = (page, over) => `<div class="device"><div class="screen ${page === settings ? 'dark' : ''}">${status}<div class="under">${page}</div>${over}<div class="home"></div></div></div>`;

const scenarios = {
  start: ['The bubble keeps today’s size and shape. The app underneath stays in view and usable.', [
    ['Tap Live', guide, `${row}${sheet(composer('Ask Apollo'))}`],
    ['The card closes', guide, `<div class="closing">${row}${sheet(composer('Ask Apollo'))}</div>${ghosts([[42, 652], [150, 650]])}${ball('resting', [262, 676])}`],
    ['Just talk', guide, ball('listening', corner)],
  ]],
  touch: ['It settles at the nearest edge. Tap to mute. Tap twice to open the chat and type.', [
    ['Drag it anywhere', guide, `${ghosts([corner, [270, 610], [150, 520]])}${ball('resting', [44, 470])}${finger([44, 470])}`],
    ['Drag it onto the X to hang up', guide, `${drop}${ghosts([corner, [322, 706]])}${ball('resting', [262, 690])}${finger([262, 690])}`],
    ['Approve with a tap', guide, `${ask(corner)}${ball('listening', corner)}`],
  ]],
  setup: ['When the plan’s voice runs out, Apollo goes back to Text. It never uses paid minutes.', [
    ['Once, before the first talk', guide, sheet(`<h4>Talk live with Apollo</h4><ul class="lines"><li>${icon('wave')}<span>Your voice goes from this phone straight to OpenAI, on your ChatGPT plan.</span></li><li>${icon('done')}<span>Real work still goes to your own Hermes.</span></li><li>${icon('screen')}<span>Ask about your screen and Hermes takes one picture of it.</span></li></ul><button class="btn primary">Start Live</button><button class="btn quiet">Not now</button>`)],
    ['Settings', settings, ''],
    ['When the plan runs out', guide, sheet(`<div class="blocked">${icon('clock')}<span><b>Your ChatGPT voice is used up</b><small>Hermes is still working on your table.</small></span></div><div class="spent">${composer('Ask a follow-up')}</div>`)],
  ]],
};

const middle = [133, 88];
const tiles = [
  ['Listening', 'Glows and moves with your voice', ball('listening', middle)],
  ['Talking', 'Sends out ripples', ball('speaking', middle)],
  ['Looking at your screen', 'Gone for a moment, so it isn’t in the picture', `${look}${ball('resting', middle, 'data-faint')}`],
  ['Hermes is working', 'A droplet circles it. You can keep talking', ball('listening', middle, 'data-task')],
  ['Needs your OK', 'The only time buttons appear', `${ask([226, 112])}${ball('listening', [226, 112])}`],
  ['Muted', 'Goes grey. Tap again to talk', ball('resting', middle, 'data-muted', `<span class="off">${icon('micoff')}</span>`)],
];

const clamp = (x, a = 0, b = 1) => Math.min(b, Math.max(a, x));
const ease = x => 1 - (1 - clamp(x)) ** 3;
const glide = x => clamp(x) ** 2 * (3 - 2 * clamp(x));
const between = (a, b, p) => a.map((value, i) => value + (b[i] - value) * p);
const place = (el, [x, y]) => {
  el.style.setProperty('--x', `${x}px`);
  el.style.setProperty('--y', `${y}px`);
};

function circle(el, t, gather = 0) {
  const sat = el.querySelector('.sat');
  const shown = el.hasAttribute('data-task') || el.hasAttribute('data-merge');
  const reach = 42 * (1 - gather);
  const angle = t * 2.6;
  sat.style.opacity = shown && gather < 1 ? 1 : 0;
  sat.style.zIndex = Math.sin(angle) > 0 ? 2 : -1;
  sat.style.translate = `${reach * Math.cos(angle)}px ${reach * (.33 * Math.sin(angle) - .26 * Math.cos(angle))}px`;
  sat.style.scale = .85 + .25 * Math.sin(angle);
}

function close(root, p) {
  const gone = clamp(p * 1.6);
  root.querySelector('.sheet-up').style.cssText = `opacity:${1 - gone};translate:0 ${46 * ease(p)}px`;
  root.querySelector('.row-up').style.opacity = 1 - gone;
}

const beats = [
  [0, 'Reading, with Text open', 'resting'],
  [2.6, 'The card closes, the bubble stays', 'resting'],
  [3.6, 'Listening', 'listening', 'You', 'What’s a miradouro?'],
  [5.4, 'It answers small things itself', 'speaking', 'Apollo', 'A viewpoint. Lisbon is full of them.'],
  [7.8, 'Listening', 'listening', 'You', 'Which stop here has the best one?'],
  [10, 'Hermes looks at your screen', 'speaking', 'Apollo', 'Let me look.', 'task'],
  [11.3, 'Hermes looks at your screen', 'resting', 'Hermes', 'Looked at Chrome', 'look'],
  [12.6, 'It knows what you’re reading', 'speaking', 'Apollo', 'Portas do Sol. You can see the river from there.'],
  [15.4, 'Listening', 'listening', 'You', 'Find a table for two near there, around eight.'],
  [18, 'Real work goes to Hermes', 'speaking', 'Apollo', 'I’ll find you a table.', 'task'],
  [19.8, 'Drag it out of the way', 'resting', null, null, 'task'],
  [22, 'Keep reading, or keep talking', 'listening', 'You', 'How do I ask for a table for two?', 'task'],
  [24.2, 'Keep reading, or keep talking', 'speaking', 'Apollo', '“Uma mesa para dois, por favor.”', 'task'],
  [26.4, 'Hermes is still working', 'resting', null, null, 'task'],
  [28, 'The answer drops in', 'resting', 'Hermes', 'Finished: 3 tables', 'merge'],
  [29, 'It tells you without being asked', 'speaking', 'Apollo', 'Canto da Vila has a table at 8:15. Want me to book it?'],
  [32, 'Listening', 'listening', 'You', 'Yes, please.'],
  [33.4, 'Approvals need a tap', 'speaking', 'Apollo', 'Tap to confirm.', 'approve'],
  [36.2, 'Done', 'speaking', 'Apollo', 'Booked. Enjoy the view!'],
  [38, 'Drag it onto the X to hang up', 'resting'],
];
const length = 40.5;
const rowOrb = [42, 652];
const side = [27, 560];

function watch() {
  main.innerHTML = `<section class="selected watch">${phone(guide, `${row}${sheet(composer('Ask Apollo'))}${drop}${ask(side, 'left')}${ball('resting', rowOrb)}<i class="tap"></i>${look}`)}<div class="talk"><h2></h2><ol></ol></div></section>`;
  const root = main.querySelector('.screen');
  const [el, okay, tap, looks, page, x] = ['.ball', '.ask', '.tap', '.look', 'article', '.drop'].map(name => root.querySelector(name));
  const title = main.querySelector('h2');
  const list = main.querySelector('ol');
  let shown = -1;
  return t => {
    const index = beats.findLastIndex(beat => beat[0] <= t);
    const [from, name, mood, , , extra] = beats[index];
    if (index !== shown) {
      shown = index;
      title.textContent = name;
      list.innerHTML = beats.slice(0, index + 1).filter(beat => beat[3]).slice(-8).map(([, , , who, text]) => `<li class="${who.toLowerCase()}"><small>${who}</small>${text}</li>`).join('');
      el.querySelector('canvas').dataset.mood = mood;
      ['task', 'merge'].forEach(kind => el.toggleAttribute(`data-${kind}`, extra === kind));
    }
    close(root, clamp((t - 2) / .5));
    root.querySelectorAll('.row-up canvas, .ring').forEach(part => { part.style.opacity = t < 2 ? 1 : 0; });
    const fly = glide((t - 2) / .6);
    const moved = glide((t - 20.2) / 1.2);
    const left = glide((t - 38.4) / 1);
    let spot = between(rowOrb, corner, fly);
    if (t > 20) spot = between(corner, side, moved);
    if (t > 38) spot = between(side, target, left);
    spot = [spot[0], spot[1] - 40 * Math.sin(Math.PI * (t < 20 ? fly : moved)) * (t < 38)];
    place(el, spot);
    circle(el, t, extra === 'merge' ? ease((t - from) / .8) : 0);
    const seen = extra === 'look' ? 1 - ease((t - from) / .15) + ease((t - from - .75) / .3) : 1;
    const dropped = ease((t - 39.5) / .25);
    el.style.opacity = t < 2 ? 0 : 1;
    el.style.scale = (.81 + .19 * fly) * seen * (1 - dropped);
    looks.style.opacity = extra === 'look' ? clamp((t - from - .15) / .12) * (1 - clamp((t - from - .6) / .3)) : 0;
    okay.style.opacity = extra === 'approve' ? ease((t - from) / .35) * (1 - ease((t - 35.7) / .3)) : 0;
    x.style.opacity = clamp((t - 38.4) / .25) * (1 - clamp((t - 39.7) / .3));
    x.style.translate = `0 ${60 * (1 - ease((t - 38.4) / .3))}px`;
    const holds = (a, b) => clamp((t - a) / .25) * (1 - clamp((t - b) / .2));
    tap.style.opacity = Math.max(holds(1.3, 1.9), holds(20, 21.4), holds(35.1, 35.7), holds(38.1, 39.4));
    place(tap, t < 5 ? [346, 733] : t > 34 && t < 37 ? [153, side[1]] : spot);
    page.style.transform = `translateY(${-150 * glide((t - 24.6) / 1.6) - 60 * glide((t - 26.8) / 1)}px)`;
  };
}

let player = null;
let began = 0;
let frozen = false;
const idle = t => main.querySelectorAll('.ball').forEach(el => circle(el, t));
function frame(now) {
  const t = now / 1000;
  if (frozen) return;
  if (player) player((t - began) % length);
  else idle(t);
  requestAnimationFrame(frame);
}
function select(index) {
  main.querySelectorAll('section').forEach((section, i) => section.classList.toggle('selected', i === index));
  steps.querySelectorAll('button').forEach((button, i) => button.setAttribute('aria-pressed', i === index));
}
function show(mode) {
  player = null;
  steps.innerHTML = '';
  document.querySelectorAll('nav button').forEach(button => button.setAttribute('aria-pressed', button.dataset.mode === mode));
  if (mode === 'try') {
    footer.textContent = 'Simulated. The conversation on the right is only for this page. On the phone you hear it.';
    began = performance.now() / 1000;
    player = watch();
    return;
  }
  if (mode === 'states') {
    footer.textContent = 'Shown larger than life. On the phone it is as big as today’s bubble.';
    main.innerHTML = `<section class="selected"><div class="tiles">${tiles.map(([name, detail, body]) => `<div class="tile"><div class="screenish">${body}</div><p><b>${name}</b>${detail}</p></div>`).join('')}</div></section>`;
    return;
  }
  const [note, phones] = scenarios[mode];
  main.innerHTML = phones.map(([title, page, over], i) => `<section><h2><span>0${i + 1}</span>${title}</h2>${phone(page, over)}</section>`).join('');
  steps.innerHTML = phones.map((_, i) => `<button>${i + 1}</button>`).join('');
  steps.querySelectorAll('button').forEach((button, i) => { button.onclick = () => select(i); });
  footer.textContent = note;
  const closing = main.querySelector('.closing');
  if (closing) close(closing, .4);
  select(0);
}
const modes = ['try', 'start', 'states', 'touch', 'setup'];
const current = () => (modes.includes(location.hash.slice(1)) ? location.hash.slice(1) : 'try');
document.querySelector('header nav').onclick = event => {
  const { mode } = event.target.dataset;
  if (mode) location.hash = mode;
};
document.addEventListener('seek', event => {
  const t = Number(event.detail);
  frozen = true;
  player(t);
  drawOrbs(t, .04);
});
window.onhashchange = () => show(current());
show(current());
requestAnimationFrame(frame);
