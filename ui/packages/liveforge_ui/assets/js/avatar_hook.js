// The image owns only its failed/loading visibility; LiveView owns src and markup.
export const AvatarImage = {
  mounted() {
    this.source = this.el.getAttribute('src');
    this.onError = () => { this.el.hidden = true; };
    this.onLoad = () => { this.el.hidden = false; };
    this.el.addEventListener('error', this.onError);
    this.el.addEventListener('load', this.onLoad);
    this.checkImage();
  },
  checkImage() { this.el.hidden = !this.el.complete || this.el.naturalWidth === 0; },
  updated() {
    const src = this.el.getAttribute('src');
    if(src !== this.source) { this.source=src; this.el.hidden=true; }
    this.checkImage();
  },
  destroyed() {
    this.el.removeEventListener('error', this.onError);
    this.el.removeEventListener('load', this.onLoad);
  }
};
