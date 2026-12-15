// On Wayland, Electron can report zero when only the pen's position changed.
// The previous pressure still applies until the next sample or tip release.
(() => {
  const active = new Map();
  const options = {capture: true, passive: true};

  function onPen(event) {
    if (event.pointerType !== 'pen' || !event.isTrusted) return;
    const id = event.pointerId;
    if (event.type === 'pointerup' || event.type === 'pointercancel' ||
        !(event.buttons & 33)) { // Neither tip nor eraser in contact.
      active.delete(id);
      return;
    }
    if (event.type === 'pointerdown') {
      active.set(id, {pointermove: event.pressure, pointerrawupdate: event.pressure});
      return;
    }
    const stroke = active.get(id);
    if (!stroke) return;

    // Raw events can arrive before a batch of older pointermove samples.
    // Keep the streams separate so later pressure can't bleed backwards.
    let pressure = stroke[event.type];
    function update(sample) {
      if (sample.pressure > 0) pressure = sample.pressure;
      else if (sample.pressure === 0 && pressure > 0 && (sample.buttons & 33)) {
        Object.defineProperty(sample, 'pressure', {value: pressure, configurable: true});
      }
    }
    for (const sample of event.getCoalescedEvents?.() ?? []) update(sample);
    update(event);
    stroke[event.type] = pressure;
  }

  for (const type of ['pointerdown', 'pointermove', 'pointerrawupdate', 'pointerup', 'pointercancel']) {
    window.addEventListener(type, onPen, options);
  }
  window.addEventListener('blur', () => active.clear());
})();
