import { Player } from './player.js';

// Sign-in uses PKCE, so there is no secret: the client ID is public by design.
const CLIENT_ID = 'cfb739f134c84604a4786be1dc111b18';
const SCOPES = 'streaming user-read-email user-read-private user-library-read playlist-read-private playlist-read-collaborative user-read-playback-state user-modify-playback-state';
const MAX_ALBUMS = 500, MAX_SONGS = 1000, MAX_QUEUE = 100;

/* ---------- Sign-in ---------- */
const KEY = 'wheelhouse-spotify', PENDING = 'wheelhouse-signin';
const read = (key) => { try { return JSON.parse(localStorage.getItem(key)); } catch { return null; } };
const write = (key, value) => { try { value ? localStorage.setItem(key, JSON.stringify(value)) : localStorage.removeItem(key); } catch { /* storage unavailable */ } };
let session = read(KEY);

export const signedIn = () => Boolean(session?.refresh);
export const canSignIn = () => self === top && isSecureContext;
// Must match a Redirect URI in the Spotify dashboard exactly.
export const redirectUri = () => location.origin + location.pathname.replace(/index\.html$/, '');

const base64url = (bytes) => btoa(String.fromCharCode(...bytes)).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
const random = () => base64url(crypto.getRandomValues(new Uint8Array(48)));

export async function signIn() {
  const verifier = random(), state = random();
  write(PENDING, { verifier, state });
  const challenge = base64url(new Uint8Array(await crypto.subtle.digest('SHA-256', new TextEncoder().encode(verifier))));
  location.assign('https://accounts.spotify.com/authorize?' + new URLSearchParams({
    client_id: CLIENT_ID, response_type: 'code', redirect_uri: redirectUri(), scope: SCOPES, state,
    code_challenge_method: 'S256', code_challenge: challenge,
  }));
}
export function signOut() { session = null; write(KEY, null); location.reload(); }

// Call once at startup. Returns a message if sign-in was attempted and failed.
export async function finishSignIn() {
  const query = new URLSearchParams(location.search);
  if (!query.has('code') && !query.has('error')) return null;
  history.replaceState(null, '', location.pathname);
  const pending = read(PENDING);
  write(PENDING, null);
  if (query.has('error')) return 'Sign-in was cancelled.';
  if (!pending || pending.state !== query.get('state')) return 'Sign-in could not be verified. Please try again.';
  try {
    await requestToken({ grant_type: 'authorization_code', code: query.get('code'), redirect_uri: redirectUri(), code_verifier: pending.verifier });
    return null;
  } catch { return 'Spotify did not accept the sign-in. Please try again.'; }
}
async function requestToken(fields) {
  const response = await fetch('https://accounts.spotify.com/api/token', { method: 'POST', body: new URLSearchParams({ client_id: CLIENT_ID, ...fields }) });
  const body = await response.json().catch(() => ({}));
  if (!response.ok) {
    if (body.error === 'invalid_grant') { session = null; write(KEY, null); }
    throw new Problem('Your Spotify sign-in has expired. Sign in again from Settings.');
  }
  session = { access: body.access_token, refresh: body.refresh_token ?? session?.refresh, expires: Date.now() + body.expires_in * 1000 };
  write(KEY, session);
}
let refreshing = null;
async function token(force = false) {
  if (!session) throw new Problem('Sign in to Spotify from Settings.');
  if (force || Date.now() > session.expires - 60000) {
    refreshing ??= requestToken({ grant_type: 'refresh_token', refresh_token: session.refresh }).finally(() => { refreshing = null; });
    await refreshing;
  }
  return session.access;
}

/* ---------- Web API ---------- */
// An error whose message is written for the person using the player.
export class Problem extends Error { constructor(message, status) { super(message); this.status = status; } }
const wait = (ms) => new Promise((done) => setTimeout(done, ms));

