import {PetalComboBox} from '@petal';

// Petal owns choice behavior. This adapter owns validation composition and
// request lifetime/error state; remote listbox and chip islands have one writer.
export const ComboBox = {
  ...PetalComboBox,
  mounted() {
    this.searchDisposed=false;
    this.searchDisconnected=false;
    this.searchPending=null;
    PetalComboBox.mounted.call(this);
    this.syncValidation();
  },
  updated() {
    const event=this.remoteEvent,target=this.remoteTarget;
    PetalComboBox.updated?.call(this);
    if(event!==this.remoteEvent || target!==this.remoteTarget || this.input?.disabled) this.cancelSearch();
    if(this.input?.disabled && this.isOpen)this.closePanel();
    this.setSearchBusy(Boolean(this.searchPending));
    this.syncValidation();
  },
  showError(message) {PetalComboBox.showError.call(this,message);this.syncValidation();},
  clearError() {PetalComboBox.clearError.call(this);this.syncValidation();},
  syncValidation() {
    const input=this.el.querySelector('.pc-combo-box__input');if(!input)return;
    const requiredError=this.el.querySelector('.pc-combo-box__error');
    const requiredInvalid=requiredError && !requiredError.hidden;
    const ids=(this.el.dataset.describedBy || '').split(/\s+/).filter(Boolean);
    if(requiredInvalid && requiredError.id)ids.push(requiredError.id);
    const merged=[...new Set(ids)].join(' ');
    if(merged)input.setAttribute('aria-describedby',merged);else input.removeAttribute('aria-describedby');
    if(this.el.dataset.invalid==='true'||requiredInvalid)input.setAttribute('aria-invalid','true');else input.removeAttribute('aria-invalid');
  },
  setSearchBusy(busy) {
    this.input?.setAttribute('aria-busy',String(busy));
    if(this.loadingRow)this.loadingRow.hidden=!busy;
  },
  setSearchFeedback(message='') {
    const status=this.el.querySelector('[data-choice-search-status]');
    if(status){status.textContent=message;status.hidden=!message;}
  },
  cancelSearch() {
    if(this.searchPending)clearTimeout(this.searchPending.timer);
    this.searchPending=null;
    this.setSearchBusy(false);
  },
  activeRequest(request) {
    return !this.searchDisposed && this.searchPending===request && request.seq===this.remoteSeq &&
      request.event===this.remoteEvent && request.target===this.remoteTarget && !this.input?.disabled;
  },
  remoteSearch() {
    if(this.searchDisposed || this.searchDisconnected || this.input?.disabled || !this.remoteEvent)return;
    this.cancelSearch();this.setSearchFeedback();
    const request={seq:this.remoteSeq,event:this.remoteEvent,target:this.remoteTarget};
    this.searchPending=request;this.setSearchBusy(true);
    const finish=(reply,transportError=false)=>{
      if(!this.activeRequest(request))return;
      clearTimeout(request.timer);this.searchPending=null;this.setSearchBusy(false);
      const error=transportError?'Search unavailable. Try again.':typeof reply?.error==='string'?reply.error.slice(0,200):null;
      if(error){
        this.renderRemoteResults([]);
        const empty=this.el.querySelector('[data-pc-combo-empty]');if(empty)empty.hidden=true;
        if(this.live)this.live.textContent='';
        this.setSearchFeedback(error);
        return;
      }
      const seen=new Set();
      const rows=(Array.isArray(reply?.results)?reply.results:[]).slice(0,100).filter(row=>{
        if(!row || !['string','number'].includes(typeof row.value) || !['string','number'].includes(typeof row.text))return false;
        const value=String(row.value);if(!value || value.length>120 || seen.has(value))return false;seen.add(value);return true;
      }).slice(0,50).map(row=>({value:String(row.value),text:String(row.text).slice(0,200)}));
      this.renderRemoteResults(rows);
    };
    const timeout=Number(this.el.dataset.searchTimeout)||8000;
    request.timer=setTimeout(()=>finish(null,true),Math.max(500,Math.min(timeout,60000)));
    const term=this.input.value.trim().slice(0,80);
    try {
      const promise=this.remoteTarget && typeof this.pushEventTo==='function'
        ?this.pushEventTo(this.remoteTarget,this.remoteEvent,term,reply=>finish(reply))
        :this.pushEvent(this.remoteEvent,term,reply=>finish(reply));
      promise?.catch?.(()=>finish(null,true));
    }catch{finish(null,true);}
  },
  closePanel() {this.cancelSearch();PetalComboBox.closePanel.call(this);},
  disconnected() {
    if(!this.remoteEvent)return;
    this.searchDisconnected=true;this.remoteSeq++;clearTimeout(this.remoteTimer);this.cancelSearch();
    this.setSearchFeedback('Connection lost. Search again after reconnecting.');
  },
  reconnected() {this.searchDisconnected=false;if(this.remoteEvent)this.setSearchFeedback();},
  destroyed() {
    this.searchDisposed=true;this.remoteSeq++;this.cancelSearch();
    PetalComboBox.destroyed.call(this);
  }
};
