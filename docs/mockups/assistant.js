const main = document.querySelector('main');
const preview = document.querySelector('dialog');
const steps = document.querySelector('.steps');
const logo = '<img class="logo" src="../../app/assets/branding/apollo_dark.png" alt="">';
const icon = name => `<svg class="ic" aria-hidden="true"><use href="#${name}"/></svg>`;
const control = (name, action, label) => `<button class="round" data-action="${action}" aria-label="${label}" title="${label}">${icon(name)}</button>`;
const status = `<div class="status">8:42<svg viewBox="0 0 52 14" fill="currentColor"><path d="M0 4Q8-2 16 4L8 13ZM18 13 30 1v12ZM37 2h12v10H37zm13 3h2v4h-2z"/></svg></div>`;
const guides = [
  { title: 'Riding Tram 28', intro: 'Board at Graça and ride downhill through Alfama. Get off at Portas do Sol for a view of the river and the red rooftops below.', detail: 'From the terrace you can see the dome of the National Pantheon and the church towers of São Vicente de Fora.', next: 'Walk to the cathedral' },
  { title: 'A walk through Alfama', intro: 'From Portas do Sol, follow the tram tracks downhill to Sé Cathedral. Allow ten minutes for the walk along the cobbled streets.', detail: 'At the cathedral, leave the tram tracks behind and turn toward the waterfront. Stop for coffee on the square.', next: 'Back to Tram 28' },
];
const samples = [
  ['Which stop has the river view?', 'Get off at <b>Portas do Sol</b>. The terrace looks out over the red rooftops of Alfama and the river.'],
  ['How far is the cathedral from there?', 'It’s a <b>ten-minute walk</b> downhill from Portas do Sol. Follow the tram tracks.'],
  ['How do I ask for two tickets in Portuguese?', 'Say <b>“Dois bilhetes, por favor.”</b> That’s “Two tickets, please.”'],
  ['And a return ticket?', 'Ask for <b>“Um bilhete de ida e volta, por favor.”</b> That’s one round-trip ticket.'],
];
const scenarios = {
  chat: ['Drag the bubble', 'Talk while you scroll', 'Tap to keep chatting'],
  screen: ['Choose what to share', 'Browse with capture on', 'Check the frame and send'],
  resume: ['A reply is ready', 'Return to the same chat', 'Switch or start fresh'],
  setup: ['Enable the bubble', 'Choose your assistant', 'When capture is unavailable'],
};
let mode;

function route(page) {
  return `<svg class="route" viewBox="0 0 342 185" role="img" aria-label="Illustrated route from Graça to Sé Cathedral">
    <rect width="342" height="185" fill="#eee2ce"/>
    <path d="M0 74 38 32 70 53 52 87 14 99ZM209 0l29 42-28 34-27-20 3-56Z" fill="#b8c6a0"/>
    <path stroke="#fff8eb" stroke-width="6" fill="none" d="M-10 98 80 45 120-8M40 163 163-9M206-8 55 202M177 190 269 27 255-5M-10 21 83 55 170 105 243 126M28-9 102 24 218 87 354 30M110-12 231 51 311 27M0 117 104 155 218 183M0 151 87 187M56 0 7 65M289-2 182 188M-5 54 171 150 222 165M6 194 143 4"/>
    <path fill="#90bcc5" d="M342 42 294 68 268 103 211 177 179 185H342Z"/>
    <path d="M255 29 202 41 183 72 198 88 166 116 112 113 85 143" stroke="#b74628" fill="none" stroke-width="4" stroke-linejoin="round"/>
    <g fill="#fff9ed" stroke="#b74628" stroke-width="3"><circle cx="255" cy="29" r="5"/><circle cx="166" cy="116" r="6"/><circle cx="85" cy="143" r="5"/></g>
    <circle cx="${page ? 85 : 166}" cy="${page ? 143 : 116}" r="12" fill="#cc4a242f" stroke="#b74628"/>
    <g fill="#392e2b" font-family="system-ui" font-size="13" font-weight="600" stroke="#f7eddd" stroke-width="4" paint-order="stroke"><text x="268" y="32">Graça</text><text x="64" y="98">Portas do Sol</text><text x="15" y="166">Sé Cathedral</text></g>
    <text x="257" y="154" font-style="italic" font-size="16" fill="#285663">Tagus</text></svg>`;
}

