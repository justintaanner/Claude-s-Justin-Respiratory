import { sampleLibrary } from './library.js';
import { SamplePlayer } from './player.js';
import { attachWheel } from './wheel.js';
import { tick } from './audio.js';
import { SpotifyPlayer, spotifyLibrary, Problem, signedIn, canSignIn, signIn, signOut, finishSignIn } from './spotify.js';

// Signed in to Spotify, play from there; otherwise play the samples.
const signInProblem = await finishSignIn();
const onSpotify = signedIn();
const library = onSpotify ? spotifyLibrary : sampleLibrary;
const player = onSpotify ? new SpotifyPlayer() : new SamplePlayer();
document.documentElement.dataset.source = onSpotify ? 'spotify' : 'sample';

const $ = (id) => document.getElementById(id);
const el = (tag, props = {}, ...kids) => { const n = Object.assign(document.createElement(tag), props); n.append(...kids); return n; };
const clamp = (n, lo, hi) => Math.min(hi, Math.max(lo, n));
const clock = (s) => `${Math.floor(s / 60)}:${String(Math.floor(s % 60)).padStart(2, '0')}`;
const songsOf = async ({ songs }) => typeof songs === 'function' ? songs() : songs; // some sources load songs on demand
const cover = (src) => el('img', { src, alt: '', draggable: false });

/* Settings, remembered in this browser */
const MODELS = { original: 'Original 2001', classic: 'Classic Silver', 'classic-black': 'Classic Black' };
const settings = { version: 2, model: 'classic', backlight: true, clicks: true, shuffle: false, repeat: 'Off', volume: .7 };
try {
  const saved = JSON.parse(localStorage.getItem('wheelhouse')) ?? {};
  // Earlier versions saved the old default model without anyone choosing it.
  if (saved.version !== settings.version) { delete saved.model; saved.version = settings.version; }
  Object.assign(settings, saved);
} catch { /* storage unavailable */ }
if (!MODELS[settings.model]) settings.model = 'classic';
const isClassic = () => settings.model !== 'original';
function applySettings() {
  document.documentElement.dataset.model = settings.model;
  document.documentElement.dataset.backlight = settings.backlight ? 'on' : 'off';
  try { localStorage.setItem('wheelhouse', JSON.stringify(settings)); } catch { /* storage unavailable */ }
}
const nextOf = (list, value) => list[(list.indexOf(value) + 1) % list.length];

/* Screens. kind: menu | flow | now | note */
const stack = [];
const top = () => stack[stack.length - 1];
let opening = false;

const menu = (title, items, more = {}) => ({ kind: 'menu', title, items: items.length ? items : [{ label: 'Nothing here yet', action() {} }], index: 0, first: 0, ...more });
const note = (title, ...text) => ({ kind: 'note', title, text });
const songItems = (songs, sub) => songs.map((s, i) => ({
  label: s.title, sub: sub?.(s), song: s, action: () => { player.play(songs, i); return nowPlaying(); },
}));
const albumMenu = async (a) => menu(a.title, songItems(await songsOf(a)));
const nowPlaying = () => ({ kind: 'now', title: 'Now Playing', scrub: false, volumeUntil: 0 });
const albumsMenu = (title, albums) => menu(title, albums.map((a) => ({ label: a.title, sub: a.artist, art: a.art, more: true, action: () => albumMenu(a) })));

