const main = document.querySelector('main');
const footer = document.querySelector('footer');
const smallCorner = [293, 566];

const chip = `<span class="chip">${icon('share')}</span>`;
const screen = (over, { theme = 'light', size = '', sharing = false } = {}) => `<div class="screen ${size}" data-theme="${theme}">${sharing ? status.replace('<svg', `${chip}<svg`) : status}<div class="under">${guide}</div>${over}<div class="home"></div></div>`;
const device = body => `<div class="device">${body}</div>`;

const chats = `<div class="row-up"><i class="ring"></i><canvas class="orb" data-mood="resting"></canvas><span style="background:#ffe6a8">🍲</span><span style="background:#b7ead8">🪴</span><span>${icon('notes')}</span></div>`;
const words = body => `<div class="sheet-up words">${body}</div>`;
const input = (text, buttons, typed = '') => `<div class="input">${round('plus', 'Add')}<span class="words ${typed || 'ghost'}">${text}</span>${buttons}</div>`;
const share = '<button class="round tonal" aria-label="Share screen"><svg class="ic" aria-hidden="true"><use href="#share"/></svg></button>';
const live = round('wave', 'Live', true);

const muted = `<span class="off">${icon('micoff')}</span>`;
const badge = `<span class="shared">${icon('share')}</span>`;
const frameMark = '<span class="frame"><i></i><i></i><i></i><i></i></span>';
const sign = '<span class="sign">Sharing</span>';
const quiet = (place, mark, extra = '') => ball('resting', place, `data-muted ${extra}`, muted + mark);

const beside = (place, name, text) => `<div class="beside one" style="${at(place)}">${icon(name)}${text}</div>`;
const list = place => `<ul class="beside list" style="${at(place)}">${[['share', 'Share screen'], ['micoff', 'Mute'], ['talk', 'Open chat'], ['close', 'Hang up']].map(([name, text]) => `<li>${icon(name)}${text}</li>`).join('')}</ul>`;

const prompt = `<div class="android"><div>${icon('share')}<h3>Share your screen with Apollo?</h3><span class="mode">Share one app${icon('down')}</span><p>When you’re sharing an app, anything shown or played in that app is visible to Apollo. So be careful with things like passwords, payment details, messages, photos, and audio and video.</p><nav><b>Cancel</b><b>Next</b></nav></div></div>`;

const point = (name, text) => `<li>${icon(name)}<span>${text}</span></li>`;
const voiceLine = point('wave', 'Your voice goes from this phone straight to OpenAI, on your ChatGPT plan.');
const shareLine = point('share', 'Share your screen or just one app, and OpenAI gets a picture whenever it changes.');
const hermesLines = point('done', 'Real work still goes to your own Hermes.') + point('screen', 'Ask about your screen and Hermes takes one picture of it.');
const answers = go => `<button class="btn primary">${go}</button><button class="btn quiet">Not now</button>`;
const firstUse = (go, first, second) => words(`<h4>Talk live with Apollo</h4><ul class="lines">${first}${second}${hermesLines}</ul>${answers(go)}`);
const firstLive = firstUse('Start Live', voiceLine, shareLine);
const firstShare = firstUse('Share screen', shareLine, voiceLine);

const shots = {
  field: look => screen(chats + sheet(input('Ask Apollo', share + live)), look),
  buttons: look => screen(chats + sheet(`${input('Ask Apollo', '')}<div class="labelled"><button class="btn soft">${icon('share')}Share screen</button><button class="btn primary">${icon('wave')}Live</button></div>`), look),
  typed: look => screen(chats + sheet(input('Is Tram 28 running today?', round('up', 'Send', true), 'typed')), look),
  hold: look => screen(beside(corner, 'share', 'Share screen') + ball('listening', corner) + finger([369, 727]), look),
  stop: look => screen(beside(corner, 'unshare', 'Stop sharing') + ball('listening', corner, '', badge) + finger([369, 727]), { ...look, sharing: true }),
  menu: look => screen(list(corner) + ball('listening', corner) + finger([369, 727]), look),
  prompt: look => screen(ball('speaking', corner) + prompt, { ...look, size: 'fit' }),
  drag: look => screen('<div class="dim"></div>' + drop + ghosts([corner, [322, 706]]) + ball('listening', [262, 690]) + finger([262, 690]), look),
  asking: look => screen(ball('speaking', corner), look),
  sharing: look => screen(ball('speaking', corner, '', badge), { ...look, sharing: true }),
  sharingMuted: look => screen(quiet(corner, badge), { ...look, sharing: true }),
  first: look => screen(firstLive, look),
  firstShare: look => screen(firstShare, look),
  ownCard: look => screen(words(`<h4>Share your screen</h4><ul class="lines">${shareLine}</ul>${answers('Share screen')}`), look),
};
const small = { size: 'small' };
const smallShots = {
  field: screen(chats + sheet(input('Ask Apollo', share + live)), small),
  hold: screen(beside(smallCorner, 'share', 'Share screen') + ball('listening', smallCorner) + finger([299, 559]), small),
  sharing: screen(quiet(smallCorner, badge), { ...small, sharing: true }),
  first: screen(firstShare, small),
};

