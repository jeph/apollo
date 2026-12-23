const main = document.querySelector('main');
const steps = document.querySelector('.steps');
const footer = document.querySelector('footer');
const logo = '<img class="logo" src="../../app/assets/branding/apollo_dark.png" alt="">';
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

const bank = `<div class="address">${icon('back')}<span>Harbour Bank</span>${icon('more')}</div>
  <div class="bank"><small>Current account</small><h3>€2,418.60</h3><ul>
  <li>Padaria Central<b>−€4.20</b></li><li>Metro de Lisboa<b>−€10.00</b></li><li>Salary<b>+€2,150.00</b></li><li>Mercado da Ribeira<b>−€23.75</b></li></ul></div>`;

const orb = (mood, place = '') => `<canvas class="orb ${place}" data-mood="${mood}"></canvas>`;
const seat = (hint, mood) => `<div class="seat">${round('keyboard', 'Type instead')}<span></span>${round('minus', 'Close')}</div><p class="aside">${hint}</p>${mood ? orb(mood, 'seated') : ''}`;
const head = title => `<div class="head"><b>${title}${icon('down')}</b>${round('expand', 'Open in Apollo')}</div>`;
const me = text => `<div class="me">${text}</div>`;
const step = text => `<div class="step">${icon('screen')}${text}${icon('chevron')}</div>`;
const hermes = text => `<div class="speaker"><i class="dot"></i>Hermes</div><p class="reply">${text}</p>`;
const live = text => `<p class="live">${text}<i class="caret"></i></p>`;
const composer = placeholder => `<div class="input"><span class="ghost">${placeholder}</span>${round('mic', 'Talk', true)}</div>`;
const sheet = body => `<div class="sheet-up">${body}</div>`;
const heights = [5, 10, 18, 12, 7, 15, 25, 32, 18, 8, 12, 23, 17, 11, 6, 9, 15, 8, 5, 11, 20, 27, 14, 7];
const wave = `<span class="wave" aria-hidden="true">${heights.map(h => `<i style="height:${h}px"></i>`).join('')}</span>`;

const chats = [
  { title: 'Lisbon by tram', turns: [
    { ask: 'Which stop has the river view?', looks: true, answer: 'Get off at Portas do Sol. The terrace looks out over the rooftops of Alfama and the river. It gets busy around sunset, so go early if you want a seat.' },
    { ask: 'How far is the cathedral from there?', answer: 'About ten minutes on foot, all downhill. Follow the tram tracks.' },
  ] },
  { title: 'Portuguese phrases', turns: [
    { ask: 'How do I ask for two tickets in Portuguese?', answer: 'Say “Dois bilhetes, por favor.” It sounds like “doysh bee-LYET-esh, poor fah-VOR.”' },
    { ask: 'And how do I say thank you?', answer: 'Say “obrigado” if you’re a man, or “obrigada” if you’re a woman.' },
  ] },
];

const row = (name, title, detail, value) => `<li>${icon(name)}<div>${title}<small>${detail}</small></div>${value}</li>`;
const toggle = '<span class="switch"></span>';
const settings = `<div class="page"><b class="title">Assistant</b><ul>
  ${row('talk', 'Default assistant', 'Hold the power button to ask Apollo', '<em>Open settings</em>')}
  ${row('screen', 'Hermes can see my screen', 'Only while the assistant is open, or its bubble is working on what you asked', toggle)}
  ${row('mic', 'English on this phone', 'Lets Apollo hear you without the internet', '<em>Get · 62 MB</em>')}
  ${row('speaker', 'Read replies aloud', 'When you asked by voice', toggle)}</ul>
  <p class="aside">Android doesn’t let apps ask for this role. Apollo opens the right settings page and you pick it there.</p></div>`;
const option = (name, picture, chosen) => `<li><i class="radio ${chosen ? 'on' : ''}"></i>${picture}${name}</li>`;
const roles = `<div class="system"><h3>Default digital assistant app</h3><ul>${option('None', '<span class="app"></span>')}${option('Google', '<span class="app google">G</span>')}${option('Apollo', logo, true)}</ul>
  <p>Assist apps can help you based on information from the screen you’re viewing.</p></div>`;
const consent = `<div class="scrim"><div class="dialog">${logo}<h3>Allow <b>Apollo</b> to use screen and app data?</h3>
  <p>This assistant will be able to access info and content from the app open on your screen</p><button>Allow</button><button>Don’t allow</button></div></div>`;
const lock = `<div class="lock"><time>8:42</time><span>Tuesday, December 22</span></div>`;

const first = chats[0].turns[0];
const states = [
  ['resting', 'Resting', 'Drifts slowly', 'Tap to talk'],
  ['listening', 'Listening', 'Moves with your voice', 'Tap to send now'],
  ['working', 'Working', 'Swirls', 'Tap to stop'],
  ['speaking', 'Speaking', 'Sends out ripples', 'Tap to interrupt'],
  ['unread', 'New reply', 'A droplet splits off', 'Tap to read'],
];
const gallery = `<div class="gallery">${['day', 'night'].map(tone => `<div class="${tone}">${states.map(([mood]) => orb(mood)).join('')}</div>`).join('')}
  <ul>${states.map(([, name, detail, tap]) => `<li><b>${name}</b><small>${detail}</small><em>${tap}</em></li>`).join('')}</ul></div>`;
