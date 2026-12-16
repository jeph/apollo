const main = document.querySelector('main');
const preview = document.querySelector('dialog');
const logo = '<img class="logo" src="../../app/assets/branding/apollo_dark.png" alt="Apollo">';
const icon = name => `<svg class="ic" aria-hidden="true"><use href="#${name}"/></svg>`;
const control = (name, action, label) => `<button class="round" data-action="${action}" aria-label="${label}" title="${label}">${icon(name)}</button>`;
const statusBar = `<div class="status">8:42<svg viewBox="0 0 52 14" fill="currentColor"><path d="M0 4Q8-2 16 4L8 13ZM18 13 30 1v12ZM37 2h12v10H37zm13 3h2v4h-2z"/></svg></div>`;
const guides = [
  ['Riding Tram 28', 'Board at Graça and ride downhill through Alfama. Get off at Portas do Sol for a view of the river and the red rooftops below.', 'For the best light, take an early tram and walk down to the old cathedral.'],
  ['A walk through Alfama', 'From Portas do Sol, follow the tram tracks downhill to Sé Cathedral. Allow ten minutes for the walk along the cobbled streets.', 'Continue to the waterfront for coffee on the square.'],
];
const questions = [
  ['Which stop has the river view?', 'Get off at <b>Portas do Sol</b>. The guide says you can see the river over Alfama’s red rooftops from there.'],
  ['Where do I get on?', 'Board at <b>Graça</b> and take Tram 28 downhill toward Alfama.'],
  ['How far is the cathedral from there?', 'The second guide puts <b>Sé Cathedral</b> about a ten-minute walk downhill from Portas do Sol.'],
  ['How do I ask for two tickets in Portuguese?', 'Say <b>“Dois bilhetes, por favor.”</b> That’s “Two tickets, please.”'],
  ['And for a return ticket?', 'Ask for <b>“Um bilhete de ida e volta, por favor.”</b> That’s one round-trip ticket.'],
];
const scenarios = {
  screen: ['Call up Apollo', 'Review before sending', 'Keep chatting'],
  chat: ['Start without a screen', 'Ask a follow-up', 'Open the same chat in Apollo'],
  resume: ['Come back on another page', 'Add a new screenshot', 'See both in one chat'],
  setup: ['Apollo settings', 'Android asks permission', 'When a screen is unavailable'],
};
let mode;

function article(page) {
  const [title, intro, detail] = guides[page];
  return `<article data-guide="${page}">${statusBar}<div class="address">${icon('back')}<span>fieldnotes.travel</span>${icon('more')}</div>
    <div class="mast">Fieldnotes</div><div class="travel"><img src="lisboa.svg" alt="Illustrated Lisbon at sunset"></div>
    <div class="story-body"><small>LISBON &nbsp; / &nbsp; CITY GUIDE &nbsp; 0${page + 1}</small><h3>${title}</h3><p>${intro}</p><p>${detail}</p></div></article>`;
}

function attachment(page, sent) {
  return `<div class="snapshot"><button class="inspect" data-action="preview" data-page="${page}">
    <span class="mini" aria-hidden="true">${article(page)}</span><span><b>Screenshot</b><small>${sent ? guides[page][0] : 'Preview before sending'}</small></span></button>
    ${sent ? '' : control('close', 'remove', 'Remove screenshot')}</div>`;
}

function turn({answer, image}) {
  return `<div class="exchange"><div class="me">${image == null ? '' : attachment(image, true)}<p></p></div>
    <div class="speaker"><i class="dot"></i>Hermes</div><div class="reply">${answer}</div></div>`;
}

function example(index) {
  const [text, answer] = questions[index];
  return { text, answer, image: index === 0 ? 0 : index === 2 ? 1 : null };
}

function chat(indexes) {
  return { title: indexes[0] === 3 ? 'Portuguese phrases' : 'Tram 28', turns: indexes.map(example) };
}

function nextPrompt(state) {
  if (state.attached) return state.page === 1 ? 2 : 0;
  if (state.active?.turns.some(t => t.text === questions[0][0]) && state.active.turns.length === 1) return 1;
  return state.active?.turns.at(-1).text === questions[3][0] ? 4 : 3;
}

