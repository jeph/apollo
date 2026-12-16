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

for (const row of ['QWERTYUIOP', 'ASDFGHJKL', '⇧ZXCVBNM⌫', ['?123', ',', 'space', '.', '↵']]) {
  const keys = Array.from(row, key => `<span>${key}</span>`);
  document.querySelector('.keys').insertAdjacentHTML('beforeend', `<div>${keys.join('')}</div>`);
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
  source.querySelector('strong').textContent = kind === 'text' ? 'Text selection' : 'Share sheet';
  const [label, content] = origins[kind];
  for (const origin of document.querySelectorAll('.origin')) {
    origin.innerHTML = `<div class="sb"></div><div class="appbar">${icon('back')}<span>${label}</span>${icon('share')}${icon('more')}</div>${content}`;
  }
  document.querySelector('#bubble .toolbar')?.remove();
  for (const bar of document.querySelectorAll('.sb')) {
    bar.innerHTML = `<span>7:26</span><svg viewBox="0 0 46 12"><path d="M1 12 16 0v12zM24 0h20v12H24zM44 3h2v6h-2z"/></svg>`;
  }
  source.querySelector('.summary').innerHTML = card();
  resetDraft();
}

function resetDraft() {
  document.body.classList.remove('sent');
  attached = true;
  for (const composer of document.querySelectorAll('.composer')) {
    composer.innerHTML = `<div class="attachment"><button class="inspect" aria-label="Preview ${items[kind].title}">${card()}</button>
      <button class="remove" aria-label="Remove attachment">${icon('close')}</button></div>
      <div class="field">${icon('plus')}<textarea aria-label="Message to Hermes" rows="1" placeholder="${promptHint()}"></textarea>
      <button class="send" aria-label="Simulate send">${icon('up')}</button></div>`;
  }
  footer.textContent = 'One draft, two possible destinations. Tap the attachment to preview it, or type a question. Sending is simulated.';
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
    input.nextElementSibling.disabled = !attached && !value.trim();
  }
}

function send() {
  const message = document.querySelector('textarea').value.trim();
  document.body.classList.add('sent');
  for (const composer of document.querySelectorAll('.composer')) {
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
  if (button.matches('#reset, .again')) resetDraft();
  if (button.matches('.inspect')) preview();
  if (button.matches('.handoff')) {
    resetDraft();
    document.querySelector('#chat textarea').focus({ preventScroll: true });
    document.querySelector('#chat').scrollIntoView({ block: 'nearest' });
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