const pick = '<em class="pick">Recommended</em>';
const title = (mark, text, best) => `<h2>${mark ? `<span>${mark}</span>` : ''}${text}${best ? pick : ''}</h2>`;
const phones = shown => shown.map(([mark, text, best, body, note]) => `<section>${title(mark, text, best)}${note ? `<div class="heard">${note}</div>` : ''}${device(body)}</section>`).join('');
const tile = ([mark, text, best, detail, body]) => `<div class="tile ${best ? 'on' : ''}">${body}<p><b>${mark ? `<span>${mark}</span>` : ''}${text}${best ? pick : ''}</b>${detail}</p></div>`;
const crop = body => `<div class="crop">${body}</div>`;
const bubbles = (body, theme = 'light', extra = '') => `<div class="bubbles ${extra}" data-theme="${theme}">${body}</div>`;
const pair = mark => ball('listening', [82, 95], '', mark) + quiet([190, 95], mark);

const looks = {
  badge: ['A', 'A badge', true, 'The same sign that Android shows at the top', bubbles(pair(badge))],
  frame: ['B', 'Corners', false, 'Half of them end up past the screen’s edge', bubbles(pair(frameMark))],
  sign: ['C', 'The word', false, 'Clear, but always covers a bit of the app', bubbles(ball('listening', [180, 50], '', sign) + quiet([180, 138], sign))],
};
const gray = ['', 'Without color', false, 'The sign alone still tells them apart', bubbles(ball('listening', [48, 95]) + ball('listening', [134, 95], '', badge) + quiet([220, 95], badge), 'light', 'plain')];
const lines = {
  ask: '<b>You:</b> Where do I get off for the view?<br><b>Apollo:</b> Can you show me?',
  prompt: 'The prompt comes up by itself. The words are Android’s.',
  answer: '<b>Apollo:</b> Portas do Sol. You can see the river from there.',
};

