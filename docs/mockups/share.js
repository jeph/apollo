const quote = 'Board Tram 28 at Campo de Ourique to avoid the crowds at Martim Moniz.';
const items = {
  link: { title: 'A day on Tram 28', detail: 'fieldnotes.travel/lisbon/tram-28', preview: 'https://fieldnotes.travel/lisbon/tram-28' },
  photo: { title: 'Lisboa.jpg', detail: 'Photo · 2.4 MB' },
  pdf: { title: 'Lisbon itinerary.pdf', detail: 'PDF · 384 KB' },
  text: { title: 'Selected text', detail: quote, preview: quote },
};
const icon = name => `<svg class="ic" aria-hidden="true"><use href="#${name}"/></svg>`;
const artwork = '<img class="tram" src="lisboa.svg" alt="Tram 28 above Lisbon at sunset">';
const itinerary = `<article class="paper"><small>PORTUGAL &nbsp; / &nbsp; MARCH 2027</small><h3>Lisbon itinerary</h3>${artwork}
  <h4>Day 1 &nbsp;·&nbsp; Alfama</h4><p>09:00 &nbsp; Tram 28 to Sé<br>11:00 &nbsp; Miradouro de Santa Luzia<br>13:00 &nbsp; Lunch by the river</p>
  <h4>Day 2 &nbsp;·&nbsp; Belém</h4><p>10:00 &nbsp; Jerónimos Monastery<br>12:30 &nbsp; Pastéis de Belém</p></article>`;
const article = `<article class="article"><div class="masthead">Fieldnotes</div>${artwork}
  <small>LISBON &nbsp; / &nbsp; CITY GUIDE</small><h3>A day on Tram 28</h3>
  <p>Take the slow route through Lisbon’s oldest streets, from the hills of Graça to the tiled façades of Alfama.</p>
  <div class="selection"><div class="toolbar">Copy <span>Share</span><button class="handoff">Ask Hermes</button>${icon('more')}</div><mark>${quote}</mark></div>
  <p>Get off at Sé and follow the sound of the bells down to the river.</p></article>`;
const origins = {
  link: ['fieldnotes.travel', article],
  text: ['fieldnotes.travel', article],
  photo: ['March 12, 2027', artwork],
  pdf: [items.pdf.title, itinerary],
};
const conversations = [
  { id: 'new', title: 'New chat' },
  { id: 'lisbon', title: 'Lisbon in March', time: '4:02 PM', question: 'What’s a good first stop in Lisbon?', reply: 'Start in Alfama. Take Tram 28 up the hill and walk back down to the river.', draft: 'Can we fit in Belém too?' },
  { id: 'dinner', title: 'Dinner on Saturday', time: '2:15 PM', question: 'Any tables for four on Saturday?', reply: 'Via Tessa has a table at 7:30. Want me to book it?' },
  { id: 'website', title: 'Website redesign', time: 'Yesterday', question: 'How should the gallery look?', reply: 'Try a wide cover image with two smaller photos underneath.', file: 'Cover.jpg' },
  { id: 'home', title: 'Home automation', time: 'Monday', question: 'Which lights are still on?', reply: 'Only the kitchen lights are on.' },
  { id: 'reading', title: 'Reading list', time: 'Sunday', question: 'What did I save last week?', reply: 'You saved two travel essays and a guide to street photography.' },
];
const [newChat, lisbon] = conversations;
const drafts = new Map();
let selected;
let caption;
let picker;
const source = document.querySelector('#source');
const dialog = document.querySelector('dialog');
const footer = document.querySelector('footer');
const inputs = () => document.querySelectorAll('.composer textarea');
let kind;
let attached;

const ios = new URLSearchParams(location.search).get('platform') === 'ios';
const platform = ios ? 'ios' : 'android';
const state = document.querySelector('#state');
const chat = document.querySelector('#chat');
const bubble = document.querySelector('#bubble');
const chooser = source.querySelector('.chooser');
document.body.dataset.platform = platform;
for (const button of document.querySelectorAll('button[data-platform]')) {
  button.setAttribute('aria-pressed', button.dataset.platform === platform);
}
if (ios) {
  chooser.replaceChildren(document.querySelector('#ios-share').content.cloneNode(true));
  bubble.remove();
  chat.before(document.querySelector('#ios-extension').content.cloneNode(true));
  chat.querySelector('h2').innerHTML = '<span>03</span>Apollo app';
} else {
  chat.querySelector('h2').innerHTML = '<span>02</span>Apollo app';
  state.addEventListener('change', () => {
    showRoute();
    resetDraft();
  });
  showRoute();
}
const extension = document.querySelector('#extension');
const bottomRow = ios ? ['123', 'space', 'return'] : ['?123', ',', 'space', '.', '↵'];
for (const row of ['QWERTYUIOP', 'ASDFGHJKL', '⇧ZXCVBNM⌫', bottomRow]) {
  const keys = Array.from(row, key => `<span>${key}</span>`);
  for (const keyboard of document.querySelectorAll('.keys')) {
    keyboard.insertAdjacentHTML('beforeend', `<div>${keys.join('')}</div>`);
  }
}

