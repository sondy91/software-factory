// Keep visual feedback immediate; LiveView owns the value and form submission.
export const RangeInput = {
  mounted() {
    this.onInput = event => {
      if(event.target === this.el.querySelector('input[type="range"]')) this.sync();
    };
    this.el.addEventListener('input', this.onInput);
    this.sync();
  },
  updated() { this.sync(); },
  sync() {
    const input=this.el.querySelector('input[type="range"]');
    if(!input)return;
    const min=Number(input.min),max=Number(input.max),value=Number(input.value);
    if(!Number.isFinite(value)||!Number.isFinite(min)||!Number.isFinite(max)||max<=min)return;
    const fill=Math.max(0,Math.min(100,(value-min)/(max-min)*100));
    input.style.setProperty('--range-fill',fill+'%');
    const output=this.el.querySelector('[data-range-value]');
    if(output)output.textContent=input.value;
  },
  destroyed() { this.el.removeEventListener('input',this.onInput); }
};
