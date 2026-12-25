import { audio } from './audio.js';

// Queue handling shared by every player. A new source (Spotify, say) extends
// Player and supplies the four output methods at the bottom of this class.
export class Player extends EventTarget {
  source = []; order = []; at = 0; playing = false; shuffle = false; repeat = 'Off'; volume = .7;

  get song() { return this.order[this.at] ?? null; }
  changed() { this.dispatchEvent(new Event('change')); }

  play(songs, index = 0) {
    this.source = songs;
    this.arrange(songs[index]);
    this.start(0);
  }
  arrange(current) {
    if (!current) return;
    if (this.shuffle) {
      const rest = this.source.filter((s) => s !== current);
      for (let i = rest.length - 1; i > 0; i--) {
        const j = Math.floor(Math.random() * (i + 1));
        [rest[i], rest[j]] = [rest[j], rest[i]];
      }
      this.order = [current, ...rest];
    } else this.order = [...this.source];
    this.at = this.order.indexOf(current);
  }
  setShuffle(on) { this.shuffle = on; this.arrange(this.song); this.changed(); }
  setRepeat(mode) { this.repeat = mode; this.changed(); }
  setVolume(v) { this.volume = Math.min(1, Math.max(0, v)); this.outputVolume(this.volume); this.changed(); }

  start(from) { this.playing = true; this.outputPlay(this.song, from); this.changed(); }
  toggle() {
    if (!this.song) return;
    if (!this.playing) return this.start(this.position());
    this.outputPause();
    this.playing = false;
    this.changed();
  }
  seek(to) {
    if (!this.song) return;
    const t = Math.min(this.song.duration - .5, Math.max(0, to));
    if (this.playing) this.start(t);
    else { this.outputPark(t); this.changed(); }
  }
  next(ended = false) {
    if (!this.song) return;
    if (ended && this.repeat === 'One') return this.start(0);
    if (this.at < this.order.length - 1) this.at++;
    else if (this.repeat === 'All') this.at = 0;
    else { this.outputPause(); this.outputPark(0); this.playing = false; this.at = 0; return this.changed(); }
    this.skipTo();
  }
  prev() {
    if (!this.song) return;
    if (this.position() < 3 && this.at > 0) this.at--;
    this.skipTo();
  }
  skipTo() { if (this.playing) this.start(0); else { this.outputPark(0); this.changed(); } }

  position() { return 0; }          // seconds into the current song
  outputPlay(_song, _from) {}
  outputPause() {}
  outputPark(_position) {}          // move while paused
  outputVolume(_volume) {}
}

// Plays the sample library by composing each song from its seed.
export class SamplePlayer extends Player {
  offset = 0; started = 0; run = null;

  position() {
    const t = this.run ? this.offset + audio().currentTime - this.started : this.offset;
    return Math.min(this.song?.duration ?? 0, Math.max(0, t));
  }
  outputPlay(song, from) {
    this.halt();
    const c = audio(), out = c.createGain(), { bpm } = song.tune, step = 60 / bpm / 4;
    out.gain.value = this.volume * .5;
    out.connect(c.destination);
    this.offset = from;
    this.started = c.currentTime + .05;
    let n = Math.ceil(from / step);
    const total = song.tune.bars * 16;
    const schedule = () => {
      // Look well ahead: background tabs only run timers about once a second.
      while (n < total && this.started + n * step - from < c.currentTime + 1.5) {
        playStep(c, out, song.tune, n, Math.max(c.currentTime, this.started + n * step - from), step);
        n++;
      }
      if (this.position() >= song.duration) this.next(true);
    };
    this.run = { out, timer: setInterval(schedule, 100) };
    schedule();
  }
  outputPause() { this.offset = this.position(); this.halt(); }
  outputPark(t) { this.halt(); this.offset = t; }
  outputVolume(v) { this.run?.out.gain.setTargetAtTime(v * .5, audio().currentTime, .02); }
  halt() {
    if (!this.run) return;
    clearInterval(this.run.timer);
    this.run.out.disconnect();
    this.run = null;
  }
}

