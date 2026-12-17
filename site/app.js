// Copy buttons, the Factory Dark / Light switch and the terminal tabs. No dependencies, no tracking.
const root = document.documentElement;
const saved = localStorage.getItem("droidhud-site-theme");
const prefersLight = window.matchMedia("(prefers-color-scheme: light)").matches;
setTheme(saved || (prefersLight ? "light" : "dark"));

function setTheme(mode) {
  root.dataset.theme = mode;
  document.querySelector('meta[name="theme-color"]').content = mode === "light" ? "#F9F9F9" : "#020202";
  const shot = document.querySelector(".theme-shot");
  if (shot) shot.setAttribute("aria-label", `Compact HUD in the Factory ${mode === "light" ? "Light" : "Dark"} theme`);
}

document.querySelector(".mode").addEventListener("click", () => {
  const next = root.dataset.theme === "light" ? "dark" : "light";
  setTheme(next);
  localStorage.setItem("droidhud-site-theme", next);
});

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

document.querySelectorAll("[data-term]").forEach((btn) => {
  btn.addEventListener("click", () => {
    document.querySelectorAll("[data-term]").forEach((b) => b.setAttribute("aria-selected", String(b === btn)));
    document.querySelectorAll("[data-term-body]").forEach((body) => { body.hidden = body.dataset.termBody !== btn.dataset.term; });
  });
});