function setup(stage) {
  if (stage === 'permission') return `<div class="android">${logo}<h3>Use Apollo as your default digital assistant?</h3>
    <p>Your assistant can receive information about the app on your screen when you call it.</p>
    <button data-action="grant">Set as default</button><button data-action="settings">Cancel</button></div>`;
  if (stage === 'granted') return `<div class="intro"><div class="paired-disc">${icon('check')}</div><h3>Apollo is your assistant</h3>
    <p>Use your phone’s assistant shortcut over another app to start a chat.</p><button class="btn primary" data-action="invoke">Try the shortcut</button></div>`;
  return `<div class="intro"><div class="settings-label">Settings</div><div class="emblem">${logo}</div><h3>Default assistant</h3>
    <p>Open Apollo over another app with your phone’s assistant shortcut.</p>
    <ul class="rows"><li class="tall">${icon('talk')}<div>Chat with Hermes<small>Start fresh or pick a conversation.</small></div></li>
    <li class="tall">${icon('screen')}<div>Ask about your screen<small>When Android provides a screenshot, you choose whether to send it.</small></div></li></ul>
    <button class="btn primary" data-action="permission">Set as default assistant</button></div>`;
}

function sheet(state) {
  const { active, recent, blocked, full, attached, page, draft } = state;
  const title = active?.title ?? 'New chat';
  const last = active?.turns.at(-1);
  const follow = last && [0, 3].find(i => last.text === questions[i][0]);
  const canAttach = !full && !blocked && !attached && !state.shared;
  return `<div class="assist ${full ? 'full' : ''}">
    ${full ? statusBar : '<div class="grip"></div>'}
    <div class="head">${full ? control('back', 'collapse', 'Return to assistant') : logo}
      <button class="choose" data-action="choose">${title}${icon('down')}</button>
      ${control('close', 'dismiss', 'Dismiss')}</div>
    ${state.picker ? `<div class="picker"><button data-action="fresh">${icon('talk')}New chat</button>${state.history.map((chat, index) => `<button data-action="resume" data-index="${index}">${icon('history')}${chat.title}</button>`).join('')}</div>` : ''}
    ${active ? `<div class="messages" aria-live="polite">${active.turns.map(turn).join('')}</div>` : ''}
    ${!active && recent ? `<button class="resume" data-action="resume">${icon('history')}Resume · ${recent.title}</button>` : ''}
    ${blocked && !active ? `<div class="blocked">${icon('lock')}<div><b>Screen unavailable</b><small>Android didn’t share a screenshot. You can still chat with Hermes.</small></div></div>` : ''}
    ${canAttach ? `<button class="attach" data-action="attach">${icon('screen')}${page ? 'Attach this screen' : 'Ask about this screen'}</button>` : ''}
    ${attached ? attachment(page, false) : ''}
    ${follow !== undefined && !draft && !attached ? `<button class="suggest" data-action="suggest">${questions[follow + 1][0]}</button>` : ''}
    <form class="input"><textarea aria-label="Message Hermes" placeholder="${active ? 'Ask a follow-up' : 'Message Hermes'}" rows="1"></textarea>
      <button class="round submit" type="submit"></button></form>
    ${active && !full ? `<button class="open" data-action="expand">Open in Apollo ${icon('expand')}</button>` : ''}
  </div>`;
}

function draw(device, state) {
  const { stage, page, full } = state;
  const content = device.querySelector('.screen');
  if (stage === 'closed') {
    content.innerHTML = `${article(page)}<div class="demo"><button data-action="page">${page ? 'Previous guide' : 'Next guide'}</button><button data-action="invoke" aria-label="Call Apollo">${logo}Call Apollo</button></div>`;
    return;
  }
  if (stage !== 'ask') {
    content.innerHTML = `${statusBar}${setup(stage)}<div class="home"></div>`;
    return;
  }
  content.innerHTML = `${full ? '' : article(page) + '<button class="shade" data-action="dismiss" aria-label="Return to page"></button>'}${sheet(state)}<div class="home"></div>`;
  const messages = content.querySelector('.messages');
  if (messages) {
    messages.querySelectorAll('.me > p').forEach((p, i) => p.textContent = state.active.turns[i].text);
    messages.scrollTop = messages.scrollHeight;
  }
  const field = content.querySelector('textarea');
  const submit = content.querySelector('.submit');
  field.value = state.draft;
  function update() {
    state.draft = field.value;
    field.style.height = 'auto';
    field.style.height = `${field.scrollHeight}px`;
    const send = !!state.draft.trim();
    submit.innerHTML = icon(send ? 'up' : 'mic');
    submit.setAttribute('aria-label', send ? 'Send' : 'Try sample dictation');
  }
  field.oninput = update;
  field.onkeydown = event => {
    if (event.key === 'Enter' && !event.shiftKey && !event.isComposing) {
      event.preventDefault();
      if (field.value.trim()) field.form.requestSubmit();
    }
  };
  field.form.onsubmit = event => {
    event.preventDefault();
    const text = state.draft.trim();
    if (!text) {
      state.draft = questions[nextPrompt(state)][0];
    } else {
      const index = questions.findIndex(([q]) => q === text);
      const needsImage = index === 0 || index === 2;
      const answer = index < 0 ? 'This is a local demo. Tap the mic to try a sample question.' :
        needsImage && !state.attached ? 'I don’t have that screen. Attach the screenshot or tell me what it says.' : questions[index][1];
      state.active ??= { title: state.attached ? 'Tram 28' : index === 3 ? 'Portuguese phrases' : 'Assistant chat', turns: [] };
      state.active.turns.push({ text, answer, image: state.attached ? page : null });
      state.recent = state.active;
      state.history = [state.active, ...state.history.filter(chat => chat !== state.active)];
      state.shared ||= state.attached;
      state.attached = false;
      state.draft = '';
    }
    draw(device, state);
  };
  update();
}