function guide(page, interactive = true) {
  const g = guides[page];
  const tag = interactive ? 'button' : 'span';
  return `<article data-guide="${page}"><div class="mast">Fieldnotes</div><div class="travel"><img width="390" height="173" src="lisboa.svg" alt="Illustrated Lisbon at sunset"></div>
    <div class="story-body"><small>LISBON &nbsp; / &nbsp; CITY GUIDE &nbsp; 0${page + 1}</small><h3>${g.title}</h3><p>${g.intro}</p>
    ${route(page)}<${tag} class="next" data-action="page">${g.next}${icon('next')}</${tag}><h4>${page ? 'Down to the river' : 'From the lookout'}</h4><p>${g.detail}</p></div></article>`;
}

function frame({page, offset}) {
  return `<div class="frame" inert><div class="address">${icon('back')}<span>fieldnotes.travel</span>${icon('more')}</div><div class="crop"><div style="transform:translateY(-${offset}px)">${guide(page, false)}</div></div></div>`;
}

function attachment(image, sent) {
  return `<div class="snapshot"><button class="inspect" data-action="preview" data-page="${image.page}" data-offset="${image.offset}">
    <span class="mini" aria-hidden="true">${frame(image)}</span><span><b>${sent ? 'Screenshot' : 'One frame'}</b><small>${sent ? guides[image.page].title : 'Tap to preview'}</small></span></button>
    ${sent ? '' : control('close', 'remove', 'Remove screenshot')}</div>`;
}

function history(chat) {
  return chat.turns.map(t => `<div class="exchange"><div class="me">${t.image ? attachment(t.image, true) : ''}<p></p></div>
    <div class="speaker"><i class="dot"></i>Hermes</div><div class="reply">${t.answer}</div></div>`).join('');
}

function example(index) {
  const [text, answer] = samples[index];
  return { title: index === 2 ? 'Portuguese phrases' : 'Lisbon by tram', turns: [{ text, answer, image: index < 2 ? { page:index, offset:0 } : null }] };
}

function setup(stage) {
  if (stage === 'settings') return `<div class="intro"><b>Settings</b><div class="emblem">${logo}</div><h3>Assistant bubble</h3>
    <p>Keep a conversation with Hermes nearby while you use other apps.</p>
    <ul class="rows"><li class="tall">${icon('talk')}<div>Display over other apps<small>Required for the floating bubble.</small></div></li>
    <li class="tall">${icon('screen')}<div>Screen sharing is off<small>Start it separately when you want to ask about an app.</small></div></li></ul>
    <button class="btn primary" data-action="overlay">Allow display over other apps</button></div>`;
  if (stage === 'overlay') return `<div class="android">${logo}<h3>Display over other apps</h3><p>Allow Apollo to show a floating chat over other apps?</p><button data-action="role">Allow</button><button data-action="settings">Cancel</button></div>`;
  return `<div class="android">${logo}<h3>Use Apollo as your default digital assistant?</h3><p>Use your phone’s assistant shortcut to call Apollo. You can also use the bubble without changing your assistant.</p><button data-action="ready">Set as default</button><button data-action="ready">Keep current assistant</button></div>`;
}

function voiceBar() {
  const wave = [5,10,18,12,7,15,25,32,18,8,12,23,17,11,6,9,15,8,5];
  return `<div class="voice">${control('close','cancel','Cancel voice')}<span class="wave" aria-hidden="true">${wave.map((h,i) => `<i style="height:${h}px;animation-delay:-${i * 73}ms"></i>`).join('')}</span>${control('check','review','Review voice draft')}</div>`;
}

