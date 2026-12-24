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

const corner = [363, 734];
const target = [195, 712];
const at = ([x, y]) => `--x:${x}px;--y:${y}px`;
const sheet = body => `<div class="sheet-up">${body}</div>`;
const ball = (mood, place, extra = '', inner = '') => `<div class="ball" style="${at(place)}" ${extra}><canvas class="orb" data-mood="${mood}"></canvas><i class="sat"></i>${inner}</div>`;
const ghosts = places => places.map((place, i) => ball('resting', place, `data-ghost="${i}"`)).join('');
const finger = place => `<i class="tap" style="${at(place)};opacity:1"></i>`;
const ask = (place, side = 'right') => `<div class="ask" data-side="${side}" style="${at(place)}"><div class="question">Book Canto da Vila, 8:15 PM?</div><div class="approve">${round('close', 'Deny')}${round('check', 'Approve')}</div></div>`;
const drop = `<div class="drop" style="${at(target)}">${icon('close')}</div>`;
const clamp = (x, a = 0, b = 1) => Math.min(b, Math.max(a, x));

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