const hz = (note) => 440 * 2 ** ((note - 69) / 12);
const chance = (seed, n) => { const x = Math.sin(seed * 127.1 + n * 311.7) * 43758.5453; return x - Math.floor(x); };
const PROGRESSIONS = [[0, 5, 3, 4], [0, 3, 4, 3], [0, 4, 5, 3], [5, 3, 0, 4]];
let noise;

function voice(c, out, type, note, at, length, level, cutoff = 2400) {
  const osc = c.createOscillator(), filter = c.createBiquadFilter(), gain = c.createGain();
  osc.type = type;
  osc.frequency.value = hz(note);
  filter.frequency.value = cutoff;
  gain.gain.setValueAtTime(0, at);
  gain.gain.linearRampToValueAtTime(level, at + .012);
  gain.gain.exponentialRampToValueAtTime(.0005, at + length);
  osc.connect(filter).connect(gain).connect(out);
  osc.start(at);
  osc.stop(at + length + .02);
}
function hit(c, out, at, length, level, cutoff) {
  if (!noise) {
    noise = c.createBuffer(1, c.sampleRate / 4, c.sampleRate);
    const d = noise.getChannelData(0);
    for (let i = 0; i < d.length; i++) d[i] = Math.random() * 2 - 1;
  }
  const src = c.createBufferSource(), filter = c.createBiquadFilter(), gain = c.createGain();
  src.buffer = noise;
  filter.type = 'highpass';
  filter.frequency.value = cutoff;
  gain.gain.setValueAtTime(level, at);
  gain.gain.exponentialRampToValueAtTime(.0005, at + length);
  src.connect(filter).connect(gain).connect(out);
  src.start(at);
  src.stop(at + length);
}

function playStep(c, out, { seed, root, minor, wave, bpm, bars }, n, at, step) {
  const scale = minor ? [0, 2, 3, 5, 7, 8, 10] : [0, 2, 4, 5, 7, 9, 11];
  const note = (degree) => root + scale[((degree % 7) + 7) % 7] + 12 * Math.floor(degree / 7);
  const bar = Math.floor(n / 16), s = n % 16;
  const chord = PROGRESSIONS[seed % PROGRESSIONS.length][bar % 4];
  const drums = bar >= 4 && bar < bars - 2, melody = bar >= 2 && bar % 16 < 14;
  const lead = wave === 'square' || wave === 'sawtooth' ? .075 : .2;

  if (s === 0) for (const d of [0, 2, 4]) voice(c, out, 'triangle', note(chord + d) + 12, at, step * 15, .09, 1200);
  if (s % 8 === 0 || (s === 6 && bpm > 100)) voice(c, out, 'triangle', note(chord) - 12, at, step * 5, .32, 700);
  // The tune repeats every four bars, with a varied second half.
  const m = (bar % 8 < 6 ? (bar % 2) * 16 : 32) + s;
  if (melody && s % 2 === 0 && chance(seed, m) > .42) {
    voice(c, out, wave, note(chord + [0, 2, 4, 5, 7, 4][Math.floor(chance(seed + 1, m) * 6)]) + 24, at, step * 3.5, lead);
  }
  if (!drums) return;
  if (s === 0 || s === 8 || (bpm > 112 && s % 4 === 0)) {
    const osc = c.createOscillator(), gain = c.createGain();
    osc.frequency.setValueAtTime(130, at);
    osc.frequency.exponentialRampToValueAtTime(42, at + .12);
    gain.gain.setValueAtTime(.5, at);
    gain.gain.exponentialRampToValueAtTime(.0005, at + .22);
    osc.connect(gain).connect(out);
    osc.start(at);
    osc.stop(at + .24);
  }
  if (s === 4 || s === 12) hit(c, out, at, .14, .16, 1500);
  if (s % 4 === 2 || (bpm > 100 && s % 2 === 0)) hit(c, out, at, .04, .06, 7000);
}