function showRoute() {
  const floating = state.value === 'visible' || state.value === 'expanded';
  chat.classList.toggle('destination', !floating);
  bubble.classList.toggle('destination', floating);
  document.querySelector('aside span').textContent = state.value === 'expanded'
    ? 'The open conversation is selected. You can still switch to New chat.'
    : `New chat opens ${floating ? 'in the bubble' : 'in the Apollo app'}.`;
}

function focusDraft(section) {
  section.querySelector('textarea').focus({ preventScroll: true });
  section.scrollIntoView({ block: 'nearest' });
}

function card() {
  const { title, detail } = items[kind];
  const thumbnail = kind === 'photo' || kind === 'link' ? artwork : icon(kind);
  return `<span class="thumb">${thumbnail}</span><span class="metadata"><b>${title}</b><span>${detail}</span></span>`;
}

function avatar(conversation) {
  const glyph = conversation === newChat ? icon('pen') : conversation.title[0];
  return `<span class="avatar" data-avatar="${conversation.id}">${glyph}</span>`;
}

function listChoices() {
  const query = picker.querySelector('input').value.trim().toLowerCase();
  const matches = conversations.slice(1).filter(c => c.title.toLowerCase().includes(query));
  function row(c) {
    const draft = drafts.get(c);
    const preview = (draft.edited ?? draft.text) || draft.file;
    return `<button class="conv" data-chat="${c.id}" aria-pressed="${c === selected}">
      ${avatar(c)}<span class="conv-main"><span class="conv-title">${c.title}</span>
      ${c === newChat ? '' : `<span class="conv-prev">${preview ? '<em>Draft</em> ' : ''}<span></span></span>`}</span>
      ${c === selected ? icon('tick') : `<time>${c.time ?? ''}</time>`}</button>`;
  }
  picker.querySelector('.choices').innerHTML = `${row(newChat)}<h4>${query ? 'Results' : 'Recent'}</h4>
    ${matches.map(row).join('') || '<p>No conversations found</p>'}`;
  for (const c of matches) {
    const draft = drafts.get(c);
    picker.querySelector(`[data-chat="${c.id}"] .conv-prev span`).textContent = (draft.edited ?? draft.text) || draft.file || c.reply;
  }
}

function closePicker() {
  if (!picker) return;
  const section = picker.closest('section');
  picker.close();
  picker.remove();
  picker = null;
  section.querySelector('.recipient')?.focus({ preventScroll: true });
}

function openPicker(section) {
  closePicker();
  picker = document.querySelector('#conversation-picker').content.firstElementChild.cloneNode(true);
  section.querySelector('.screen').append(picker);
  picker.querySelector('input').addEventListener('input', listChoices);
  listChoices();
  picker.show();
  picker.querySelector('input').focus({ preventScroll: true });
  picker.scrollIntoView({ block: 'nearest' });
}

function renderDestination() {
  const existing = selected !== newChat;
  document.body.classList.toggle('existing', existing);
  chat.querySelector('.bar-title')?.remove();
  if (existing) chat.querySelector('.bar').insertAdjacentHTML('beforeend', `<b class="bar-title">${selected.title}</b>`);
  for (const section of document.querySelectorAll('main section:not(#source)')) {
    const composer = section.querySelector('.composer');
    if (!composer.querySelector('textarea')) continue;
    section.querySelector('.history')?.remove();
    composer.querySelector('.recipient').innerHTML = `<span>To</span>${avatar(selected)}<b>${selected.title}</b>${icon('down')}`;
    if (section === extension) {
      section.querySelector('p').textContent = existing
        ? 'Apollo opens with this item ready in this conversation.'
        : 'Apollo opens with this item ready in a new chat.';
      continue;
    }
    if (existing) {
      composer.insertAdjacentHTML('beforebegin', `<div class="history"><div class="me">${selected.question}</div><p>${selected.reply}</p></div>`);
    }
    composer.querySelector('.prior')?.remove();
    if (drafts.get(selected).file) {
      composer.querySelector('.recipient').insertAdjacentHTML('afterend', `<div class="attachment prior"><button class="inspect" data-prior aria-label="Preview ${selected.file}"><span class="thumb">${artwork}</span><span class="metadata"><b>${selected.file}</b><span>Photo · 1.2 MB</span></span></button><button class="remove" aria-label="Remove ${selected.file}">${icon('close')}</button></div>`);
    }
  }
  bubble.querySelector('.bub.on').innerHTML = existing ? selected.title[0] : icon('pen');
  updateDraft();
}

