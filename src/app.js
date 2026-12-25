import { sampleLibrary } from './library.js';
import { SamplePlayer } from './player.js';
import { attachWheel } from './wheel.js';
import { tick } from './audio.js';

// Swap these two lines to use a different music source.
const library = sampleLibrary;
const player = new SamplePlayer();

const $ = (id) => document.getElementById(id);
const el = (tag, props = {}, ...kids) => { const n = Object.assign(document.createElement(tag), props); n.append(...kids); return n; };
const clamp = (n, lo, hi) => Math.min(hi, Math.max(lo, n));
const clock = (s) => `${Math.floor(s / 60)}:${String(Math.floor(s % 60)).padStart(2, '0')}`;
const cover = (src) => el('img', { src, alt: '', draggable: false });

/* Settings, remembered in this browser */
const FINISHES = { tomato: '#e8472f', mint: '#7fd1b5', sky: '#4f9fe8', graphite: '#3a3b3f' };
const settings = { finish: 'tomato', clicks: true, shuffle: false, repeat: 'Off', volume: .7 };
try { Object.assign(settings, JSON.parse(localStorage.getItem('wheelhouse')) ?? {}); } catch { /* storage unavailable */ }
if (!FINISHES[settings.finish]) settings.finish = 'tomato';
function applySettings() {
  document.documentElement.dataset.finish = settings.finish;
  document.querySelector('meta[name=theme-color]').content = FINISHES[settings.finish];
  try { localStorage.setItem('wheelhouse', JSON.stringify(settings)); } catch { /* storage unavailable */ }
}
const nextOf = (list, value) => list[(list.indexOf(value) + 1) % list.length];

/* Screens. kind: menu | flow | now | note */
const stack = [];
const top = () => stack[stack.length - 1];
let opening = false;

const menu = (title, items, more = {}) => ({ kind: 'menu', title, items, index: 0, first: 0, ...more });
const songItems = (songs, sub) => songs.map((s, i) => ({
  label: s.title, sub: sub?.(s), song: s, action: () => { player.play(songs, i); return nowPlaying(); },
}));
const albumMenu = (a) => menu(a.title, songItems(a.songs));
const nowPlaying = () => ({ kind: 'now', title: 'Now Playing', scrub: false, volumeUntil: 0 });
const albumsMenu = (title, albums) => menu(title, albums.map((a) => ({ label: a.title, sub: a.artist, art: a.art, more: true, action: () => albumMenu(a) })));

