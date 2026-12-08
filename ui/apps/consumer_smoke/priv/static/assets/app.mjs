import {Hooks} from '/liveforge-ui/hooks.mjs';
const {Socket}=window.Phoenix,{LiveSocket}=window.LiveView;
const liveSocket=new LiveSocket('/live',Socket,{hooks:Hooks,params:{_csrf_token:document.querySelector('meta[name=csrf-token]').content}});liveSocket.connect();window.liveSocket=liveSocket;