function showItem() {
  const hash = location.hash.slice(1);
  kind = Object.hasOwn(items, hash) ? hash : 'link';
  document.body.dataset.kind = kind;
  for (const button of document.querySelectorAll('[data-item]')) {
    button.setAttribute('aria-pressed', button.dataset.item === kind);
  }
  const [label, content] = origins[kind];
  for (const origin of document.querySelectorAll('.origin')) {
    const bar = ios ? `${icon('chevron')}<span>${label}</span>${icon('export')}`
      : `${icon('back')}<span>${label}</span>${icon('share')}${icon('more')}`;
    origin.innerHTML = `<div class="sb"></div><div class="appbar">${bar}</div>${content}`;
  }
  document.querySelector('section:not(#source) .toolbar')?.remove();
  if (ios) {
    const toolbar = source.querySelector('.toolbar');
    if (toolbar) toolbar.innerHTML = 'Copy <span>Look Up</span><button class="share-text">Share…</button>';
    chooser.querySelector('.save-action').innerHTML = kind === 'link'
      ? `Add Bookmark ${icon('bookmark')}` : `Save to Files ${icon('folder')}`;
  }
  for (const bar of document.querySelectorAll('.sb')) {
    bar.innerHTML = `<span>7:26</span><svg viewBox="0 0 46 12"><path d="M1 12 16 0v12zM24 0h20v12H24zM44 3h2v6h-2z"/></svg>`;
  }
  source.querySelector('.summary').innerHTML = card();
  resetDraft();
}

function resetDraft() {
  closePicker();
  selected = state.value === 'expanded' ? lisbon : newChat;
  caption = '';
  for (const c of conversations) drafts.set(c, { text: c.draft ?? '', file: c.file });
  document.body.classList.remove('sent', 'saved', 'cancelled', 'sharing-text');
  source.querySelector('strong').textContent = kind === 'text' ? 'Text selection' : 'Share sheet';
  if (ios) {
    extension.querySelector('.save').disabled = false;
    extension.querySelector('h2').innerHTML = '<span>02</span>Continue in Apollo';
  }
  attached = true;
  for (const composer of document.querySelectorAll('.composer')) {
    const inSheet = extension?.contains(composer);
    const sendButton = `<button class="send" aria-label="Simulate send">${icon('up')}</button>`;
    composer.innerHTML = `<button class="recipient" aria-haspopup="dialog"></button>
      <div class="attachment shared"><button class="inspect" aria-label="Preview ${items[kind].title}">${card()}</button>
      <button class="remove" aria-label="Remove attachment">${icon('close')}</button></div>
      <div class="field">${inSheet ? '' : icon('plus')}<textarea aria-label="${inSheet ? 'Optional question' : 'Message to Hermes'}" rows="1" placeholder="${promptHint()}"></textarea>
      ${inSheet ? '' : sendButton}</div>`;
  }
  renderDestination();
  footer.textContent = ios
    ? 'Tap the destination chip to switch between a new chat and an existing conversation. Continue in Apollo opens the ready-to-send item. Sending is simulated.'
    : 'Tap the destination chip to switch where the item goes. Both screens preview the same draft. Sending is simulated.';
}

function promptHint() {
  if (!attached) return 'Ask anything';
  if (kind === 'text') return 'Ask about this text';
  return `Ask about this ${kind === 'pdf' ? 'PDF' : kind}`;
}

function updateDraft() {
  const draft = drafts.get(selected);
  for (const input of inputs()) {
    const inSheet = extension?.contains(input);
    const local = draft.edited ?? draft.text;
    const note = draft.included === caption ? '' : caption;
    const value = inSheet ? caption : [local, note].filter(Boolean).join('\n');
    if (input.value !== value) input.value = value;
    input.style.height = 'auto';
    input.style.height = `${input.scrollHeight}px`;
    input.placeholder = promptHint();
    const action = input.closest('.composer').querySelector('.send') ?? extension.querySelector('.save');
    action.disabled = !attached && !value.trim() && (inSheet || !draft.file);
  }
}

