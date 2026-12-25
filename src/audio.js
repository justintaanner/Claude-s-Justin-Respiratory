// One shared AudioContext, created on first use because browsers need a tap first.
let ctx;
export function audio() {
  if (!ctx) {
    // On iPhone this keeps music audible with the silent switch on.
    try { navigator.audioSession.type = 'playback'; } catch { /* not supported */ }
    ctx = new (window.AudioContext || window.webkitAudioContext)();
  }
  if (ctx.state !== 'running') ctx.resume().catch(() => {});
  return ctx;
}

export function tick() {
  const c = audio();
  if (c.state !== 'running') return;
  const osc = c.createOscillator(), gain = c.createGain(), t = c.currentTime;
  osc.type = 'square';
  osc.frequency.value = 1900;
  gain.gain.setValueAtTime(.05, t);
  gain.gain.exponentialRampToValueAtTime(.0001, t + .012);
  osc.connect(gain).connect(c.destination);
  osc.start(t);
  osc.stop(t + .015);
}