const stack = `<div class="stack"><span>D</span><span>${logo}</span></div>`;

const scenarios = {
  try: ['Everything here is simulated. The page never uses your microphone.', []],
  talk: ['The bubble is the only control. Tap it to send early, stop the voice or start talking again.', [
    ['Talk, then pause to send', guide, sheet(`${head('New chat')}${live('Which stop has the river')}${seat('Listening', 'listening')}`)],
    ['Hermes looks if it needs to', guide, sheet(`${head('Lisbon by tram')}${me(first.ask)}${step('Looking at Chrome')}${seat('Tap to stop', 'working')}`)],
    ['Talk over the answer', guide, sheet(`${head('Lisbon by tram')}${me(first.ask)}${hermes(first.answer)}${live('How far is the cathedral')}${seat('Listening', 'listening')}`)],
  ]],
  bubble: ['The assistant’s bubble sits apart from your chat bubbles. The droplet replaces the unread dot.', [
    ['Next to your chat bubbles', guide, `${stack}${orb('unread', 'parked')}`],
    ['One bubble, five moods', null, gallery],
  ]],
  setup: ['The last prompt appears on Android 17 and later. Its wording is Android’s.', [
    ['Start in Apollo', settings, ''],
    ['Pick Apollo in Android', roles, ''],
    ['Allow screen access once', settings, consent],
  ]],
  limits: ['Typing keeps working in every case except the lock screen.', [
    ['Phone is locked', lock, sheet(`<div class="blocked">${icon('lock')}<span><b>Unlock to ask Apollo</b><small>Your chats stay hidden until then.</small></span></div><button class="btn primary">Unlock</button>`)],
    ['The app blocks screenshots', bank, sheet(`${head('New chat')}${me('Did my salary arrive?')}<div class="blocked">${icon('lock')}<span><b>This app hides its screen</b><small>Tell Hermes what you see instead.</small></span></div>${composer('Message Hermes')}`)],
    ['No speech pack? Send audio', guide, sheet(`${head('New chat')}<p class="live">0:04</p><div class="listen">${round('close', 'Cancel')}${wave}${round('up', 'Send', true)}</div><p class="aside">Hermes will transcribe this</p>`)],
  ]],
};

const phone = (page, over) => `<div class="device"><div class="screen ${page === settings || page === lock ? 'dark' : ''}">${status}<div class="under">${page}</div>${over}<div class="home"></div></div></div>`;

function select(index) {
  main.querySelectorAll('section').forEach((section, i) => section.classList.toggle('selected', i === index));
  steps.querySelectorAll('button').forEach((button, i) => button.setAttribute('aria-pressed', i === index));
}

let leave = () => {};

