// FlyEQ landing — optional motion enhancements only (hero parallax + magnetic
// buttons). The essential reveal + nav logic lives in an inline script in the
// <head>, so the page works even where this external file can't load. Guarded
// by prefers-reduced-motion and pointer: fine.
(() => {
  'use strict';
  const reduce = window.matchMedia('(prefers-reduced-motion: reduce)').matches;
  const fine = window.matchMedia('(pointer: fine)').matches;
  if (reduce || !fine) return;

  // Hero parallax: the EQ panel, status chip and blob drift at different depths.
  const layers = [
    { el: document.getElementById('eqPanel'), depth: 10 },
    { el: document.querySelector('.status-chip'), depth: 22 },
    { el: document.querySelector('.blob-float'), depth: 34 },
  ].filter((l) => l.el);
  if (layers.length) {
    let tx = 0, ty = 0, cx = 0, cy = 0, raf = 0;
    const tick = () => {
      raf = 0;
      cx += (tx - cx) * 0.08;
      cy += (ty - cy) * 0.08;
      for (const l of layers) l.el.style.translate = `${cx * l.depth}px ${cy * l.depth}px`;
      if (Math.abs(tx - cx) > 0.001 || Math.abs(ty - cy) > 0.001) raf = requestAnimationFrame(tick);
    };
    window.addEventListener(
      'pointermove',
      (e) => {
        tx = e.clientX / window.innerWidth - 0.5;
        ty = e.clientY / window.innerHeight - 0.5;
        if (!raf) raf = requestAnimationFrame(tick);
      },
      { passive: true },
    );
  }

  // Magnetic buttons: pull slightly toward the cursor.
  document.querySelectorAll('.btn').forEach((btn) => {
    btn.addEventListener('pointermove', (e) => {
      const r = btn.getBoundingClientRect();
      btn.style.setProperty('--tx', `${(e.clientX - r.left - r.width / 2) * 0.18}px`);
      btn.style.setProperty('--ty', `${(e.clientY - r.top - r.height / 2) * 0.28}px`);
    });
    btn.addEventListener('pointerleave', () => {
      btn.style.setProperty('--tx', '0px');
      btn.style.setProperty('--ty', '0px');
    });
  });
})();