async function shuffleAll() {
  const songs = await library.songs();
  settings.shuffle = true;
  applySettings();
  player.shuffle = true;
  player.play(songs, Math.floor(Math.random() * songs.length));
  return nowPlaying();
}
async function musicMenu() {
  return menu('Music', [
    { label: 'Playlists', more: true, action: async () => menu('Playlists', (await library.playlists()).map((p) => ({ label: p.name, sub: `${p.songs.length} songs`, more: true, action: () => menu(p.name, songItems(p.songs, (s) => s.artist)) }))) },
    { label: 'Artists', more: true, action: async () => menu('Artists', (await library.artists()).map((a) => ({ label: a.name, more: true, action: () => a.albums.length > 1 ? albumsMenu(a.name, a.albums) : albumMenu(a.albums[0]) }))) },
    { label: 'Albums', more: true, action: async () => albumsMenu('Albums', await library.albums()) },
    { label: 'Songs', more: true, action: async () => menu('Songs', songItems(await library.songs(), (s) => s.artist)) },
  ], { art: arts });
}
function settingsMenu() {
  const change = (fn) => () => { fn(); applySettings(); };
  return menu('Settings', [
    { label: 'Colour', value: () => settings.finish[0].toUpperCase() + settings.finish.slice(1), action: change(() => { settings.finish = nextOf(Object.keys(FINISHES), settings.finish); }) },
    { label: 'Shuffle', value: () => player.shuffle ? 'On' : 'Off', action: change(() => player.setShuffle(settings.shuffle = !player.shuffle)) },
    { label: 'Repeat', value: () => player.repeat, action: change(() => player.setRepeat(settings.repeat = nextOf(['Off', 'All', 'One'], player.repeat))) },
    { label: 'Wheel clicks', value: () => settings.clicks ? 'On' : 'Off', action: change(() => { settings.clicks = !settings.clicks; }) },
    { label: 'About', more: true, action: () => ({ kind: 'note', title: 'About', text: ['The artists, sleeves and songs here are invented, and the music is generated as it plays.', 'Hold Menu to jump home. Hold the skip buttons to move through a song.', 'On a keyboard: arrows scroll and skip, Enter selects, Escape goes back, space plays.'] }) },
  ]);
}
const coverFlow = async () => {
  const albums = await library.albums();
  const playing = albums.findIndex((a) => a.songs.some((s) => s === player.song));
  return { kind: 'flow', title: 'Cover Flow', items: albums, index: playing < 0 ? Math.floor(albums.length / 2) : playing };
};
let arts = [];
const mainMenu = () => menu('Wheelhouse', [
  { label: 'Cover Flow', more: true, action: coverFlow },
  { label: 'Music', more: true, action: musicMenu },
  { label: 'Shuffle Songs', action: shuffleAll },
  { label: 'Settings', more: true, action: settingsMenu },
  { label: 'Now Playing', more: true, hidden: () => !player.song, action: nowPlaying },
], { art: arts, caption: 'Sample music' });
const visible = (screen) => screen.items.filter((i) => !i.hidden?.());

/* Drawing: each screen builds a page once, then paint() updates it in place */
function build(screen) {
  const page = el('div', { className: `page ${screen.kind}` });
  screen.page = page;
  if (screen.kind === 'menu') {
    screen.list = el('ul', { className: 'list' });
    screen.bar = el('i', { className: 'bar' });
    page.append(screen.list, screen.bar);
    if (screen.art) {
      page.classList.add('split');
      screen.peek = cover('');
      page.append(el('div', { className: 'peek' }, screen.peek, ...(screen.caption ? [el('small', { textContent: screen.caption })] : [])));
    }
  } else if (screen.kind === 'flow') {
    screen.covers = new Map();
    screen.text = [el('b'), el('span')];
    page.append(el('p', {}, ...screen.text));
  } else if (screen.kind === 'now') {
    const n = screen.nodes = { art: cover(''), title: el('b'), artist: el('span'), album: el('span'), count: el('small'), fill: el('i'), left: el('span'), right: el('span') };
    page.append(n.art, el('p', {}, n.title, n.artist, n.album, n.count), el('footer', {}, n.left, el('div', { className: 'track' }, n.fill), n.right));
  } else page.append(...screen.text.map((t) => el('p', { textContent: t })));
  return page;
}