function demo() {
  main.innerHTML = `<section class="selected demo">${phone(guide, `<div class="sheet-up away"></div>${orb('resting', 'gone')}<button class="touch" aria-label="Apollo"></button>`)}
    <button class="power" aria-label="Hold power"></button>
    <div class="controls"><h2></h2><p></p><button class="btn primary" data-do="power">Hold power</button><button class="btn" data-do="talk">Talk over it</button><button class="btn" data-do="close">Close the sheet</button></div></section>`;
  const panel = main.querySelector('.sheet-up');
  const ball = main.querySelector('canvas.orb');
  const touch = main.querySelector('.touch');
  const buttons = Object.fromEntries([...main.querySelectorAll('[data-do]')].map(button => [button.dataset.do, button]));
  const [heading, explanation] = main.querySelectorAll('.controls h2, .controls p');
  let timer;
  let opened = -1;
  let s = { phase: 'off', open: false };
  const wait = (ms, next) => { clearTimeout(timer); timer = setTimeout(next, ms); };
  leave = () => clearTimeout(timer);

  const guidance = {
    off: ['Reading a travel guide', 'Hold the power button to call Apollo. It opens a new chat and starts listening.'],
    listening: ['Apollo is listening', 'Your words appear as you say them. Pause and the message sends.'],
    working: ['Hermes is working', 'It looks at the screen only when the question needs it.'],
    speaking: ['Hermes is talking', 'Talk over it or tap the bubble. The voice stops and Apollo listens.'],
    resting: ['Your turn', 'Tap the bubble to ask something else, or close the sheet and keep reading.'],
    ended: ['End of this sample chat', 'Close the sheet to see the bubble again, then hold power for a new chat.'],
    parked: ['Back to the guide', 'The bubble keeps this chat. Tap it to carry on. Hold power to start a new one.'],
  };

  function moment() {
    if (s.phase === 'off') return 'off';
    if (!s.open) return 'parked';
    return s.phase === 'resting' && s.sent === chats[opened].turns.length ? 'ended' : s.phase;
  }

  function draw() {
    const chat = chats[opened];
    const turns = chat ? chat.turns.slice(0, s.sent) : [];
    const hint = { listening: 'Listening', working: 'Tap to stop', speaking: 'Talk or tap to interrupt', resting: 'Tap to talk' }[s.phase];
    if (s.open) {
      const history = turns.map((turn, i) => {
        const current = i === turns.length - 1;
        const waiting = current && s.phase === 'working';
        const looked = turn.looks ? step(waiting ? 'Looking at Chrome' : 'Looked at Chrome') : '';
        const words = turn.answer.split(' ');
        const reading = current && s.phase === 'speaking';
        const text = reading ? `${words.slice(0, s.word).join(' ')} <span class="ahead">${words.slice(s.word).join(' ')}</span>` : turn.answer;
        return `${me(turn.ask)}${looked}${waiting ? '' : hermes(text)}`;
      }).join('');
      panel.innerHTML = `${head(s.sent ? chat.title : 'New chat')}<div class="messages">${history}</div>${s.phase === 'listening' ? live(s.words) : ''}${seat(hint)}`;
      const messages = panel.querySelector('.messages');
      messages.scrollTop = messages.scrollHeight;
    }
    panel.classList.toggle('away', !s.open);
    ball.classList.toggle('gone', s.phase === 'off');
    ball.classList.toggle('parked', !s.open && s.phase !== 'off');
    ball.classList.toggle('seated', s.open);
    touch.className = `touch ${ball.classList.contains('gone') ? 'gone' : s.open ? 'seated' : 'parked'}`;
    ball.dataset.mood = s.phase === 'off' ? 'resting' : s.phase;
    [heading.textContent, explanation.textContent] = guidance[moment()];
    buttons.power.disabled = s.open;
    buttons.talk.disabled = s.phase !== 'speaking';
    buttons.close.disabled = !s.open;
  }

  function set(change) {
    s = { ...s, ...change };
    draw();
  }

  function listen() {
    const next = chats[opened].turns[s.sent];
    if (!next) return set({ phase: 'resting' });
    const words = next.ask.split(' ');
    set({ phase: 'listening', words: '' });
    const hear = count => {
      set({ words: words.slice(0, count).join(' ') });
      wait(count < words.length ? 260 : 750, () => (count < words.length ? hear(count + 1) : send()));
    };
    wait(700, () => hear(1));
  }

  function send() {
    set({ phase: 'working', sent: s.sent + 1 });
    wait(chats[opened].turns[s.sent - 1].looks ? 2600 : 1500, () => (s.open ? speak(1) : set({ phase: 'unread' })));
  }

  function speak(word) {
    set({ phase: 'speaking', word });
    const length = chats[opened].turns[s.sent - 1].answer.split(' ').length;
    wait(word < length ? 290 : 500, () => (word < length ? speak(word + 1) : set({ phase: 'resting' })));
  }

  function power() {
    if (s.open) return;
    opened = (opened + 1) % chats.length;
    s = { open: true, sent: 0, phase: 'listening', words: '' };
    listen();
  }

  function close() {
    if (s.phase !== 'working') clearTimeout(timer);
    const phase = s.phase === 'working' ? 'working' : 'resting';
    set({ open: false, phase: s.sent ? phase : 'off' });
  }

  function tap() {
    if (!s.open) return set({ open: true, phase: s.phase === 'unread' ? 'resting' : s.phase });
    if (s.phase === 'listening') return s.words ? send() : undefined;
    if (s.phase === 'working') {
      clearTimeout(timer);
      return set({ phase: 'resting' });
    }
    return listen();
  }

  Object.assign(buttons.power, { onclick: power });
  main.querySelector('.power').onclick = power;
  buttons.talk.onclick = listen;
  buttons.close.onclick = close;
  touch.onclick = tap;
  panel.onclick = event => { if (event.target.closest('[aria-label="Close"]')) close(); };
  main.querySelector('.under').onclick = () => { if (s.open) close(); };
  draw();
}

function show(mode) {
  leave();
  leave = () => {};
  const [note, phones] = scenarios[mode];
  main.innerHTML = phones.map(([title, page, over], i) => `<section class="${page ? '' : 'wide'}"><h2><span>0${i + 1}</span>${title}</h2>${page ? phone(page, over) : over}</section>`).join('');
  steps.innerHTML = phones.map((_, i) => `<button>${i + 1}</button>`).join('');
  steps.querySelectorAll('button').forEach((button, i) => { button.onclick = () => select(i); });
  footer.textContent = note;
  document.querySelectorAll('nav button').forEach(button => button.setAttribute('aria-pressed', button.dataset.mode === mode));
  if (mode === 'try') demo();
  else select(0);
}

const current = () => (location.hash.slice(1) in scenarios ? location.hash.slice(1) : 'try');
document.querySelector('nav').onclick = event => {
  const { mode } = event.target.dataset;
  if (mode) location.hash = mode;
};
window.onhashchange = () => show(current());
show(current());
