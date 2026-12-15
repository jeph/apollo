// Fills in the repeated and computed parts of the mockups: status bars,
// shared conversation pieces, the sample QR code, the derived screens and
// the unfolded layout.

const SVG_NS = "http://www.w3.org/2000/svg";

const stamp = (id) => document.getElementById(id).content.cloneNode(true);

function statusBars() {
  for (const bar of document.querySelectorAll(".sb")) {
    const time = bar.dataset.time ?? "7:26";
    bar.innerHTML = `<span>${time}</span>
      <svg viewBox="0 0 46 12"><rect x="0" y="7" width="3" height="5" rx="1"/><rect x="5" y="5" width="3" height="7" rx="1"/><rect x="10" y="2.5" width="3" height="9.5" rx="1"/><rect x="15" y="0" width="3" height="12" rx="1"/><rect class="o" x="24.6" y="0.6" width="20.8" height="10.8" rx="3.2"/><rect x="26.6" y="2.6" width="13" height="6.8" rx="1.6"/></svg>`;
  }
}

// The same question, steps and answer appear on several screens.
function sharedPieces() {
  for (const slot of document.querySelectorAll("[data-tpl]")) {
    slot.replaceWith(stamp(slot.dataset.tpl));
  }
}

// A QR-shaped placeholder: three finder patterns and seeded noise. Not scannable.
function sampleQr() {
  const size = 25;
  const cells = new Set();
  let seed = 20261210;
  const random = () => ((seed = (seed * 1664525 + 1013904223) >>> 0) / 2 ** 32);
  const inFinder = (x, y) => (x < 8 && y < 8) || (x > size - 9 && y < 8) || (x < 8 && y > size - 9);

  for (let y = 0; y < size; y++) {
    for (let x = 0; x < size; x++) {
      if (!inFinder(x, y) && random() < 0.48) cells.add(`${x},${y}`);
    }
  }
  for (const [ox, oy] of [[0, 0], [size - 7, 0], [0, size - 7]]) {
    for (let y = 0; y < 7; y++) {
      for (let x = 0; x < 7; x++) {
        const ring = x === 0 || y === 0 || x === 6 || y === 6;
        const core = x >= 2 && x <= 4 && y >= 2 && y <= 4;
        if (ring || core) cells.add(`${ox + x},${oy + y}`);
      }
    }
  }

  for (const svg of document.querySelectorAll("svg.qr")) {
    svg.setAttribute("viewBox", `0 0 ${size} ${size}`);
    svg.setAttribute("shape-rendering", "crispEdges");
    for (const cell of cells) {
      const [x, y] = cell.split(",");
      const rect = document.createElementNS(SVG_NS, "rect");
      rect.setAttribute("x", x);
      rect.setAttribute("y", y);
      rect.setAttribute("width", 1);
      rect.setAttribute("height", 1);
      rect.setAttribute("fill", "#1e1e2e");
      svg.append(rect);
    }
  }
}

// Screens derived from another: the same markup with a step's details popped
// up over it, the light tokens applied, another screen size, or a mix.
function derivedScreens() {
  for (const slot of document.querySelectorAll("[data-clone]")) {
    const device = document.getElementById(slot.dataset.clone).cloneNode(true);
    const screen = device.querySelector(".screen");
    device.id = slot.dataset.id;
    if (slot.dataset.theme) screen.dataset.theme = slot.dataset.theme;
    if (slot.dataset.size) sized(device, slot.dataset.size);
    if (slot.dataset.sel) screen.querySelectorAll(".step")[slot.dataset.sel - 1].classList.add("sel");
    if (slot.dataset.pop) screen.querySelector(".home").before(stamp(slot.dataset.pop));
    slot.prepend(device);
  }
}

// Another screen size: the class goes on the device for its frame and on the
// screen for its dimensions.
const sized = (device, size) => {
  const classes = size.split(" ");
  device.classList.add(...classes);
  device.querySelector(".screen").classList.add(...classes);
};

// The parts of a phone screen that can be placed inside another layout.
const lift = (id) => {
  const screen = document.getElementById(id).querySelector(".screen").cloneNode(true);
  return [...screen.children].filter((el) => !el.matches(".sb, .home"));
};

// The wide layout: the conversations screen becomes a sidebar beside a
// chat. Both panes are lifted from the phone screens, so they cannot drift apart.
// A tablet sharing its screen with another app is narrow again, so it shows
// the phone layout beside a stand-in for that app.
function foldScreens() {
  for (const slot of document.querySelectorAll("[data-fold]")) {
    const device = stamp("tpl-fold").firstElementChild;
    const side = device.querySelector(".side");
    const main = device.querySelector(".main");
    device.id = slot.dataset.id;
    if (slot.dataset.size) sized(device, slot.dataset.size);
    main.append(...lift(slot.dataset.fold));

    if (slot.dataset.side === "app") {
      side.className = "other-app";
      for (let i = 0; i < 18; i++) side.append(document.createElement("i"));
      main.classList.add("compact");
    } else if (slot.dataset.side === "closed") {
      side.remove();
    } else {
      side.append(...lift("s12-conversations"));
      const title = main.querySelector(".bar-title")?.textContent.trim();
      const open = [...side.querySelectorAll(".conv")].find((conv) => conv.querySelector(".conv-title").textContent.trim() === title);
      open?.classList.add("on");
      side.querySelector(".page-head .rb").remove();
    }
    slot.prepend(device);
  }
}

// The overlay: Apollo floating over another app. Its panel holds either the
// parts of a phone screen or a template of its own.
function overlayScreens() {
  for (const slot of document.querySelectorAll("[data-overlay]")) {
    const device = stamp("tpl-overlay").firstElementChild;
    const screen = device.querySelector(".screen");
    const { overlay, on, panel, stamp: tpl, hide = "", id } = slot.dataset;
    device.id = id;
    screen.dataset.overlay = overlay;
    for (const name of hide.split(" ").filter(Boolean)) screen.querySelector(`[data-b="${name}"]`).remove();
    if (on) screen.querySelector(`[data-b="${on}"]`).classList.add("on");
    if (panel) screen.querySelector(".panel").append(...lift(panel));
    if (tpl) screen.querySelector(".panel").append(stamp(tpl));
    for (let i = 0; i < 20; i++) screen.querySelector(".apps").append(document.createElement("i"));
    slot.prepend(device);
  }
}

function conversationMenus() {
  for (const head of document.querySelectorAll(".screen > .page-head, .side > .page-head")) {
    const screen = head.closest(".screen");
    const settings = head.querySelector('[href="#i-tune"]')?.closest("button");
    if (!settings) continue;
    const footer = document.createElement("div");
    footer.className = "sidebar-footer";
    footer.innerHTML = '<span class="dot"></span>Online';
    footer.append(settings);
    if (screen.classList.contains("wide")) {
      head.parentElement.append(footer);
      continue;
    }
    const drawer = document.createElement("div");
    drawer.className = "conversation-drawer";
    const parts = [...screen.children].filter(el => !el.matches(".sb, .home"));
    drawer.append(...parts, footer);
    head.insertAdjacentHTML('beforeend', '<button class="rb" aria-label="Close conversations"><svg class="ic"><use href="#i-x"/></svg></button>');
    const chat = document.createElement("div");
    chat.className = "main";
    chat.append(...lift("s06-chat"));
    screen.querySelector(".home").before(chat, drawer);
  }
}

sharedPieces();
sampleQr();
derivedScreens();
foldScreens();
overlayScreens();
conversationMenus();
statusBars();
