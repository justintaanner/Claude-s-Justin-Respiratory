const STEP = 18; // degrees of travel per click

// Turns drags around the ring into steps, and still presses into button taps.
export function attachWheel(ring, { onStep, onPress, onHold }) {
  let drag = null, lastPointer = 0;
  const select = ring.querySelector('#select');
  const centre = () => { const r = ring.getBoundingClientRect(); return [r.left + r.width / 2, r.top + r.height / 2, r.width / 2]; };
  const angle = (e) => { const [x, y] = centre(); return Math.atan2(e.clientY - y, e.clientX - x) * 180 / Math.PI; };

  function zone(e) {
    const [x, y, r] = centre(), dx = e.clientX - x, dy = e.clientY - y, d = Math.hypot(dx, dy) / r;
    if (d < select.offsetWidth / ring.offsetWidth * 1.08) return 'select';
    if (d > 1.05) return null;
    return Math.abs(dx) > Math.abs(dy) ? (dx > 0 ? 'next' : 'prev') : (dy > 0 ? 'play' : 'menu');
  }
  function release() {
    clearTimeout(drag?.timer);
    clearInterval(drag?.repeat);
    drag = null;
  }

  ring.addEventListener('mousedown', (e) => e.preventDefault());
  ring.addEventListener('contextmenu', (e) => e.preventDefault());
  ring.addEventListener('pointerdown', (e) => {
    if (drag || e.button) return;
    const at = zone(e);
    if (!at) return;
    try { ring.setPointerCapture(e.pointerId); } catch { /* pointer already gone */ }
    const d = drag = { id: e.pointerId, at, last: angle(e), travel: 0, carry: 0, moved: false, held: false, time: 0 };
    d.timer = setTimeout(() => {
      d.held = onHold(at, true);
      if (d.held && at !== 'menu') d.repeat = setInterval(() => onHold(at, false), 200);
    }, 550);
  });
  ring.addEventListener('pointermove', (e) => {
    if (!drag || e.pointerId !== drag.id || drag.at === 'select' || drag.held) return;
    const now = angle(e);
    const delta = ((now - drag.last + 540) % 360) - 180;
    drag.last = now;
    drag.travel += delta;
    if (!drag.moved) {
      if (Math.abs(drag.travel) < 9) return;
      drag.moved = true;
      clearTimeout(drag.timer);
      drag.carry = drag.travel;
    } else drag.carry += delta;
    const steps = Math.trunc(drag.carry / STEP);
    if (!steps) return;
    drag.carry -= steps * STEP;
    const quick = e.timeStamp - drag.time < 30 * Math.abs(steps);
    drag.time = e.timeStamp;
    onStep(steps, quick);
  });
  ring.addEventListener('pointerup', (e) => {
    if (!drag || e.pointerId !== drag.id) return;
    const { at, moved, held } = drag;
    release();
    lastPointer = performance.now();
    if (!moved && !held && zone(e) === at) onPress(at);
  });
  ring.addEventListener('pointercancel', release);
  // Keyboard and screen-reader activation arrives as a click with no pointer before it.
  ring.addEventListener('click', (e) => {
    const button = e.target.closest('button');
    if (button && performance.now() - lastPointer > 500) onPress(button.id);
  });
}