function closeSheet(saved) {
  document.body.classList.add(saved ? 'saved' : 'cancelled');
  extension.querySelector('h2').innerHTML = `<span>02</span>${saved ? 'Ready in Apollo' : 'Cancelled'}`;
  extension.querySelector('.composer').replaceChildren();
  if (saved) {
    footer.textContent = 'Apollo opens with this item ready to send. Sending is simulated.';
    chat.scrollIntoView({ block: 'nearest' });
  } else {
    chat.querySelector('.history')?.remove();
    chat.querySelector('.bar-title')?.remove();
    document.body.classList.remove('existing');
    chat.querySelector('.composer').innerHTML = `<button class="again">${icon('restart')} Try again</button>`;
    footer.textContent = 'Cancelled. Nothing was handed to Apollo.';
  }
}

function send() {
  const message = chat.querySelector('textarea').value.trim();
  const destination = selected === newChat ? 'a new chat' : selected.title;
  if (ios && !document.body.classList.contains('saved')) closeSheet(true);
  document.body.classList.add('sent');
  for (const composer of document.querySelectorAll('#chat .composer, #bubble .composer')) {
    const prior = composer.querySelector('.prior .inspect')?.outerHTML ?? '';
    composer.innerHTML = `<div class="me">${prior}${attached ? `<button class="inspect">${card()}</button>` : ''}<p></p></div>
      <button class="again">${icon('restart')} Try again</button>`;
    composer.querySelector('p').textContent = message;
  }
  footer.textContent = `Simulated send to ${destination}. Nothing left this page.`;
}

function preview(button) {
  const prior = button.hasAttribute('data-prior');
  const item = prior ? { title: selected.file } : items[kind];
  document.querySelector('#preview-name').textContent = item.title;
  const content = document.querySelector('#preview');
  if (item.preview) content.textContent = item.preview;
  else content.innerHTML = prior || kind === 'photo' ? artwork : itinerary;
  dialog.showModal();
}

document.addEventListener('input', event => {
  const input = event.target;
  if (!input.matches('textarea')) return;
  const draft = drafts.get(selected);
  if (extension?.contains(input) || !draft.text) {
    caption = input.value;
  } else {
    draft.edited = input.value;
    draft.included = caption;
  }
  updateDraft();
});
document.addEventListener('keydown', event => {
  if (event.key === 'Escape') closePicker();
});
document.addEventListener('click', event => {
  const button = event.target.closest('button');
  if (picker && !picker.contains(event.target)) closePicker();
  if (!button) return;
  if (button.dataset.item) location.hash = button.dataset.item;
  if (button.dataset.platform && button.dataset.platform !== platform) {
    location.href = `?platform=${button.dataset.platform}#${kind}`;
  }
  if (button.matches('.share-text')) {
    document.body.classList.add('sharing-text');
    source.querySelector('strong').textContent = 'Share sheet';
  }
  if (button.matches('.save, .cancel')) closeSheet(button.matches('.save'));
  if (button.matches('#reset, .again')) resetDraft();
  if (button.matches('.recipient')) openPicker(button.closest('section'));
  if (button.matches('.picker .rb')) closePicker();
  if (button.dataset.chat) {
    selected = conversations.find(c => c.id === button.dataset.chat);
    closePicker();
    renderDestination();
  }
  if (button.matches('.inspect')) preview(button);
  if (button.matches('.handoff')) {
    resetDraft();
    focusDraft(ios ? extension : document.querySelector('.destination'));
  }
  if (button.matches('.remove')) {
    if (button.closest('.prior')) {
      drafts.get(selected).file = null;
      document.querySelectorAll('.prior').forEach(card => card.remove());
    } else {
      attached = false;
      document.querySelectorAll('.shared').forEach(card => card.remove());
    }
    updateDraft();
    footer.textContent = 'Attachment removed. Tap Reset to restore the draft.';
  }
  if (button.matches('.send')) send();
});
window.addEventListener('hashchange', showItem);
const pickerTarget = new URLSearchParams(location.search).get('picker');
if (pickerTarget === 'bubble' && !ios) state.value = 'expanded';
showItem();
if (pickerTarget === 'extension' && ios) openPicker(extension);
if (pickerTarget === 'chat' && !ios) openPicker(chat);
if (pickerTarget === 'bubble' && !ios) openPicker(bubble);
