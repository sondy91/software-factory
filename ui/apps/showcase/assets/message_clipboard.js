// Local clipboard only; hosts register this object as the MessageClipboard hook.
export const MessageClipboard = {
  mounted() {
    this._messageGeneration = 0
    this._messageAlive = true
    this._messageTimer = null
    this._messageClick = async (event) => {
      const button = event.target.closest('[data-copy-message]')
      if (!button || !this.el.contains(button)) return
      const generation = ++this._messageGeneration
      clearTimeout(this._messageTimer)
      const source = this.el.querySelector('[data-message-source]')
      const feedback = this.el.querySelector('[data-message-feedback]')
      const current = () => this._messageAlive && generation === this._messageGeneration
      const manual = () => {
        if (!current()) return
        feedback.textContent = 'Copy unavailable. Select the message text and copy it manually.'
        this.el.dataset.copyState = 'error'
      }
      if (!source || !feedback || !globalThis.navigator?.clipboard?.writeText) {
        if (feedback) manual()
        return
      }
      const text = source.value
      try {
        await globalThis.navigator.clipboard.writeText(text)
        if (!current()) return
        feedback.textContent = 'Message copied.'
        this.el.dataset.copyState = 'copied'
        this._messageTimer = setTimeout(() => {
          if (current()) { feedback.textContent = ''; delete this.el.dataset.copyState }
        }, 3000)
      } catch (_) { manual() }
    }
    this.el.addEventListener('click', this._messageClick)
  },
  updated() {
    ++this._messageGeneration
    clearTimeout(this._messageTimer)
    const feedback = this.el.querySelector('[data-message-feedback]')
    if (feedback) feedback.textContent = ''
    delete this.el.dataset.copyState
  },
  destroyed() {
    this._messageAlive = false
    ++this._messageGeneration
    clearTimeout(this._messageTimer)
    this.el.removeEventListener('click', this._messageClick)
  }
}