async function api(path, { method = 'GET', body } = {}, attempt = 0) {
  const url = path.startsWith('https:') ? path : 'https://api.spotify.com/v1' + path;
  const response = await fetch(url, {
    method, headers: { Authorization: `Bearer ${await token()}`, ...(body && { 'Content-Type': 'application/json' }) }, body: body && JSON.stringify(body),
  });
  if (response.ok) return response.json().catch(() => null); // player commands reply with no JSON
  if (response.status === 401 && attempt === 0) { await token(true); return api(path, { method, body }, 1); }
  if (response.status === 429) {
    const pause = Number(response.headers.get('Retry-After')) || 2;
    if (attempt < 2 && pause <= 5) { await wait(pause * 1000); return api(path, { method, body }, attempt + 1); }
    throw new Problem('Spotify is asking for a break. Try again in a few minutes.', 429);
  }
  const detail = await response.json().catch(() => null);
  throw new Problem(detail?.error?.message || `Spotify error ${response.status}.`, response.status);
}
async function pages(path, most) {
  const found = [];
  for (let url = path; url && found.length < most;) {
    const page = await api(url);
    found.push(...page.items.filter(Boolean));
    url = page.next;
  }
  return found.slice(0, most);
}

/* ---------- Library ---------- */
const picture = (images) => images?.find((i) => i.width >= 250 && i.width <= 400)?.url ?? images?.[0]?.url ?? '';
const isSong = (t) => t?.uri && !t.is_local && (t.type ?? 'track') === 'track';
const toSong = (t, album = t.album) => ({
  id: t.uri, title: t.name, artist: t.artists.map((a) => a.name).join(', '), album: album?.name ?? '', art: picture(album?.images),
  duration: t.duration_ms / 1000, link: t.external_urls?.spotify, lead: t.artists[0]?.name,
});
const once = (load) => { let result; return () => (result ??= load().catch((e) => { result = null; throw e; })); };
const byName = (key) => (a, b) => a[key].localeCompare(b[key]);

const albums = once(async () => (await pages('/me/albums?limit=50', MAX_ALBUMS)).map(({ album }) => ({
  id: album.uri, title: album.name, artist: album.artists.map((a) => a.name).join(', '), lead: album.artists[0]?.name, art: picture(album.images),
  songs: once(async () => {
    const first = album.tracks, rest = first?.next || !first ? await pages(first?.next ?? `/albums/${album.id}/tracks?limit=50`, 500) : [];
    return [...(first?.items ?? []), ...rest].filter(isSong).map((t) => toSong(t, album));
  }),
})).sort(byName('title')));

const songs = once(async () => (await pages('/me/tracks?limit=50', MAX_SONGS)).map((s) => s.track ?? s.item).filter(isSong).map((t) => toSong(t)).sort(byName('title')));

export const spotifyLibrary = {
  albums,
  songs,
  // Everyone with a saved album, plus anyone with a liked song.
  artists: once(async () => {
    const people = new Map();
    const shelf = (name) => people.get(name) ?? people.set(name, []).get(name);
    for (const album of await albums()) shelf(album.lead).push(album);
    for (const song of await songs()) {
      const shelved = shelf(song.lead);
      let album = shelved.find((a) => a.title === song.album);
      if (!album) shelved.push(album = { id: song.id, title: song.album, artist: song.lead, art: song.art, songs: [] });
      if (Array.isArray(album.songs)) album.songs.push(song);
    }
    return [...people].map(([name, list]) => ({ name, albums: list })).sort(byName('name'));
  }),
  playlists: once(async () => (await pages('/me/playlists?limit=50', 500)).map((p) => ({
    name: p.name,
    songs: once(async () => {
      try {
        return (await pages(`/playlists/${p.id}/items?limit=50`, MAX_SONGS)).map((i) => i.item ?? i.track).filter(isSong).map((t) => toSong(t));
      } catch (error) {
        if (error.status === 403 || error.status === 404) throw new Problem('Spotify only shares the songs in playlists you made or collaborate on.');
        throw error;
      }
    }),
  }))),
};

/* ---------- Player ---------- */
const iOS = /iPhone|iPad|iPod/.test(navigator.userAgent) || (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1);