function panel(s) {
  const {active, picker, sharing, image, blocked, chats} = s;
  const title = active?.title ?? 'New chat';
  const head = `<div class="head"><button class="choose" data-action="choose">${title}${icon('down')}</button>${control('minus','collapse','Collapse chat')}</div>`;
  if (picker) return `${head}<div class="picker"><button data-action="fresh">${icon('talk')}New chat</button>${chats.map((chat, i) => `<button data-action="resume" data-index="${i}">${icon('history')}${chat.title}${active === chat ? icon('check') : ''}</button>`).join('')}<button data-action="dismiss">${icon('close')}Dismiss bubble</button></div>`;
  if (s.consent) return `${head}<div class="consent"><h3>Share with Apollo?</h3><p>Choose one app in Android’s picker. Capture stays on while you browse. Only frames you send go to Hermes.</p>
    <button class="btn primary" data-action="allow">Share browser</button><button class="btn quiet" data-action="cancel">Cancel</button></div>`;
  return `${head}${active ? `<div class="messages" aria-live="polite">${history(active)}</div>` : ''}
    ${blocked ? `<div class="blocked">${icon('lock')}<span>Screen unavailable. You can still chat.</span></div>` : ''}
    ${image ? attachment(image, false) : ''}
    <form class="input">${blocked || image ? '' : control('screen',sharing ? 'attach' : 'consent',sharing ? 'Attach current frame' : 'Start screen sharing')}
      <textarea aria-label="Message Hermes" placeholder="${active ? 'Ask a follow-up' : 'Message Hermes'}" rows="1"></textarea>
      <button class="round submit" type="submit"></button></form>`;
}

