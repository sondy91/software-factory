// Automatic activation follows the ARIA tabs keyboard pattern.
export const ChoiceTabs = {
  mounted() {
    this.serverSelected = this.el.dataset.selected;
    this.current = this.serverSelected;
    this.onClick = e => {
      const tab = e.target.closest('[role="tab"]');
      if (tab && tab.closest('.choice-tabs') === this.el && !tab.disabled) this.select(tab, true);
    };
    this.onKeydown = e => {
      const tab = e.target.closest('[role="tab"]');
      if (!tab || tab.closest('.choice-tabs') !== this.el || tab.disabled) return;
      const tabs = this.tabs();
      const index = tabs.indexOf(tab);
      let next;
      if (e.key === 'ArrowRight') next = tabs[(index + 1) % tabs.length];
      else if (e.key === 'ArrowLeft') next = tabs[(index - 1 + tabs.length) % tabs.length];
      else if (e.key === 'Home') next = tabs[0];
      else if (e.key === 'End') next = tabs[tabs.length - 1];
      else return;
      e.preventDefault();
      if (next) { this.select(next, true); next.focus(); }
    };
    this.el.addEventListener('click', this.onClick);
    this.el.addEventListener('keydown', this.onKeydown);
  },
  updated() {
    const server = this.el.dataset.selected;
    const desired = server !== this.serverSelected ? server : this.current;
    this.serverSelected = server;
    const tab = this.tabs().find(t => t.dataset.tabValue === desired);
    const fallback = tab || this.tabs()[0];
    if (fallback) this.select(fallback, false);
    else {
      this.current = undefined;
      this.el.querySelectorAll('[role="tab"]').forEach(item => {
        if(item.closest('.choice-tabs') !== this.el)return;
        item.setAttribute('aria-selected', 'false');item.tabIndex=-1;
        const panel=document.getElementById(item.getAttribute('aria-controls'));if(panel)panel.hidden=true;
      });
    }
  },
  destroyed() {
    this.el.removeEventListener('click', this.onClick);
    this.el.removeEventListener('keydown', this.onKeydown);
  },
  tabs() { return Array.from(this.el.querySelectorAll('[role="tab"]')).filter(t => !t.disabled && t.closest('.choice-tabs') === this.el); },
  select(tab, notify) {
    const changed = this.current !== tab.dataset.tabValue;
    this.current = tab.dataset.tabValue;
    this.el.querySelectorAll('[role="tab"]').forEach(item => {
      if (item.closest('.choice-tabs') !== this.el) return;
      const active = item === tab;
      item.setAttribute('aria-selected', String(active));
      item.tabIndex = active ? 0 : -1;
      const panel = document.getElementById(item.getAttribute('aria-controls'));
      if (panel) panel.hidden = !active;
    });
    if (notify && changed && this.el.dataset.onChange) this.pushEvent(this.el.dataset.onChange, {value: this.current});
  }
};