// Plays in this page through Spotify's Web Playback SDK, or on any other
// Spotify Connect device. The queue lives here; Spotify is sent up to
// MAX_QUEUE songs at a time and then watched to see where it has got to.
export class SpotifyPlayer extends Player {
  base = 0; clock = 0;              // position, and when it was true
  here = null; device = null;       // this page's device, and the chosen one
  remote = { id: null, playing: false }; stale = true; settledAt = 0; sending = null;

  constructor() {
    super();
    this.ready = new Promise((resolve) => { this.becomeReady = resolve; });
    this.loadSdk();
    setInterval(() => {
      if (document.hidden || !this.playing) return;
      const over = this.song && this.position() >= this.song.duration;
      if (over || performance.now() - this.checked > 5000) this.refresh();
    }, 1000);
    document.addEventListener('visibilitychange', () => { if (!document.hidden) this.refresh(); });
    this.checked = 0;
    this.refresh();
  }
  loadSdk() {
    window.onSpotifyWebPlaybackSDKReady = () => {
      const sdk = this.sdk = new window.Spotify.Player({ name: 'iPod', volume: this.volume, getOAuthToken: (give) => token().then(give, (e) => this.problem(e)) });
      sdk.addListener('ready', ({ device_id }) => {
        this.here = { id: device_id, name: 'This iPod', fixed: iOS };
        this.device ??= this.here;
        if (this.device.name === this.here.name) this.device = this.here;
        this.becomeReady();
      });
      sdk.addListener('player_state_changed', () => { if (this.device === this.here) setTimeout(() => this.refresh(), 300); });
      sdk.addListener('autoplay_failed', () => this.problem(new Problem('Your browser blocked the sound. Press Play again.')));
      sdk.addListener('account_error', () => this.problem(new Problem('Spotify Premium is needed to play music here.')));
      sdk.addListener('initialization_error', () => this.problem(new Problem('This browser can’t play Spotify itself. Choose another device in Settings, under Play On.')));
      sdk.addListener('authentication_error', () => this.problem(new Problem('Spotify refused the sign-in. Sign out and in again from Settings.')));
      sdk.connect();
    };
    const script = document.createElement('script');
    script.src = 'https://sdk.scdn.co/spotify-player.js';
    script.onerror = () => this.problem(new Problem('Spotify’s player could not load. Check your connection.'));
    document.head.append(script);
  }
  // Browsers only allow sound that starts from a tap, so call this from one.
  unlock() { this.sdk?.activateElement?.(); }
  get fixedVolume() { return Boolean(this.device?.fixed); }

  async devices() {
    const others = (await api('/me/player/devices')).devices.filter((d) => d.id && !d.is_restricted && d.id !== this.here?.id);
    return [...(this.here ? [this.here] : []), ...others.map((d) => ({ id: d.id, name: d.name, fixed: d.supports_volume === false }))];
  }
  setDevice(device) {
    this.base = this.position();
    this.clock = performance.now();
    this.device = device;
    this.stale = true;
    if (this.playing) this.send();
    this.changed();
  }

  position() {
    const t = this.base + (this.playing ? (performance.now() - this.clock) / 1000 : 0);
    return Math.min(this.song?.duration ?? 0, Math.max(0, t));
  }
  arrange(current) { super.arrange(current); this.stale = true; }
  setShuffle(on) { const at = this.position(); super.setShuffle(on); if (this.playing && this.song) this.start(at); }
  setRepeat(mode) { super.setRepeat(mode); if (this.playing) this.sendRepeat().catch((e) => this.problem(e)); }

  outputPlay(_song, from) { this.base = from; this.clock = performance.now(); this.send(); }
  outputPause() { this.base = this.position(); this.send(true); }
  outputPark(position) { this.base = position; this.stale = true; }
  outputVolume(volume) {
    if (this.fixedVolume) return;
    if (this.device === this.here) return void this.sdk?.setVolume(volume);
    clearTimeout(this.volumeTimer);
    this.volumeTimer = setTimeout(() => api(`/me/player/volume?volume_percent=${Math.round(volume * 100)}&device_id=${this.device.id}`, { method: 'PUT' }).catch(() => {}), 250);
  }