const paint = {
  menu(s) {
    const items = visible(s), row = rowHeight();
    s.index = clamp(s.index, 0, Math.max(0, items.length - 1));
    const height = $('stage').clientHeight, fit = Math.max(1, Math.floor(height / row));
    s.first = clamp(s.first, Math.max(0, s.index - fit + 1), s.index);
    s.first = Math.min(s.first, Math.max(0, items.length - fit));
    // Only the rows on screen exist, so a library of thousands scrolls the same.
    s.list.replaceChildren(...items.slice(s.first, s.first + fit).map((item, i) => {
      const text = el('span', { textContent: item.label });
      if (item.sub) text.append(el('small', { textContent: item.sub }));
      const li = el('li', { className: s.first + i === s.index ? 'on' : '' }, ...(item.art ? [cover(item.art)] : []), text);
      const end = item.song && item.song === player.song ? '♪' : item.value ? item.value() : item.more ? '›' : '';
      if (end) li.append(el('em', { textContent: end }));
      li.onclick = () => { s.index = s.first + i; select(); };
      return li;
    }));
    const scrolls = items.length > fit;
    s.list.classList.toggle('scrolls', scrolls);
    s.bar.hidden = !scrolls;
    s.bar.style.cssText = `top:${s.first / items.length * 100}%;height:${fit / items.length * 100}%`;
    if (s.peek) {
      const src = s.art[s.index % s.art.length];
      if (s.peek.getAttribute('src') !== src) s.peek.src = src;
    }
    announce(items[s.index]?.label);
  },
  flow(s) {
    for (const [i, img] of s.covers) if (Math.abs(i - s.index) > 6) { img.remove(); s.covers.delete(i); }
    for (let i = Math.max(0, s.index - 5); i <= Math.min(s.items.length - 1, s.index + 5); i++) {
      const d = i - s.index, side = Math.sign(d);
      if (!s.covers.has(i)) {
        const img = cover(s.items[i].art);
        img.onclick = () => { if (i === s.index) select(); else { s.index = i; paintTop(); } };
        s.covers.set(i, img);
        s.page.append(img);
      }
      const img = s.covers.get(i);
      img.style.transform = d ? `translateX(${side * (54 + Math.abs(d) * 22)}%) translateZ(-12cqw) rotateY(${-side * 58}deg)` : 'none';
      img.style.zIndex = 10 - Math.abs(d);
    }
    const album = s.items[s.index];
    s.text[0].textContent = album.title;
    s.text[1].textContent = album.artist;
    announce(`${album.title}, ${album.artist}`);
  },
  now(s) {
    const song = player.song, n = s.nodes;
    if (!song) return;
    if (n.art.getAttribute('src') !== song.art) n.art.src = song.art;
    n.title.textContent = song.title;
    n.artist.textContent = song.artist;
    n.album.textContent = song.album;
    n.count.textContent = `${player.at + 1} of ${player.order.length}`;
    const volume = performance.now() < s.volumeUntil, at = player.position();
    s.page.classList.toggle('scrub', s.scrub && !volume);
    n.left.textContent = volume ? 'Vol' : clock(at);
    n.right.textContent = volume ? `${Math.round(player.volume * 100)}%` : `-${clock(song.duration - at)}`;
    n.fill.style.width = `${(volume ? player.volume : at / song.duration) * 100}%`;
    announce(`${song.title}, ${song.artist}`);
  },
  note() {},
};
const rowHeight = () => {
  const probe = el('div');
  probe.style.cssText = 'position:absolute;visibility:hidden;height:var(--row)';
  $('stage').append(probe);
  const h = probe.getBoundingClientRect().height;
  probe.remove();
  return h || 40;
};
let announced;
function announce(text) { if (text && text !== announced) $('live').textContent = announced = text; }

const ICONS = {
  play: '<svg viewBox="0 0 12 14"><path d="M0 0l12 7-12 7z"/></svg>',
  pause: '<svg viewBox="0 0 12 14"><path d="M0 0h4v14H0zM8 0h4v14H8z"/></svg>',
  shuffle: '<svg viewBox="0 0 18 14"><path d="M0 2h5l6 8h3V7l4 4-4 4v-3h-4L4 4H0zM0 12h4l2-2.6-1.3-1.700L3 10H0zM8 5.500L10 2h4v-3l4 4-4 4V4h-3L9.3 7z"/></svg>',
};
function paintTop() {
  const s = top();
  $('title').textContent = s.title;
  $('status').innerHTML = player.song ? (player.shuffle ? ICONS.shuffle : '') + (player.playing ? ICONS.play : ICONS.pause) : '';
  paint[s.kind](s);
}

function show(from, back) {
  const s = top();
  for (const old of $('stage').querySelectorAll('.page')) if (old !== from?.page) old.remove();
  $('stage').append(build(s));
  paintTop();
  if (!from || matchMedia('(prefers-reduced-motion: reduce)').matches) return from?.page.remove();
  const old = from.page;
  old.className = old.className.replace(/ (in|out|back|fwd)\b/g, '') + ` out ${back ? 'back' : 'fwd'}`;
  s.page.classList.add('in', back ? 'back' : 'fwd');
  setTimeout(() => old.remove(), 220);
}
function push(screen) { const from = top(); stack.push(screen); show(from, false); }
function back() { if (stack.length > 1) { const from = stack.pop(); show(from, true); } }
function home() { if (stack.length < 2) return; const from = top(); stack.length = 1; show(from, true); }

