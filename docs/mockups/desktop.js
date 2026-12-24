const desktop = document.querySelector('#desktop');
const scene = document.querySelector('#scene');
const mode = document.querySelector('#mode');
const size = document.querySelector('#size');
const search = desktop.querySelector('input');
const stream = desktop.querySelector('.stream');
const modal = desktop.querySelector('.modal');
const sidebar = document.querySelector('#sidebar');
const closeSidebar = document.querySelector('#close-sidebar');
const titles = { lisbon: 'Lisbon in March', inbox: 'Inbox', dinner: 'Dinner on Saturday', backup: 'Backup check', new: 'New conversation', pair: 'Pair with Hermes', settings: 'Settings' };
const samples = {
  running: ['Running plan for spring', 'When should I start adding distance?', 'Week 3 adds a long run on Sunday. Keep Saturday free and run at a pace where you can still hold a conversation.'],
  gift: ['Gift ideas for Mom', 'Will the bowls be here by her birthday?', 'The ceramic set ships in time. Order by Tuesday for delivery on Friday.'],
  lease: ['Lease renewal questions', 'How much notice do I need to give?', 'The notice period is 60 days. For a lease ending March 31, send your decision by January 30.'],
  garden: ['Sprinkler schedule', 'Water the vegetable patch before sunrise.', 'Zone 3 now runs at 6 AM on Monday, Wednesday and Friday.'],
  order: ['Muji delivery', 'Your Muji order was left at the front door.'],
  digest: ['Morning digest', 'Dentist at 2:30. Leave by 2:05. Your Muji order arrives before noon. Rain after six. Take an umbrella.'],
};
let compact;
let returnFocus;

function showSidebar(open) {
  desktop.classList.toggle('closed', !open);
  sidebar.setAttribute('aria-expanded', open);
  desktop.querySelector('.pane').inert = open && compact;
  desktop.querySelector('aside').inert = !open;
}

new ResizeObserver(([entry]) => {
  const narrow = entry.contentRect.width < 800;
  if (compact === narrow) return;
  compact = narrow;
  closeSidebar.setAttribute('aria-label', compact ? 'Close conversations' : 'Collapse sidebar');
  closeSidebar.querySelector('use').setAttribute('href', compact ? '#close' : '#collapse');
  showSidebar(!compact);
}).observe(desktop);

function setPlatform(os) {
  desktop.dataset.os = os;
  const key = os === 'mac' ? '⌘' : 'Ctrl+';
  document.querySelectorAll('button[data-os]').forEach(button => button.setAttribute('aria-pressed', button.dataset.os === os));
  desktop.querySelector('.lookup kbd').textContent = `${key}L`;
  desktop.querySelector('.code-entry kbd').textContent = `${key}V`;
  desktop.querySelector('[data-page=new]').title = `New conversation (${key}T)`;
}

function setMode(theme) {
  mode.value = theme;
  desktop.dataset.theme = theme;
  modal.querySelectorAll('[data-mode]').forEach(button => button.setAttribute('aria-pressed', button.dataset.mode === theme));
}

function updateSearch() {
  const query = search.value.trim().toLowerCase();
  for (const group of desktop.querySelectorAll('.history section')) {
    for (const row of group.querySelectorAll('button')) {
      row.hidden = !row.querySelector('b').textContent.toLowerCase().includes(query);
    }
    group.hidden = !group.querySelector('button:not([hidden])');
  }
  document.querySelector('#empty').hidden = !!desktop.querySelector('.history section:not([hidden])');
}

function openDialog(title, content) {
  returnFocus = document.activeElement;
  modal.querySelector('h2').textContent = title;
  modal.querySelector('.contents').replaceChildren(content);
  modal.hidden = false;
  desktop.querySelector('.caption').inert = desktop.querySelector('.workspace').inert = true;
  modal.querySelector('button').focus({ preventScroll: true });
}

function closeDialog() {
  if (modal.hidden) return;
  modal.hidden = true;
  desktop.querySelector('.caption').inert = desktop.querySelector('.workspace').inert = false;
  scene.value = desktop.dataset.page;
  returnFocus.focus({ preventScroll: true });
}

function paragraph(text, style = '') {
  const element = document.createElement('p');
  element.className = style;
  element.textContent = text;
  stream.append(element);
}

