// Copy buttons, the theme switcher and the terminal tabs. No dependencies, no tracking.
document.querySelectorAll("[data-copy]").forEach((btn) => {
  btn.addEventListener("click", async () => {
    try {
      await navigator.clipboard.writeText(btn.dataset.copy);
      btn.classList.add("done");
      setTimeout(() => btn.classList.remove("done"), 1400);
    } catch {
      window.prompt("Copy this command:", btn.dataset.copy);
    }
  });
});

const themeNames = ["Midnight Glass", "Phosphor", "Amber Terminal", "Synthwave", "Factory Orange", "Paper"];
const shot = document.querySelector(".theme-shot");
const tabs = [...document.querySelectorAll("[data-theme]")];
function selectTheme(i) {
  tabs.forEach((t, j) => t.setAttribute("aria-selected", String(i === j)));
  shot.dataset.index = String(i);
  shot.setAttribute("aria-label", `Compact HUD in the ${themeNames[i]} theme`);
}
tabs.forEach((t, i) => t.addEventListener("click", () => { selectTheme(i); stopCycle(); }));

// Cycle themes while the section is on screen, until someone picks one.
let cycle = null;
let current = 0;
let stopped = false;
const reduced = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
function stopCycle() { clearInterval(cycle); cycle = null; stopped = true; }
if (!reduced && "IntersectionObserver" in window) {
  new IntersectionObserver(([entry]) => {
    if (stopped) return;
    if (entry.isIntersecting && !cycle) {
      cycle = setInterval(() => { current = (current + 1) % tabs.length; selectTheme(current); }, 2600);
    } else if (!entry.isIntersecting && cycle) {
      clearInterval(cycle); cycle = null;
    }
  }, { threshold: 0.4 }).observe(shot);
}

document.querySelectorAll("[data-term]").forEach((btn) => {
  btn.addEventListener("click", () => {
    document.querySelectorAll("[data-term]").forEach((b) => b.setAttribute("aria-selected", String(b === btn)));
    document.querySelectorAll("[data-term-body]").forEach((body) => { body.hidden = body.dataset.termBody !== btn.dataset.term; });
  });
});