  // Rapid skips and scrubs collapse into one request for wherever they ended.
  send(pausing = false) {
    clearTimeout(this.sending);
    this.settledAt = Infinity;
    this.sending = setTimeout(() => {
      const turn = this.turn = (this.turn ?? Promise.resolve()).then(() => this.deliver(pausing)).catch((e) => {
        if (this.playing) { this.base = this.position(); this.playing = false; }
        this.remote.playing = false;
        this.stale = true;
        this.problem(e);
        this.changed();
      }).finally(() => { if (this.turn === turn) this.settledAt = performance.now() + 2000; });
    }, 200);
  }
  async deliver(pausing) {
    if (!this.device) await Promise.race([this.ready, wait(8000)]);
    if (!this.device) throw new Problem('Spotify’s player didn’t start. Reload, or choose another device in Settings, under Play On.');
    const on = `device_id=${this.device.id}`, put = (path, body) => api(`/me/player/${path}`, { method: 'PUT', body });
    if (pausing) {
      if (this.remote.playing) await put(`pause?${on}`);
      this.remote.playing = false;
      return;
    }
    const song = this.song, ms = Math.round(this.position() * 1000);
    if (!this.stale && this.remote.id === song.id) {
      await put(`seek?position_ms=${ms}&${on}`);
      if (!this.remote.playing) await put(`play?${on}`);
    } else {
      this.stale = false;
      await put(`play?${on}`, { uris: this.order.slice(this.at, this.at + MAX_QUEUE).map((s) => s.id), position_ms: ms });
      // This player does its own shuffling.
      await put(`shuffle?state=false&${on}`).catch(() => {});
      await this.sendRepeat();
    }
    this.remote = { id: song.id, playing: true };
  }
  sendRepeat() { return api(`/me/player/repeat?state=${this.repeat === 'One' ? 'track' : 'off'}&device_id=${this.device.id}`, { method: 'PUT' }).catch(() => {}); }

  // Catch up with Spotify: songs move on by themselves, and other apps can take over.
  async refresh() {
    this.checked = performance.now();
    if (performance.now() < this.settledAt) return;
    const state = await api('/me/player').catch(() => undefined);
    if (state === undefined || performance.now() < this.settledAt) return;
    const wasPlaying = this.playing, over = this.song && this.position() >= this.song.duration - 1.5;
    const item = isSong(state?.item) ? state.item : null;
    if (!state?.is_playing && wasPlaying && over) return this.next(true);
    if (item) {
      const same = (s) => s.id === item.uri || s.id === item.linked_from?.uri;
      let index = this.order.findIndex((s, i) => i >= this.at && same(s));
      if (index < 0) index = this.order.findIndex(same);
      if (index < 0) { this.source = this.order = [toSong(item)]; index = 0; }
      this.at = index;
      this.remote = { id: this.song.id, playing: state.is_playing };
      this.stale = false;
      this.base = (state.progress_ms ?? 0) / 1000;
      this.clock = performance.now();
      const d = state.device;
      if (state.is_playing && d?.id && d.id !== this.device?.id) this.device = d.id === this.here?.id ? this.here : { id: d.id, name: d.name, fixed: d.supports_volume === false };
    } else if (wasPlaying) this.base = this.position();
    this.playing = Boolean(item && state.is_playing);
    this.changed();
  }
  problem(error) {
    console.error(error);
    let message = error instanceof Problem ? error.message : 'Spotify could not be reached. Check your connection.';
    if (error.status === 404) message = 'That device isn’t available. Open Spotify on it, or choose another in Settings, under Play On.';
    if (error.status === 403 && /premium/i.test(message)) message = 'Spotify Premium is needed to play music here.';
    this.dispatchEvent(new CustomEvent('problem', { detail: message }));
  }
}
