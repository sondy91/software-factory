// Small native-control adapters. Every listener is scoped and removed on teardown.
export const CopyAction = {
  mounted() {
    this.generation = 0; this.alive = true;
    this.click = async event => {
      const button = event.target.closest('[data-copy-action]');
      if (!button || button.disabled || !this.el.contains(button)) return;
      const version = ++this.generation;
      const source = this.el.querySelector('[data-copy-source]');
      const status = this.el.querySelector('[data-copy-status]');
      const fallback = this.el.querySelector('[data-copy-fallback]');
      const current = () => this.alive && this.el.isConnected && version === this.generation;
      try {
        if (!navigator.clipboard?.writeText) throw new Error('unavailable');
        await navigator.clipboard.writeText(source.value);
        if (current()) { status.textContent = 'Copied.'; fallback.hidden = true; }
      } catch (_) {
        if (current()) { status.textContent = 'Copy unavailable. Select the text below and copy manually.'; fallback.hidden = false; fallback.focus(); fallback.select(); }
      }
    };
    this.el.addEventListener('click', this.click);
  },
  updated() { ++this.generation; this.el.querySelector('[data-copy-status]').textContent = ''; this.el.querySelector('[data-copy-fallback]').hidden = true; },
  destroyed() { this.alive = false; ++this.generation; this.el.removeEventListener('click', this.click); }
};
export const MixedCheckbox = {
  mounted() { this.sync = () => { const input = this.el.querySelector('input[type=checkbox]'); if(input) input.indeterminate = this.el.dataset.mixed === 'true'; }; this.sync(); },
  updated() { this.sync(); }
};
export const NumberStepper = {
  mounted() {
    this.input = this.el.querySelector('input[type=number]');
    this.refresh = () => {
      const i = this.input, value = i.valueAsNumber;
      for (const button of this.el.querySelectorAll('[data-number-step]')) {
        const up = Number(button.dataset.numberStep) > 0;
        button.disabled = i.disabled || i.readOnly || (Number.isFinite(value) && (up ? i.max !== '' && value >= Number(i.max) : i.min !== '' && value <= Number(i.min)));
      }
    };
    this.click = event => {
      const button = event.target.closest('[data-number-step]');
      if (!button || !this.el.contains(button) || button.disabled || this.input.disabled || this.input.readOnly) return;
      try { Number(button.dataset.numberStep) > 0 ? this.input.stepUp() : this.input.stepDown(); }
      catch (_) { return; }
      this.input.dispatchEvent(new Event('input', {bubbles: true}));
      this.input.dispatchEvent(new Event('change', {bubbles: true})); this.refresh();
    };
    this.reset = () => queueMicrotask(() => { if(this.el.isConnected) this.refresh(); });
    this.form = this.input.form;
    this.form?.addEventListener('reset', this.reset);
    this.el.addEventListener('click', this.click); this.el.addEventListener('input', this.refresh); this.refresh();
  },
  updated() { this.input = this.el.querySelector('input[type=number]'); if(this.form !== this.input.form) { this.form?.removeEventListener('reset', this.reset); this.form = this.input.form; this.form?.addEventListener('reset', this.reset); } this.refresh(); },
  destroyed() { this.form?.removeEventListener('reset', this.reset); this.el.removeEventListener('click', this.click); this.el.removeEventListener('input', this.refresh); }
};
export const PasswordReveal = {
  mounted() {
    this.input = this.el.querySelector('input'); this.button = this.el.querySelector('[data-password-reveal]');
    this.hide = () => { this.input.type = 'password'; this.button.textContent = 'Show'; this.button.setAttribute('aria-label', 'Show password'); this.button.setAttribute('aria-pressed', 'false'); };
    this.click = event => { if(!event.target.closest('[data-password-reveal]') || this.input.disabled || this.button.disabled) return; const show = this.input.type === 'password'; this.input.type = show ? 'text' : 'password'; this.button.textContent = show ? 'Hide' : 'Show'; this.button.setAttribute('aria-label', show ? 'Hide password' : 'Show password'); this.button.setAttribute('aria-pressed', String(show)); };
    this.el.addEventListener('click', this.click); this.hide();
  },
  updated() { this.input = this.el.querySelector('input'); this.button = this.el.querySelector('[data-password-reveal]'); this.hide(); },
  destroyed() { this.hide(); this.el.removeEventListener('click', this.click); }
};
export const RovingToolbar = {
  mounted() {
    this.items = () => [...this.el.querySelectorAll('button:not(:disabled),a[href]:not([aria-disabled=true])')].filter(x => x.closest('[role=toolbar]') === this.el && !x.hidden);
    this.normalize = () => { const items = this.items(); const active = items.includes(document.activeElement) ? document.activeElement : items.find(x => x.tabIndex === 0) || items[0]; items.forEach(x => x.tabIndex = x === active ? 0 : -1); };
    this.focus = () => { this.normalize(); };
    this.key = event => {
      if(event.altKey || event.ctrlKey || event.metaKey || event.isComposing) return;
      const items = this.items(), current = items.indexOf(document.activeElement); if(current < 0) return;
      const vertical = this.el.getAttribute('aria-orientation') === 'vertical', rtl = getComputedStyle(this.el).direction === 'rtl';
      const next = vertical ? 'ArrowDown' : rtl ? 'ArrowLeft' : 'ArrowRight';
      const prev = vertical ? 'ArrowUp' : rtl ? 'ArrowRight' : 'ArrowLeft';
      let index;
      if(event.key === next) index = (current + 1) % items.length;
      else if(event.key === prev) index = (current - 1 + items.length) % items.length;
      else if(event.key === 'Home') index = 0;
      else if(event.key === 'End') index = items.length - 1;
      else return;
      event.preventDefault(); items[index].focus(); this.normalize();
    };
    this.el.addEventListener('keydown', this.key); this.el.addEventListener('focusin', this.focus); this.normalize();
  },
  updated() { this.normalize(); },
  destroyed() { this.el.removeEventListener('keydown', this.key); this.el.removeEventListener('focusin', this.focus); }
};
export const TagEntry = {
  mounted() {
    this.alive = true; this.pending = false;
    this.key = event => {
      const input = event.target.closest('[data-tag-entry]');
      if(!input || event.key !== 'Enter' || event.isComposing || event.keyCode === 229 || input.disabled || !this.el.dataset.addEvent) return;
      event.preventDefault(); const tag = input.value.trim(); if(!tag || this.pending) return;
      this.pending = true;
      const done = reply => { if(!this.alive) return; this.pending = false; if(reply?.accepted && input.value.trim() === tag) input.value = ''; };
      const payload = {tag};
      if(this.el.dataset.target) this.pushEventTo(this.el.dataset.target, this.el.dataset.addEvent, payload, done);
      else this.pushEvent(this.el.dataset.addEvent, payload, done);
    };
    this.el.addEventListener('keydown', this.key);
  },
  disconnected() { this.pending = false; },
  destroyed() { this.alive = false; this.el.removeEventListener('keydown', this.key); }
};
