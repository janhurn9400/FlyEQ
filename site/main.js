// FlyEQ landing — small, dependency-free motion. Everything here is progressive
// enhancement: the page is fully usable with JS off, and honours reduced motion.
(() => {
  'use strict';
  const reduce = window.matchMedia('(prefers-reduced-motion: reduce)').matches;

  // Nav gains a glass background once the page is scrolled.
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
      { threshold: 0.12, rootMargin: '0px 0px -8% 0px' },
    );
    revealers.forEach((el) => io.observe(el));
  }

  // Subtle pointer parallax on the hero: the glass blob and the aura drift a
  // little toward the cursor. Skipped for reduced motion and touch.
  if (!reduce && window.matchMedia('(pointer: fine)').matches) {
    const blob = document.getElementById('blob');
    const blobs = document.querySelectorAll('.aura-blob');
    let tx = 0, ty = 0, cx = 0, cy = 0, raf = 0;

    const onMove = (e) => {
      const nx = e.clientX / window.innerWidth - 0.5;
      const ny = e.clientY / window.innerHeight - 0.5;
      tx = nx;
      ty = ny;
      if (!raf) raf = requestAnimationFrame(tick);
    };

    const tick = () => {
      raf = 0;
      // ease toward the target (critically-damped feel)
      cx += (tx - cx) * 0.08;
      cy += (ty - cy) * 0.08;
      if (blob) blob.style.transform = `translate(${cx * 22}px, ${cy * 22}px)`;
      blobs.forEach((b, i) => {
        const depth = 10 + i * 6;
        b.style.setProperty('--px', `${cx * depth}px`);
        b.style.setProperty('--py', `${cy * depth}px`);
        b.style.translate = `${cx * depth}px ${cy * depth}px`;
      });
      if (Math.abs(tx - cx) > 0.001 || Math.abs(ty - cy) > 0.001) raf = requestAnimationFrame(tick);
    };

    window.addEventListener('pointermove', onMove, { passive: true });
  }
})();