async function shuffleAll() {
  const songs = await library.songs();
  if (!songs.length) return note('Shuffle Songs', 'There are no songs in your library yet.');
  settings.shuffle = true;
  applySettings();
  player.shuffle = true;
  player.play(songs, Math.floor(Math.random() * songs.length));
  return nowPlaying();
}
const playlists = { label: 'Playlists', more: true, action: async () => menu('Playlists', (await library.playlists()).map((p) => ({ label: p.name, more: true, action: async () => menu(p.name, songItems(await songsOf(p), (s) => s.artist)) }))) };
const artists = { label: 'Artists', more: true, action: async () => menu('Artists', (await library.artists()).map((a) => ({ label: a.name, more: true, action: () => albumsMenu(a.name, a.albums) }))) };
const albumList = { label: 'Albums', more: true, action: async () => albumsMenu('Albums', await library.albums()) };
const songList = { label: 'Songs', more: true, action: async () => menu('Songs', songItems(await library.songs(), (s) => s.artist)) };
const musicMenu = () => menu('Music', [{ label: 'Cover Flow', more: true, action: coverFlow }, playlists, artists, albumList, songList], { art: arts });
const about = { label: 'About', more: true, action: () => note('About', onSpotify ? 'Music from Spotify.' : 'Playing sample songs.', 'Hold MENU for the main menu.', 'Hold a skip button to seek.') };
const spotifySignIn = { label: 'Sign in to Spotify', more: true, hidden: () => onSpotify, action: () => canSignIn() ? signIn() : note('Spotify', 'Signing in only works on the player’s own web page, not in this preview.') };
function settingsMenu() {
  const change = (fn) => () => { fn(); applySettings(); };
  const onOff = (on) => on ? 'On' : 'Off';
  return menu('Settings', [
    { label: 'iPod', value: () => MODELS[settings.model].replace('Original ', '').replace('Classic ', "'07 "), action: change(() => { settings.model = nextOf(Object.keys(MODELS), settings.model); }) },
    { label: 'Shuffle', value: () => onOff(player.shuffle), action: change(() => player.setShuffle(settings.shuffle = !player.shuffle)) },
    { label: 'Repeat', value: () => player.repeat, action: change(() => player.setRepeat(settings.repeat = nextOf(['Off', 'All', 'One'], player.repeat))) },
    { label: 'Play On', more: true, hidden: () => !onSpotify, action: async () => menu('Play On', (await player.devices()).map((d) => ({
      label: d.name, value: () => d.id === player.device?.id ? 'On' : '', action: () => player.setDevice(d),
    }))) },
    { label: 'Clicker', value: () => onOff(settings.clicks), action: change(() => { settings.clicks = !settings.clicks; }) },
    { label: 'Backlight', hidden: isClassic, value: () => onOff(settings.backlight), action: change(() => { settings.backlight = !settings.backlight; }) },
    { ...about, hidden: () => !isClassic() },
    { label: 'Sign Out', hidden: () => !onSpotify, action: signOut },
  ]);
}
const coverFlow = async () => {
  const albums = await library.albums();
  const playing = albums.findIndex((a) => a.title === player.song?.album);
  if (!albums.length) return note('Cover Flow', 'Save some albums and they will show up here.');
  return { kind: 'flow', title: 'Cover Flow', items: albums, index: playing < 0 ? Math.floor(albums.length / 2) : playing };
};
const arts = [];
// The 2001 menu lists the library directly; by 2007 it had moved under Music.
const mainMenu = () => menu('iPod', [
  { ...playlists, hidden: isClassic },
  { ...artists, hidden: isClassic },
  { ...songList, hidden: isClassic },
  { label: 'Music', more: true, hidden: () => !isClassic(), action: musicMenu },
  { label: 'Settings', more: true, action: settingsMenu },
  { ...about, hidden: isClassic },
  { label: 'Shuffle Songs', hidden: () => !isClassic(), action: shuffleAll },
  { label: 'Now Playing', more: true, hidden: () => !player.song, action: nowPlaying },
  spotifySignIn,
], { art: arts });
const visible = (screen) => screen.items.filter((i) => !i.hidden?.());

