window.LiveforgeHooks = {
  ...window.LiveforgeClipboardHooks,
  ...window.LiveforgeThemeHooks,
  InstructionForm: {
    mounted(){this.handleEvent('controls:instruction_ack',payload=>{if(payload.id===this.el.id)this.el.reset()})}
  },
  CodeBlock: {
    mounted(){
      this.copyGeneration=0;this.copyAlive=true;
      this.resetCopy=()=>{clearTimeout(this.timer);const feedback=this.el.querySelector('[data-copy-feedback]');if(feedback)feedback.textContent='';this.el.querySelectorAll('[data-copy-code]').forEach(button=>button.textContent='Copy code')};
      this.copy = async e => {
        const button=e.target.closest('[data-copy-code]');if(!button||!this.el.contains(button))return;
        const generation=++this.copyGeneration;clearTimeout(this.timer);
        const source=this.el.querySelector('[data-code-source]');
        const feedback=this.el.querySelector('[data-copy-feedback]');
        const current=()=>this.copyAlive&&this.el.isConnected&&generation===this.copyGeneration;
        try {
          if(!source||!feedback||!navigator.clipboard?.writeText)throw new Error('Clipboard unavailable');
          await navigator.clipboard.writeText(source.value);
          if(!current())return;
          feedback.textContent='Code copied.';button.textContent='Copied';
        } catch {if(!current())return;if(feedback)feedback.textContent='Copy unavailable. Select the source text and copy it manually.';button.textContent='Copy unavailable'}
        if(current())this.timer=setTimeout(()=>{if(current())this.resetCopy()},2500);
      };
      this.el.addEventListener('click',this.copy);
    },
    updated(){++this.copyGeneration;this.resetCopy()},
    destroyed(){this.copyAlive=false;++this.copyGeneration;this.el.removeEventListener('click',this.copy);clearTimeout(this.timer)}
  },
  Workspace: {
    mounted() {
      let savedTheme;try{savedTheme=localStorage.getItem('forge-theme')}catch(_){}
      this.el.dataset.theme = savedTheme==='light'?'light':'dark';
      window.LiveforgeTheme.restoreAccent(this.el);
      this.click = e => {if(e.target.closest('[data-theme-toggle]')){this.el.dataset.theme=this.el.dataset.theme==='dark'?'light':'dark';try{localStorage.setItem('forge-theme',this.el.dataset.theme)}catch(_){}}};
      this.el.addEventListener('click',this.click);
    },
    beforeUpdate(){this.theme=this.el.dataset.theme;this.accent=this.el.dataset.accent},
    updated(){this.el.dataset.theme=this.theme;window.LiveforgeTheme.applyAccent(this.el,this.accent)},
    destroyed(){this.el.removeEventListener('click',this.click)}
  },
  Approval: {
    mounted(){
      this.open=()=>{this.returnFocus=document.activeElement;this.el.showModal()};
      this.click=e=>{const b=e.target.closest('button');if(!b)return;if(b.dataset.decision){this.pushEvent(b.dataset.decision,{},()=>this.el.close())}else if(b.hasAttribute('data-close'))this.el.close()};
      this.closed=()=>this.returnFocus?.focus();
      this.el.addEventListener('forge:open',this.open);this.el.addEventListener('click',this.click);this.el.addEventListener('close',this.closed);
    },
    destroyed(){this.el.close();this.el.removeEventListener('forge:open',this.open);this.el.removeEventListener('click',this.click);this.el.removeEventListener('close',this.closed)}
  },
  LogTail: {
    mounted(){this.follow=true;this.scroll=()=>{this.follow=this.el.scrollHeight-this.el.scrollTop-this.el.clientHeight<48};this.el.addEventListener('scroll',this.scroll)},
    updated(){if(this.follow)this.el.scrollTop=this.el.scrollHeight},
    destroyed(){this.el.removeEventListener('scroll',this.scroll)}
  }
};
