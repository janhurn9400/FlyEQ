// FlyEQ landing — small, dependency-free motion. Progressive enhancement only:
// the page is fully usable with JS off, and honours prefers-reduced-motion.
(() => {
  'use strict';
  const reduce = window.matchMedia('(prefers-reduced-motion: reduce)').matches;
  const fine = window.matchMedia('(pointer: fine)').matches;

  // Nav gains a glass background once scrolled.
  const nav = document.getElementById('nav');
  const onScroll = () => nav && nav.classList.toggle('scrolled', window.scrollY > 8);
  onScroll();
  window.addEventListener('scroll', onScroll, { passive: true });

  // Reveal on scroll.
  const revealers = document.querySelectorAll('.reveal');
  if (reduce || !('IntersectionObserver' in window)) {
    revealers.forEach((el) => el.classList.add('is-visible'));
  } else {
    const io = new IntersectionObserver(
      (entries) => {
        for (const e of entries) {
          if (e.isIntersecting) {
            e.target.classList.add('is-visible');
            io.unobserve(e.target);
          }
        }
      },
      { threshold: 0.14, rootMargin: '0px 0px -8% 0px' },
    );
    revealers.forEach((el) => io.observe(el));
  }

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
      for (const l of layers) {
        l.el.style.translate = `${cx * l.depth}px ${cy * l.depth}px`;
      }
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
      const mx = e.clientX - r.left - r.width / 2;
      const my = e.clientY - r.top - r.height / 2;
      btn.style.setProperty('--tx', `${mx * 0.18}px`);
      btn.style.setProperty('--ty', `${my * 0.28}px`);
    });
    btn.addEventListener('pointerleave', () => {
      btn.style.setProperty('--tx', '0px');
      btn.style.setProperty('--ty', '0px');
    });
  });
})();