/* Drawing: each screen builds a page once, then paint() updates it in place */
function build(screen) {
  const page = el('div', { className: `page ${screen.kind}` });
  screen.page = page;
  if (screen.kind === 'menu') {
    screen.list = el('ul', { className: 'list' });
    screen.thumb = el('i');
    screen.bar = el('div', { className: 'bar' }, screen.thumb);
    page.append(screen.list, screen.bar);
    page.classList.toggle('tall', screen.items.some((i) => i.art));
    if (screen.art) {
      page.classList.add('split');
      screen.peek = cover('');
      page.append(el('div', { className: 'peek' }, screen.peek));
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
    const items = visible(s), row = rowHeight(s.page);
    s.index = clamp(s.index, 0, Math.max(0, items.length - 1));
    const height = $('stage').getBoundingClientRect().height, fit = Math.max(1, Math.floor(height / row + .02));
    s.first = clamp(s.first, Math.max(0, s.index - fit + 1), s.index);
    s.first = Math.min(s.first, Math.max(0, items.length - fit));
    // Only the rows on screen exist, so a library of thousands scrolls the same.
    s.list.replaceChildren(...items.slice(s.first, s.first + fit).map((item, i) => {
      const text = el('span', { textContent: item.label });
      if (item.sub) text.append(el('small', { textContent: item.sub }));
      const li = el('li', { className: s.first + i === s.index ? 'on' : '' }, ...(item.art ? [cover(item.art)] : []), text);
      if (item.value) li.append(el('em', { textContent: item.value() }));
      else if (item.song ? item.song.id === player.song?.id : item.more) li.append(el('em', { innerHTML: item.song ? ICONS.speaker : ICONS.more }));
      li.onclick = () => { s.index = s.first + i; select(); };
      return li;
    }));
    const scrolls = items.length > fit;
    s.list.classList.toggle('scrolls', scrolls);
    s.bar.hidden = !scrolls;
    s.thumb.style.cssText = `top:${s.first / items.length * 100}%;height:${fit / items.length * 100}%`;
    if (s.peek) {
      const src = s.art[s.index % s.art.length];
      s.peek.hidden = !src;
      if (src && s.peek.getAttribute('src') !== src) s.peek.src = src;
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
      img.style.transform = d ? `translateX(${side * (50 + Math.abs(d) * 24)}%) translateZ(-60px) rotateY(${-side * 62}deg)` : 'none';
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
    s.scrub ||= player.fixedVolume === true; // no volume control there, so the wheel scrubs
    const volume = performance.now() < s.volumeUntil, at = player.position();
    s.page.classList.toggle('scrub', s.scrub && !volume);
    n.left.textContent = volume ? 'Vol' : clock(at);
    n.right.textContent = volume ? `${Math.round(player.volume * 100)}%` : `-${clock(song.duration - at)}`;
    n.fill.style.width = `${(volume ? player.volume : at / song.duration) * 100}%`;
    announce(`${song.title}, ${song.artist}`);
  },
  note() {},
};
const rowHeight = (page) => {
  const probe = el('div');
  probe.style.cssText = 'position:absolute;visibility:hidden;height:var(--row)';
  page.append(probe);
  const h = probe.getBoundingClientRect().height;
  probe.remove();
  return h || 40;
};
let announced;
function announce(text) { if (text && text !== announced) $('live').textContent = announced = text; }

const ICONS = {
  more: '<svg viewBox="0 0 6 10"><path d="M0 0h2l4 5-4 5H0l4-5z"/></svg>',
  speaker: '<svg viewBox="0 0 12 10"><path d="M0 3h3l3-3v10L3 7H0zM8 2h1v6H8zM10 0h1v10h-1z"/></svg>',
  play: '<svg viewBox="0 0 12 14"><path d="M0 0l12 7-12 7z"/></svg>',
  pause: '<svg viewBox="0 0 12 14"><path d="M0 0h4v14H0zM8 0h4v14H8z"/></svg>',
  shuffle: '<svg viewBox="0 0 18 14"><path d="M0 2h5l6 8h3V7l4 4-4 4v-3h-4L4 4H0zM0 12h4l2-2.6-1.3-1.700L3 10H0zM8 5.500L10 2h4v-3l4 4-4 4V4h-3L9.3 7z"/></svg>',
};
function paintTop() {
  const s = top();
  $('title').textContent = opening ? 'Loading…' : s.title;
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
  const action = s.kind === 'flow' ? () => albumMenu(s.items[s.index]) : visible(s)[s.index].action;
  opening = true;
  const slow = setTimeout(paintTop, 150);
  try {
    const next = await action();
    opening = false;
    if (next && top() === s) push(next); else paintTop();
  } catch (error) {
    console.error(error);
    opening = false;
    if (top() === s) push(note('Music unavailable', error instanceof Problem ? error.message : 'That could not be loaded. Press MENU to go back, then try again.'));
    else paintTop();
  } finally { clearTimeout(slow); }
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
    if (s.kind === 'menu' && visible(s)[s.index].song) return select();
    if (opening) return;
    opening = true;
    try {
      if (s.kind === 'flow') player.play(await songsOf(s.items[s.index]));
      const next = s.kind === 'flow' ? nowPlaying() : await shuffleAll();
      opening = false;
      push(next);
    } catch (error) {
      opening = false;
      push(note('Music unavailable', error instanceof Problem ? error.message : 'That could not be loaded. Try again.'));
    }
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
player.addEventListener('problem', (e) => { if (top()?.title !== 'Spotify') push(note('Spotify', e.detail)); });
for (const type of ['pointerup', 'keydown']) addEventListener(type, () => player.unlock?.(), true);
setInterval(() => { if (top()?.kind === 'now') paintTop(); }, 250);

/* Start */
player.shuffle = settings.shuffle === true;
player.repeat = settings.repeat;
player.volume = settings.volume;
applySettings();
stack.push(mainMenu());
show();
if (signInProblem) push(note('Spotify', signInProblem));
library.albums().then((albums) => { arts.push(...albums.map((a) => a.art).filter(Boolean)); paintTop(); }).catch(console.error);
// Snap the original's LCD pixels to whole display pixels, or its grid shimmers.
function fitLcd() {
  const dots = devicePixelRatio || 1, exact = $('device').offsetWidth * .655 / 160 * dots, size = Math.max(1, Math.round(exact));
  const root = document.documentElement.style;
  root.setProperty('--lcd', `${size / dots}px`);
  root.setProperty('--gap', size >= 3 ? `${1 / dots}px` : '0px');
}
fitLcd();
new ResizeObserver(fitLcd).observe($('device'));
new ResizeObserver(paintTop).observe($('stage'));
document.fonts?.ready.then(paintTop);
