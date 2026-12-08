import {PetalContextMenu} from '@petal';

// Add a button activation path to Petal's existing keyboard and dismissal logic.
export const DropdownMenu = {
  ...PetalContextMenu,
  inTrigger(target) {
    return !this.trigger()?.disabled && PetalContextMenu.inTrigger.call(this, target);
  },
  isOutside(target) {
    return !this.trigger()?.contains(target) && PetalContextMenu.isOutside.call(this, target);
  },
  mounted() {
    PetalContextMenu.mounted.call(this);
    this.activateDropdown = (event) => {
      const trigger=this.trigger();
      if (!trigger || trigger.disabled || !trigger.contains(event.target)) return;
      if (this.open) return this.close({restoreFocus: true});
      const box = this.trigger().getBoundingClientRect();
      this.openAt(box.left, box.bottom, {focusFirst: true});
    };
    this.activateKey = (event) => {
      const trigger=this.trigger();
      if (!trigger || trigger.disabled || !trigger.contains(event.target)) return;
      if (event.key !== 'ArrowDown' && event.key !== 'ArrowUp') return;
      event.preventDefault();
      const box=trigger.getBoundingClientRect();
      this.openAt(box.left, box.bottom, {focusFirst: true});
      if(event.key==='ArrowUp')this.items().at(-1)?.focus();
    };
    this.el.addEventListener('click', this.activateDropdown);
    this.el.addEventListener('keydown', this.activateKey);
  },
  updated() {
    if(this.trigger()?.disabled && this.open)this.close();
    PetalContextMenu.updated.call(this);
    this.trigger()?.setAttribute('aria-expanded', String(this.open));
  },
  destroyed() {
    this.el.removeEventListener('click', this.activateDropdown);
    this.el.removeEventListener('keydown', this.activateKey);
    PetalContextMenu.destroyed.call(this);
  }
};

// Escape dismisses the hint until the current hover/focus interaction ends.
export const Tooltip = {
  mounted() {
    this.onEscape = event => {
      if (event.key === 'Escape' && this.el.matches(':hover, :focus-within')) this.el.classList.add('interactive-tooltip--dismissed');
    };
    this.onLeave = () => {
      if (!this.el.contains(document.activeElement)) this.el.classList.remove('interactive-tooltip--dismissed');
    };
    this.onBlur = event => {
      if (!this.el.contains(event.relatedTarget) && !this.el.matches(':hover')) this.el.classList.remove('interactive-tooltip--dismissed');
    };
    document.addEventListener('keydown', this.onEscape);
    this.el.addEventListener('pointerleave', this.onLeave);
    this.el.addEventListener('focusout', this.onBlur);
  },
  destroyed() {
    document.removeEventListener('keydown', this.onEscape);
    this.el.removeEventListener('pointerleave', this.onLeave);
    this.el.removeEventListener('focusout', this.onBlur);
  }
};