function mount(device, initial) {
  const s = {page:0, draft:'', x:316, y:667, chats:[], ...initial};
  if (s.active) s.chats.unshift(s.active);
  device.innerHTML = `<div class="screen">${status}<div class="browser"></div><div class="home"></div><div class="floating"></div></div>`;
  const screen = device.querySelector('.screen');
  const browser = screen.querySelector('.browser');
  const floating = screen.querySelector('.floating');
  const viewport = () => browser.querySelector('.viewport');
  const currentFrame = () => ({page:s.page, offset:viewport().scrollTop});
  function navigate() {
    browser.innerHTML = `<div class="address"><button data-action="page" aria-label="Switch guide">${icon('back')}</button><span>fieldnotes.travel</span>${icon('more')}</div><div class="viewport">${guide(s.page)}</div>`;
    viewport().scrollTop = s.offset ?? 0;
    s.offset = 0;
  }
  function position() {
    const bubble = floating.querySelector('.orb');
    bubble.style.left = `${s.x}px`;
    bubble.style.top = `${s.y}px`;
    const card = floating.querySelector('.chat-card');
    if (card) {
      card.style.left = s.x < 166 ? '14px' : '44px';
      const above = s.y > 382;
      card.style.maxHeight = `${above ? s.y - 60 : 704 - s.y}px`;
      card.style.top = above ? 'auto' : `${s.y + 70}px`;
      card.style.bottom = above ? `${814 - s.y}px` : 'auto';
      card.classList.toggle('above', above);
      card.style.setProperty('--tail', `${s.x + 28 - (s.x < 166 ? 14 : 44)}px`);
    }
    const stopButton = floating.querySelector('.stop');
    if (stopButton) {
      stopButton.style.left = `${s.x < 166 ? s.x + 65 : s.x - 161}px`;
      const shift = s.voice ? (s.y < 128 ? 55 : -55) : 0;
      stopButton.style.top = `${s.y + 6 + shift}px`;
    }
    const voice = floating.querySelector('.voice');
    if (voice) {
      voice.style.top = `${s.y}px`;
      voice.style.left = `${s.x < 166 ? s.x + 64 : s.x - 204}px`;
    }
  }
  function draggable(bubble) {
    let start;
    bubble.onpointerdown = e => {
      if (e.button !== 0 || !e.isPrimary) return;
      bubble.setPointerCapture(e.pointerId);
      start = { x:e.clientX, y:e.clientY, left:s.x, top:s.y, scale:screen.getBoundingClientRect().width / 390, time:e.timeStamp };
    };
    bubble.onpointermove = e => {
      if (!start || !bubble.hasPointerCapture(e.pointerId)) return;
      const dx = (e.clientX - start.x) / start.scale;
      const dy = (e.clientY - start.y) / start.scale;
      if (!start.drag && Math.hypot(dx,dy) < 6) return;
      start.drag = true;
      floating.classList.add('dragging');
      s.x = Math.max(12, Math.min(322, start.left + dx));
      s.y = Math.max(60, Math.min(706, start.top + dy));
      position();
    };
    bubble.onpointerup = bubble.onpointercancel = e => {
      if (!start || !bubble.hasPointerCapture(e.pointerId)) return;
      const dx = (e.clientX - start.x) / start.scale;
      const fling = e.type === 'pointerup' && Math.abs(dx) > 34 && e.timeStamp - start.time < 220;
      const left = fling ? dx < 0 : s.x < 166;
      floating.classList.remove('dragging');
      if (start.drag) {
        s.x = left ? 12 : 322;
        position();
      }
      bubble.onclick = event => {
        if (event.detail && start?.drag) event.stopPropagation();
      };
    };
    bubble.onkeydown = e => {
      if (!e.key.startsWith('Arrow')) return;
      e.preventDefault();
      if (e.key === 'ArrowLeft') s.x = 12;
      if (e.key === 'ArrowRight') s.x = 322;
      if (e.key === 'ArrowUp') s.y = Math.max(60, s.y - 60);
      if (e.key === 'ArrowDown') s.y = Math.min(706, s.y + 60);
      position();
    };
  }
  function compose(field) {
    const submit = field.form.querySelector('.submit');
    field.value = s.draft;
    function update() {
      s.draft = field.value;
      field.style.height = 'auto';
      field.style.height = `${field.scrollHeight}px`;
      const send = !!s.draft.trim();
      submit.innerHTML = icon(send ? 'up' : 'mic');
      submit.setAttribute('aria-label', send ? 'Send' : 'Talk');
    }
    field.oninput = update;
    field.onkeydown = e => {
      if (e.key === 'Enter' && !e.shiftKey && !e.isComposing) {
        e.preventDefault();
        if (field.value.trim()) field.form.requestSubmit();
      }
    };
    field.form.onsubmit = e => {
      e.preventDefault();
      const text = s.draft.trim();
      if (!text) {
        s.voice = true;
        s.open = false;
        render();
        return;
      }
      const index = samples.findIndex(([q]) => q === text);
      const answer = index < 0 ? 'This local demo has sample replies. Tap the mic to try one.' :
        index < 2 && s.image?.page !== index ? 'Attach the matching guide or tell me what it says.' : samples[index][1];
      s.active ??= { title:s.image ? 'Lisbon by tram' : index === 2 ? 'Portuguese phrases' : 'Assistant chat', turns:[] };
      s.active.turns.push({ text, answer, image:s.image });
      s.chats = [s.active, ...s.chats.filter(c => c !== s.active)];
      s.image = null;
      s.draft = '';
      render();
    };
    update();
  }
  function render() {
    screen.classList.toggle('setup', !!s.stage);
    screen.classList.toggle('recording', !!s.voice);
    if (s.stage) {
      floating.innerHTML = setup(s.stage);
      return;
    }
    if (s.hidden) {
      floating.innerHTML = `<button class="restore" data-action="restore">${logo}Show Apollo</button>`;
      return;
    }
    floating.innerHTML = `${s.sharing ? `<button class="stop" data-action="stop">${icon('screen')}Capturing · Stop</button>` : ''}
      ${s.open ? `<div class="chat-card">${panel(s)}</div>` : ''}
      ${s.voice ? voiceBar() : ''}
      <button class="orb ${s.sharing ? 'capturing' : ''} ${s.unread ? 'unread' : ''}" data-action="toggle" aria-label="${s.open ? 'Minimize Apollo' : 'Open Apollo'}" aria-expanded="${!!s.open}">${logo}</button>`;
    const bubble = floating.querySelector('.orb');
    draggable(bubble);
    position();
    const field = floating.querySelector('textarea');
    if (field) compose(field);
    const messages = floating.querySelector('.messages');
    if (messages) {
      messages.querySelectorAll('.me > p').forEach((p,i) => p.textContent = s.active.turns[i].text);
      messages.scrollTop = messages.scrollHeight;
    }
  }
  function stop() {
    s.sharing = false;
    s.image = null;
    s.voice = false;
  }
  device.onclick = event => {
    const button = event.target.closest('[data-action]');
    if (!button) return;
    const action = button.dataset.action;
    switch (action) {
      case 'page': s.page = 1 - s.page; navigate(); return;
      case 'settings': case 'overlay': case 'role': s.stage = action; break;
      case 'ready': s.stage = null; break;
      case 'restore': s.hidden = false; break;
      case 'dismiss': stop(); s.hidden = true; s.open = false; s.picker = false; s.draft = ''; s.active = null; break;
      case 'collapse': case 'toggle':
        s.open = !s.open;
        s.voice = s.picker = s.consent = s.unread = false;
        break;
      case 'choose': s.picker = !s.picker; s.consent = false; break;
      case 'fresh': case 'resume': {
        const target = action === 'resume' ? s.chats[button.dataset.index] : null;
        if (target !== s.active) {
          if (s.draft && !window.confirm('Discard the draft and switch chats?')) return;
          stop();
          s.draft = '';
          s.active = target;
        }
        s.picker = false;
        break;
      }
      case 'consent': s.consent = true; break;
      case 'allow': s.consent = false; s.sharing = true; s.open = false; break;
      case 'stop': stop(); break;
      case 'cancel': s.voice = s.consent = false; s.open = true; break;
      case 'attach': s.image = currentFrame(); break;
      case 'review':
        s.voice = false;
        s.open = true;
        if (s.sharing) s.image ??= currentFrame();
        s.draft = samples[s.image?.page ?? (s.active?.turns.at(-1).text === samples[2][0] ? 3 : 2)][0];
        break;
      case 'remove': s.image = null; break;
      case 'preview':
        preview.querySelector('div').innerHTML = frame({page:Number(button.dataset.page),offset:Number(button.dataset.offset)});
        preview.showModal();
        return;
    }
    render();
  };
  navigate();
  render();
  return () => {
    const field = floating.querySelector('textarea');
    if (field) field.oninput();
    const messages = floating.querySelector('.messages');
    if (messages) messages.scrollTop = messages.scrollHeight;
  };
}

