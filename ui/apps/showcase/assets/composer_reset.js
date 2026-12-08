export const ComposerReset = {
  mounted() {
    this.capture = () => { this.submitted = this.el.querySelector('textarea').value; };
    this.el.addEventListener('submit', this.capture);
    this.handleEvent('foundation:composer-clear', payload => {
      const input = this.el.querySelector('textarea');
      if(payload.id === this.el.id && input.value === this.submitted) { this.el.reset(); input.value = ''; }
    });
  },
  destroyed() { this.el.removeEventListener('submit', this.capture); }
};