/* Controls */
function click() { if (settings.clicks) tick(); navigator.vibrate?.(4); }

function move(steps, quick = false) {
  const s = top();
  if (s.kind === 'now') {
    if (s.scrub) player.seek(player.position() + steps * player.song.duration / 60);
    else {
      s.volumeUntil = performance.now() + 1500;
      player.setVolume(player.volume + steps * .03);
      settings.volume = player.volume;
      applySettings();
    }
    return click();
  }
  if (s.kind === 'note') return;
  const count = s.kind === 'menu' ? visible(s).length : s.items.length;
  const pace = quick && count > 25 ? 3 : 1;
  const to = clamp(s.index + steps * pace, 0, count - 1);
  if (to === s.index) return;
  s.index = to;
  click();
  paintTop();
}
async function select() {
  const s = top();
  if (opening || s.kind === 'note') return;
  click();
  if (s.kind === 'now') { s.scrub = !s.scrub; s.volumeUntil = 0; return paintTop(); }
  if (s.kind === 'flow') return push(albumMenu(s.items[s.index]));
  opening = true;
  try {
    const next = await visible(s)[s.index].action();
    if (next && top() === s) push(next); else paintTop();
  } catch (error) {
    console.error(error);
    push({ kind: 'note', title: 'Music unavailable', text: ['That could not be loaded. Press Menu to go back, then try again.'] });
  } finally { opening = false; }
}
const press = {
  menu() { click(); back(); },
  select,
  next() { click(); player.next(); },
  prev() { click(); player.prev(); },
  async play() {
    click();
    if (player.song) return player.toggle();
    const s = top();
    if (s.kind === 'flow') { player.play(s.items[s.index].songs); return push(nowPlaying()); }
    if (s.kind === 'menu' && visible(s)[s.index].song) return select();
    push(await shuffleAll());
  },
};
function hold(button) {
  if (button === 'menu') { home(); return true; }
  if ((button === 'next' || button === 'prev') && player.song) {
    player.seek(player.position() + (button === 'next' ? 4 : -4));
    return true;
  }
  return false;
}

attachWheel($('wheel'), { onStep: move, onPress: (b) => press[b](), onHold: hold });
addEventListener('keydown', (e) => {
  if (e.metaKey || e.ctrlKey || e.altKey) return;
  const onButton = e.target instanceof HTMLButtonElement;
  if (onButton && (e.key === 'Enter' || e.key === ' ')) return;
  const run = {
    ArrowDown: () => move(1), ArrowUp: () => move(-1), ArrowRight: press.next, ArrowLeft: press.prev,
    Enter: select, ' ': press.play, Escape: press.menu, Backspace: press.menu,
  }[e.key];
  if (!run) return;
  e.preventDefault();
  if (!e.repeat || e.key.startsWith('ArrowUp') || e.key.startsWith('ArrowDown')) run();
});
let scrolled = 0;
addEventListener('wheel', (e) => {
  scrolled += e.deltaY;
  const steps = Math.trunc(scrolled / 40);
  if (steps) { scrolled -= steps * 40; move(clamp(steps, -3, 3)); }
}, { passive: true });

player.addEventListener('change', paintTop);
setInterval(() => { if (top()?.kind === 'now') paintTop(); }, 250);

/* Start */
player.shuffle = settings.shuffle === true;
player.repeat = settings.repeat;
player.volume = settings.volume;
applySettings();
arts = (await library.albums()).map((a) => a.art);
stack.push(mainMenu());
show();
new ResizeObserver(paintTop).observe($('stage'));
