// The two little demos. Without JavaScript the page is complete, only still.
const root = document.documentElement;
const all = (s) => [...document.querySelectorAll(s)];

const drain = document.getElementById('drain');
const note = document.querySelector('.nt');
drain.addEventListener('click', () => {
  const low = root.classList.toggle('is-low');
  drain.setAttribute('aria-pressed', low);
  drain.textContent = low ? drain.dataset.on : drain.dataset.off;
  if (low) note.replaceChildren(document.getElementById('note').content.cloneNode(true));
});

const swatches = all('[role="radio"]');
function pick(b) {
  root.dataset.accent = b.dataset.accent;
  swatches.forEach((x) => { x.setAttribute('aria-checked', x === b); x.tabIndex = x === b ? 0 : -1; });
}
swatches.forEach((b, i) => {
  b.tabIndex = i ? -1 : 0;
  b.addEventListener('click', () => pick(b));
  b.addEventListener('keydown', (e) => {
    const step = { ArrowRight: 1, ArrowDown: 1, ArrowLeft: -1, ArrowUp: -1 }[e.key];
    if (!step) return;
    e.preventDefault();
    const next = swatches[(i + step + swatches.length) % swatches.length];
    pick(next); next.focus();
  });
});

const views = all('[data-view]');
views.forEach((b) => b.addEventListener('click', () => {
  root.classList.toggle('show-rings', b.dataset.view === 'rings');
  views.forEach((x) => x.setAttribute('aria-pressed', x === b));
}));