let refresh;
function select(index) {
  main.querySelectorAll('section').forEach((section,i) => section.classList.toggle('selected', i === index));
  refresh[index]();
  steps.querySelectorAll('button').forEach((b,i) => b.setAttribute('aria-pressed', i === index));
}

function show(scenario) {
  mode = scenario;
  document.querySelectorAll('nav button').forEach(b => b.setAttribute('aria-pressed', b.dataset.mode === mode));
  const states = {
    chat: [{}, {voice:true, offset:178, x:12, y:624}, {active:example(2), open:true}],
    screen: [{open:true, consent:true}, {sharing:true, page:1, y:104}, {sharing:true, open:true, image:{page:0,offset:0}, draft:samples[0][0]}],
    resume: [{active:example(0), unread:true, page:1}, {active:example(0), open:true, page:1, x:12}, {active:example(0), open:true, picker:true, chats:[example(2)], page:1}],
    setup: [{stage:'settings'}, {stage:'role'}, {blocked:true,open:true}],
  }[mode];
  main.innerHTML = scenarios[mode].map((title,i) => `<section><h2><span>0${i+1}</span>${title}</h2><div class="device"></div></section>`).join('');
  refresh = Array.from(main.querySelectorAll('.device'), (device,i) => mount(device, states[i]));
  steps.innerHTML = scenarios[mode].map((title,i) => `<button aria-label="${title}">${i+1}</button>`).join('');
  steps.querySelectorAll('button').forEach((b,i) => b.onclick = () => select(i));
  select(0);
  document.querySelector('footer span').textContent = mode === 'setup' ? 'Illustrative Android prompts. The bubble and default assistant are separate choices.' : 'Drag or tap Apollo. Scroll the guide. Voice, capture and replies are simulated on this device.';
}
preview.querySelector('button').onclick = () => preview.close();
document.querySelectorAll('nav button').forEach(button => button.onclick = () => show(button.dataset.mode));
document.querySelector('#reset').onclick = () => show(mode);
show('chat');