function navigate(page) {
  closeDialog();
  if (page === 'settings') {
    if (['pair', 'offline'].includes(desktop.dataset.page)) navigate('lisbon');
    openDialog('Settings', document.querySelector('#settings').content.cloneNode(true));
    setMode(mode.value);
    scene.value = page;
    return;
  }
  if (compact) showSidebar(false);
  search.value = '';
  updateSearch();
  scene.querySelector('[data-sample]')?.remove();
  const offline = page === 'offline';
  const thread = offline ? 'running' : page;
  const sample = samples[thread];
  desktop.dataset.page = page;
  desktop.querySelector('h1').textContent = titles[thread] ?? sample[0];
  if (sample && !offline) {
    const option = new Option(sample[0], page);
    option.dataset.sample = '';
    scene.add(option);
  }
  scene.value = page;
  desktop.querySelector('footer i').classList.toggle('off', offline);
  document.querySelector('#status').textContent = offline ? 'Offline' : 'Online';
  for (const row of desktop.querySelectorAll('aside [data-page]')) {
    if (row.dataset.page === thread) row.setAttribute('aria-current', 'page');
    else row.removeAttribute('aria-current');
  }
  if (page === 'pair') return;
  stream.replaceChildren();
  if (page !== 'new') {
    const date = { garden: 'Sunday', lease: 'Monday', running: 'Yesterday', gift: 'Yesterday' };
    paragraph(date[thread] ?? 'Today', 'dateline');
  }
  if (sample) {
    if (sample.length === 3) paragraph(sample[1], 'mine');
    paragraph(sample.at(-1));
    if (offline) {
      paragraph('Today', 'dateline');
      paragraph('Can we move the long run to Saturday this week?', 'mine');
      paragraph('Waiting to send', 'queued');
    }
  } else {
    stream.append(document.getElementById(page).content.cloneNode(true));
  }
  desktop.querySelector('.dock').hidden = ['inbox', 'dinner', 'backup'].includes(page);
  const entry = desktop.querySelector('.dock .entry');
  entry.classList.toggle('filled', page === 'lisbon');
  entry.querySelector('span').textContent = page === 'lisbon' ? 'Make a matching one for Porto' : page === 'new' ? 'Ask anything' : 'Ask a follow-up';
  const scroller = stream.parentElement;
  scroller.scrollTop = ['dinner', 'backup'].includes(page) ? scroller.scrollHeight : 0;
}

scene.onchange = () => navigate(scene.value);
mode.onchange = () => setMode(mode.value);
size.onchange = () => desktop.dataset.size = size.value;
search.oninput = updateSearch;
sidebar.onclick = () => showSidebar(true);
closeSidebar.onclick = () => showSidebar(false);
modal.querySelector('button').onclick = closeDialog;
document.addEventListener('click', event => {
  const button = event.target.closest('button');
  if (button?.dataset.page) navigate(button.dataset.page);
  if (button?.dataset.os) setPlatform(button.dataset.os);
  if (button?.dataset.mode) setMode(button.dataset.mode);
  if (button?.classList.contains('postcard')) openDialog('Lisboa', button.querySelector('img').cloneNode());
  if (event.target === modal) closeDialog();
  if (compact && event.target === desktop.querySelector('.workspace')) showSidebar(false);
});
document.addEventListener('keydown', event => {
  if (event.key === 'Escape') {
    if (!modal.hidden) closeDialog();
    else if (search.value) { search.value = ''; updateSearch(); }
    else if (compact) showSidebar(false);
    else search.blur();
  }
  if (!modal.hidden || desktop.dataset.page === 'pair' || !(event.metaKey || event.ctrlKey)) return;
  switch (event.key.toLowerCase()) {
    case 'l': event.preventDefault(); showSidebar(true); search.select(); break;
    case 'k': event.preventDefault(); showSidebar(sidebar.getAttribute('aria-expanded') !== 'true'); break;
    case 't': event.preventDefault(); navigate('new'); break;
    case ',': event.preventDefault(); navigate('settings'); break;
  }
});

const options = new URLSearchParams(location.search);
setPlatform(options.get('os') === 'win' ? 'win' : 'mac');
setMode(options.get('theme') === 'light' ? 'light' : 'dark');
size.value = options.get('size') === 'compact' ? 'compact' : 'full';
size.onchange();
const initial = options.get('scene');
navigate('lisbon');
if (initial && [...scene.options].some(option => option.value === initial)) navigate(initial);