function mount(device, state) {
  device.onclick = event => {
    const button = event.target.closest('[data-action]');
    if (!button) return;
    const action = button.dataset.action;
    if (action === 'preview') {
      preview.querySelector('div').innerHTML = article(Number(button.dataset.page));
      preview.showModal();
      return;
    }
    if (action === 'choose') state.picker = !state.picker;
    else state.picker = false;
    switch (action) {
      case 'permission': case 'settings': state.stage = action; break;
      case 'grant': state.stage = 'granted'; break;
      case 'page': state.page = 1 - state.page; break;
      case 'dismiss': case 'invoke':
        state = { stage: action === 'dismiss' ? 'closed' : 'ask', page: state.page, history: state.history, recent: state.recent, blocked: state.blocked, draft: '' };
        break;
      case 'fresh': case 'resume':
        if (state.draft.trim() && !window.confirm('Discard the unsent draft and switch chats?')) return;
        state.active = action === 'resume' ? state.history[button.dataset.index ?? 0] : null;
        state.attached = false;
        state.draft = '';
        break;
      case 'expand': case 'collapse': state.full = action === 'expand'; break;
      case 'attach':
        state.attached = true;
        state.draft ||= questions[nextPrompt(state)][0];
        break;
      case 'remove': state.attached = false; break;
      case 'suggest': state.draft = questions[nextPrompt(state)][0]; break;
    }
    draw(device, state);
  };
  draw(device, state);
}

function show(scenario) {
  mode = scenario;
  document.querySelectorAll('nav button').forEach(b => b.setAttribute('aria-pressed', b.dataset.mode === mode));
  const states = {
    screen: [{}, { attached: true, draft: questions[0][0] }, { active: chat([0]), shared: true }],
    chat: [{ draft: questions[3][0] }, { active: chat([3]) }, { active: chat([3, 4]), full: true }],
    resume: [{ recent: chat([0]) }, { active: chat([0]), attached: true, draft: questions[2][0] }, { active: chat([0, 2]), full: true, shared: true }],
    setup: [{ stage: 'settings' }, { stage: 'permission' }, { blocked: true }],
  }[mode];
  main.innerHTML = scenarios[mode].map((title, i) => `<section><h2><span>0${i + 1}</span>${title}</h2><div class="device"><div class="screen"></div></div></section>`).join('');
  main.querySelectorAll('.device').forEach((device, i) => {
    const recent = states[i].recent ?? states[i].active;
    mount(device, {
      stage: 'ask', page: mode === 'resume' ? 1 : 0, draft: '', recent,
      history: recent ? [recent] : [], ...states[i],
    });
  });
  document.querySelector('footer span').textContent = mode === 'setup' ? 'Illustrative Android prompt. The shortcut, wording and available screen data vary by device.' : 'Try any phone. Attach a screen or tap the mic to fill a sample draft. All interactions are simulated locally.';
}
preview.querySelector('button').onclick = () => preview.close();
document.querySelectorAll('nav button').forEach(button => button.onclick = () => show(button.dataset.mode));
document.querySelector('#reset').onclick = () => show(mode);
show('screen');