const modes = {
  overview: ['', () => `<section class="selected"><div class="board">${[
    ['1', 'The assistant’s card', 'Share screen sits next to Live and starts both together.', [
      ['A', 'In the field', true, 'Nothing moves. Gone once you type', crop(shots.field())],
      ['B', 'Two big buttons', false, 'Says it in words, but the card gets taller', crop(shots.buttons())],
      ['', 'A in dark', false, 'Same sign, same place', crop(shots.field({ theme: 'dark' }))],
    ]],
    ['2', 'Hold the bubble', 'Half a second without moving. Move first, and it’s a drag as today.', [
      ['A', 'One button', true, 'Tap it, then Android asks', crop(shots.hold())],
      ['A', 'The same to stop', true, 'Hold again, tap Stop sharing', crop(shots.stop({ theme: 'dark' }))],
      ['B', 'A small menu', false, 'Repeats what taps and the X already do', crop(shots.menu())],
    ]],
    ['3', 'While you share', 'Left: sharing. Right: sharing and muted.', [looks.badge, looks.frame, looks.sign]],
    ['4', 'The voice asks', 'You ask about something it can’t see. It says “Can you show me?”', [
      ['1', '“Can you show me?”', false, 'Spoken. There is nothing to read', crop(shots.asking())],
      ['2', 'Android asks', false, 'You choose one app or the whole screen', crop(shots.prompt())],
      ['3', 'It answers', false, 'The badge stays until sharing ends', crop(shots.sharing())],
    ]],
    ['5', 'First use', 'Once, before the first talk. Only the line about sharing is new.', [
      ['A', 'A line in Live’s card', true, 'One card for everything', crop(shots.first({ size: 'up' }))],
      ['A', 'After tapping Share screen', false, 'That line comes first', crop(shots.firstShare({ size: 'up' }))],
      ['B', 'Its own card', false, 'One more thing to tap, even during a call', crop(shots.ownCard())],
    ]],
    ['6', 'Dark and large text', 'The largest text Android has, on a 320 dp wide phone.', [
      ['', 'Sharing and muted', false, 'In dark', crop(shots.sharingMuted({ theme: 'dark' }))],
      ['', 'Card', false, 'The buttons move below the words', crop(smallShots.field)],
      ['', 'Hold', false, 'The button still fits beside the bubble', crop(smallShots.hold)],
    ]],
  ].map(([no, name, text, tiles]) => `<aside><span>0${no}</span><h2>${name}</h2><p>${text}</p></aside>${tiles.map(tile).join('')}`).join('')}</div></section>`],
  card: ['Share screen starts Live and sharing together. Android asks first. Both buttons give way to Send once you type.', () => phones([
    ['A', 'In the field', true, shots.field()],
    ['B', 'Two big buttons', false, shots.buttons()],
    ['A', 'Once you type', false, shots.typed()],
  ])],
  hold: ['The button goes away when you tap anywhere else. TalkBack gets it as a named action, like Mute and Hang up.', () => `<section class="selected"><div class="tiles">${[
    ['A', 'One button', true, 'Hold for half a second, let go, tap. Then Android asks', crop(shots.hold())],
    ['B', 'A small menu', false, 'Repeats what a tap, two taps and the X already do', crop(shots.menu())],
    ['C', 'Straight to Android', false, 'One tap less, but a slow drag brings it up by mistake', crop(shots.prompt())],
    ['A', 'Stop the same way', true, 'Hold again. The voice carries on without the picture', crop(shots.stop())],
    ['', 'Move first, and it’s a drag', false, 'The X appears only once you move', crop(shots.drag())],
    ['A', 'Either side', false, 'It opens towards the middle, like an approval', crop(screen(`<div class="flip">${beside([363, 734], 'unshare', 'Stop sharing')}</div>${ball('resting', [27, 734], 'data-side="left"', badge)}${finger([21, 727])}`, { theme: 'dark', sharing: true }))],
  ].map(tile).join('')}</div></section>`],
  bubble: ['The bubble keeps its size and shape. Muting only turns off the microphone, so the badge stays.', () => `<section class="selected"><div class="tiles">${[
    looks.badge, looks.frame, looks.sign,
    ['A', 'At real size', false, 'On the inner side, so the edge never hides it', crop(shots.sharingMuted())],
    ['A', 'With everything else', false, 'Talking, and Hermes working', bubbles(ball('speaking', [82, 95], '', badge) + ball('listening', [190, 95], 'data-task', badge), 'dark')],
    gray,
  ].map(tile).join('')}</div></section>`],
  ask: ['Apollo speaks. The words above the phones are only for this page. After Cancel, it goes on without the picture and doesn’t ask again in this call.', () => phones([
    ['01', 'It can’t see', false, shots.asking(), lines.ask],
    ['02', 'Android asks', false, shots.prompt(), lines.prompt],
    ['03', 'Now it can', false, shots.sharing(), lines.answer],
  ])],
  first: ['Shown once, whichever button you tap first. What you tapped comes first, and the main button names it.', () => phones([
    ['A', 'A line in Live’s card', true, shots.first()],
    ['A', 'After tapping Share screen', false, shots.firstShare()],
    ['B', 'Its own card', false, shots.ownCard()],
  ])],
  dark: ['The recommended choices in dark.', () => phones([
    ['1', 'Card', false, shots.field({ theme: 'dark' })],
    ['2', 'Hold', false, shots.hold({ theme: 'dark' })],
    ['3', 'Sharing, muted', false, shots.sharingMuted({ theme: 'dark' })],
    ['5', 'First use', false, shots.firstShare({ theme: 'dark' })],
  ])],
  large: ['A 320 dp wide phone with Android’s largest text. The lines on the first-use card scroll, the buttons stay.', () => phones([
    ['1', 'Card', false, smallShots.field],
    ['2', 'Hold', false, smallShots.hold],
    ['3', 'Sharing, muted', false, smallShots.sharing],
    ['5', 'First use', false, smallShots.first],
  ])],
};

function show() {
  const mode = location.hash.slice(1) in modes ? location.hash.slice(1) : 'overview';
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
function frame(now) {
  main.querySelectorAll('.ball').forEach(el => circle(el, now / 1000));
  requestAnimationFrame(frame);
}
window.onhashchange = show;
show();
requestAnimationFrame(frame);
