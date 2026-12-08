// Keep this allowlist in sync with LiveforgeUI.Theme; theme_test.exs checks it.
export const ACCENT_KEYS = Object.freeze(["neutral", "mint", "violet", "crimson", "glacier", "emerald", "eclipse", "silver"]);
export const ACCENT_STORAGE_KEY = "forge-accent-v2"; // gitleaks:allow — browser storage key, not a credential
const lastHostAccents = new WeakMap();
export function normalizeAccent(value) {
  return ACCENT_KEYS.includes(value) ? value : "neutral";
}
export function readAccent() {
  try { return normalizeAccent(globalThis.localStorage.getItem(ACCENT_STORAGE_KEY)); }
  catch (_) { return "neutral"; }
}
export function applyAccent(host, value) {
  const accent = normalizeAccent(value);
  if (host) {
    host.dataset.accent = accent;
    lastHostAccents.set(host, accent);
    host.querySelectorAll?.("[data-accent-select]").forEach(select => { select.value = accent; });
  }
  return accent;
}
export function restoreAccent(host) {
  return applyAccent(host, readAccent());
}
export const ThemePicker = {
  mounted() {
    this.host = this.el.closest(".liveforge-ui");
    this.select = this.el.querySelector("[data-accent-select]");
    if (!this.host || !this.select) return;
    const current = this.host.dataset.accent;
    this.lastAccent = ACCENT_KEYS.includes(current) ? applyAccent(this.host, current) : restoreAccent(this.host);
    this.select.value = this.lastAccent;
    this.onAccentChange = () => {
      const accent = applyAccent(this.host, this.select.value);
      this.lastAccent = accent;
      this.select.value = accent;
      try { globalThis.localStorage.setItem(ACCENT_STORAGE_KEY, accent); } catch (_) {}
    };
    this.select.addEventListener("change", this.onAccentChange);
  },
  updated() {
    if (!this.host) return;
    const select = this.el.querySelector("[data-accent-select]");
    if (select !== this.select) {
      this.select?.removeEventListener("change", this.onAccentChange);
      this.select = select;
      this.select?.addEventListener("change", this.onAccentChange);
    }
    const current = this.host.dataset.accent;
    this.lastAccent = applyAccent(this.host, ACCENT_KEYS.includes(current) ? current : (lastHostAccents.get(this.host) || this.lastAccent));
    if (this.select) this.select.value = this.lastAccent;
  },
  destroyed() {
    this.select?.removeEventListener("change", this.onAccentChange);
  },
};
