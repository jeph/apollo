const main = document.querySelector('main');
const footer = document.querySelector('footer');

// The same call everywhere. The transcript has no question marks, as in real calls.
const words = {
  hello: 'Hey, how’s it going',
  welcome: 'Doing well. What can I do for you?',
  find: 'Find a table for two near Portas do Sol tonight',
  found: 'Canto da Vila has a table for two at 8:15 PM. It’s four minutes on foot from the tram stop.',
  far: 'Is it far from the stop',
  near: 'No, four minutes on foot.',
  book: 'Book it',
  sure: 'Canto da Vila at 8:15 for two, shall I?',
  yes: 'Yes, please',
  booked: 'Booked for 8:15 PM. It’s in your calendar.',
};

const asked = text => `<p class="me">${text}</p>`;
const chatted = text => `<p class="me aside-talk">${text}</p>`;
const spoke = text => `<p class="voice">${icon('wave')}${text}</p>`;
const hermes = text => `<p>${text}</p>`;
const worked = steps => `<div class="act">${icon('done')}<span>Done · ${steps} steps</span>${icon('down')}</div>`;
const line = (isUser, text) => `<li><b>${isUser ? 'You' : 'Voice'}</b>${text}</li>`;
const folded = (label, lines, isOpen) => `<div class="talked"><button class="fold" aria-expanded="${isOpen}">${icon('wave')}<span>${label}</span>${icon('down')}</button><ol>${lines.map(([isUser, text]) => line(isUser, text)).join('')}</ol></div>`;
const call = `<button class="call"><i>${icon('wave')}</i><span>Live call<small>1 min 40 s</small></span>${icon('right')}</button>`;

const requests = (first, second) => [first, worked(4), hermes(words.found), second, worked(2), hermes(words.booked)].join('');
const today = requests(asked(`${words.hello}. ${words.find}`), asked(`${words.far}. ${words.book}. ${words.yes}`));
const inline = requests(
  chatted(words.hello) + spoke(words.welcome) + asked(words.find),
  chatted(words.far) + spoke(words.near) + asked(words.book) + spoke(words.sure) + asked(words.yes),
);
const foldable = isOpen => requests(
  folded('You talked for 8 s', [[true, words.hello], [false, words.welcome]], isOpen) + asked(words.find),
  folded('You talked for 25 s', [[true, words.far], [false, words.near], [true, words.book], [false, words.sure]], isOpen) + asked(`${words.book}. ${words.yes}`),
);
const carded = call + requests(asked(words.find), asked(`${words.book}. ${words.yes}`));
const everything = [
  asked(words.hello), spoke(words.welcome), asked(words.find), spoke('On it.'), spoke(words.found),
  asked(words.far), spoke(words.near), asked(words.book), spoke(words.sure), asked(words.yes), spoke('I’m booking it.'), spoke(words.booked),
].join('');
const whole = `<div class="scrim"></div><div class="whole"><div class="top"><b>Live call<small>Today, 8:40 PM · 1 min 40 s</small></b><button class="round" aria-label="Close">${icon('close')}</button></div><div class="thread">${everything}</div></div>`;

const chat = (thread, over = '') => `<div class="bar"><span class="rb">${icon('menu')}</span><div class="bar-mid"><div class="bar-title">Dinner in Alfama</div></div><span class="rb">${icon('compose')}</span></div><div class="thread"><div class="day">Today</div>${thread}</div><div class="composer"><div class="field"><span class="ph">Ask a follow-up</span><span class="send">${icon('mic')}</span></div></div>${over}`;
const phone = (theme, thread, over) => `<div class="device"><div class="screen" data-theme="${theme}">${status}${chat(thread, over)}<div class="home"></div></div></div>`;

const pick = '<em class="pick">Recommended</em>';
const versions = {
  today: ['', 'Today', 'Only your words, run together. “Yes, please” has lost its question', today],
  inline: ['A', `As it was said ${pick}`, 'The voice’s lines are quieter than Hermes’s. Pale bubbles are what the voice answered itself, the others went to Hermes', inline],
  folded: ['B', 'Folded', 'One line before each request, like Hermes’s steps. Tap it to read', foldable(false)],
  card: ['C', 'On a card', 'The chat has only requests and answers. A tap on the card opens the whole call', carded],
};
const section = (theme, [mark, name, detail, thread, over]) => `<section><h2>${mark ? `<span>${mark}</span>` : ''}${name}</h2>${phone(theme, thread, over)}<p>${detail}</p></section>`;
const all = theme => Object.values(versions).map(version => section(theme, version)).join('');

const modes = {
  compare: ['The same call four times. “On it” and Hermes’s answers read out loud aren’t repeated in the chat.', () => all('light')],
  opened: ['', () => section('light', ['B', 'Folded', 'Both lines tapped open', foldable(true)]) + section('light', ['C', 'On a card', 'The card tapped: every word of the call', carded, whole])],
  dark: ['', () => all('dark')],
};

function show() {
  const mode = location.hash.slice(1) in modes ? location.hash.slice(1) : 'compare';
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
main.onclick = event => {
  const fold = event.target.closest('.fold');
  if (fold) fold.setAttribute('aria-expanded', fold.getAttribute('aria-expanded') !== 'true');
  const card = event.target.closest('.call');
  if (card) card.closest('.screen').querySelector('.home').insertAdjacentHTML('beforebegin', whole);
  if (event.target.closest('[aria-label=Close]')) event.target.closest('.screen').querySelectorAll('.scrim, .whole').forEach(part => part.remove());
};
window.onhashchange = show;
show();
