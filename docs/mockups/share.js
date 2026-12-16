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
  chat.querySelector('h2').innerHTML = '<span>03</span>Next time you open Apollo';
} else {
  state.addEventListener('change', showRoute);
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
  const floating = state.value === 'visible';
  chat.classList.toggle('destination', !floating);
  bubble.classList.toggle('destination', floating);
  document.querySelector('aside span').textContent = floating
    ? 'A new draft opens over the current app.'
    : 'A new draft opens in the Apollo app.';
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
  document.body.classList.remove('sent', 'saved', 'cancelled', 'sharing-text');
  source.querySelector('strong').textContent = kind === 'text' ? 'Text selection' : 'Share sheet';
  if (ios) {
    extension.querySelector('.save').disabled = false;
    extension.querySelector('h2').innerHTML = '<span>02</span>Save a draft';
  }
  attached = true;
  for (const composer of document.querySelectorAll('.composer')) {
    const inSheet = extension?.contains(composer);
    const sendButton = `<button class="send" aria-label="Simulate send">${icon('up')}</button>`;
    composer.innerHTML = `<div class="attachment"><button class="inspect" aria-label="Preview ${items[kind].title}">${card()}</button>
      <button class="remove" aria-label="Remove attachment">${icon('close')}</button></div>
      <div class="field">${inSheet ? '' : icon('plus')}<textarea aria-label="${inSheet ? 'Optional question' : 'Message to Hermes'}" rows="1" placeholder="${promptHint()}"></textarea>
      ${inSheet ? '' : sendButton}</div>`;
  }
  footer.textContent = ios
    ? 'Save draft returns you to the original app. Only Send in Apollo shares the item with Hermes. This is a simulation.'
    : 'Try a different Android state, then tap the share target. Both views show the same draft. Sending is simulated.';
}

function promptHint() {
  if (!attached) return 'Ask anything';
  if (kind === 'text') return 'Ask about this text';
  return `Ask about this ${kind === 'pdf' ? 'PDF' : kind}`;
}

function updateDraft(value) {
  for (const input of inputs()) {
    if (input.value !== value) input.value = value;
    input.style.height = 'auto';
    input.style.height = `${input.scrollHeight}px`;
    input.placeholder = promptHint();
    const action = input.closest('.composer').querySelector('.send') ?? extension.querySelector('.save');
    action.disabled = !attached && !value.trim();
  }
}

function closeSheet(saved) {
  document.body.classList.add(saved ? 'saved' : 'cancelled');
  extension.querySelector('h2').innerHTML = `<span>02</span>${saved ? 'Draft saved' : 'Cancelled'}`;
  extension.querySelector('.composer').replaceChildren();
  if (saved) {
    footer.textContent = 'Back in the original app. The last screen shows the saved draft when you open Apollo yourself.';
    chat.scrollIntoView({ block: 'nearest' });
  } else {
    chat.querySelector('.composer').innerHTML = `<button class="again">${icon('restart')} Try again</button>`;
    footer.textContent = 'Cancelled. No draft was saved.';
  }
}

function send() {
  const message = chat.querySelector('textarea').value.trim();
  if (ios && !document.body.classList.contains('saved')) closeSheet(true);
  document.body.classList.add('sent');
  for (const composer of document.querySelectorAll('#chat .composer, #bubble .composer')) {
    composer.innerHTML = `<div class="me">${attached ? `<button class="inspect">${card()}</button>` : ''}<p></p></div>
      <button class="again">${icon('restart')} Try again</button>`;
    composer.querySelector('p').textContent = message;
  }
  footer.textContent = 'Simulated send. Nothing left this page.';
}

function preview() {
  const item = items[kind];
  document.querySelector('#preview-name').textContent = item.title;
  const content = document.querySelector('#preview');
  if (item.preview) content.textContent = item.preview;
  else content.innerHTML = kind === 'photo' ? artwork : itinerary;
  dialog.showModal();
}

document.addEventListener('input', event => {
  if (event.target.matches('textarea')) updateDraft(event.target.value);
});
document.addEventListener('click', event => {
  const button = event.target.closest('button');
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
  if (button.matches('.inspect')) preview();
  if (button.matches('.handoff')) {
    resetDraft();
    focusDraft(ios ? extension : document.querySelector('.destination'));
  }
  if (button.matches('.remove')) {
    attached = false;
    document.querySelectorAll('.attachment').forEach(card => card.remove());
    updateDraft(document.querySelector('textarea').value);
    footer.textContent = 'Attachment removed. Tap Reset to restore the draft.';
  }
  if (button.matches('.send')) send();
});
window.addEventListener('hashchange', showItem);
showItem();
