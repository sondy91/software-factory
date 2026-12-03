import {Hooks,restoreAccent,applyAccent} from '../../../packages/liveforge_ui/priv/static/hooks.mjs';
import {ComposerReset} from './composer_reset.js';
import {MessageClipboard} from './message_clipboard.js';
const {PetalChatComposer,PetalAlertDialog}=Hooks;
window.LiveforgeThemeHooks={ThemePicker:Hooks.ThemePicker};
window.LiveforgeTheme={restoreAccent,applyAccent};
window.LiveforgeClipboardHooks={MessageClipboard};
const Composer = {...PetalChatComposer,
  mounted(){
    PetalChatComposer.mounted.call(this);
    this.textarea.maxLength=500;
    this.imeGuard=e=>{if(e.isComposing||e.keyCode===229)e.stopImmediatePropagation()};
    this.textarea.addEventListener('keydown',this.imeGuard,true);
  },
  destroyed(){this.textarea?.removeEventListener('keydown',this.imeGuard,true);PetalChatComposer.destroyed.call(this)}
};
const ControlDialog = {...PetalAlertDialog,
  mounted(){
    PetalAlertDialog.mounted.call(this);
    this.handleEvent('controls:invalidate',payload=>{if(this.el.dataset.controlSession===payload.id&&this.el.open)this.requestClose()});
  }
};
window.LiveforgePetalHooks={...Hooks,ComposerReset,PetalChatComposer:Composer,PetalAlertDialog:ControlDialog};
