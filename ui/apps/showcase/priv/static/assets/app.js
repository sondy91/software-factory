const {Socket}=window.Phoenix;
const {LiveSocket}=window.LiveView;
const Hooks = {...window.LiveforgePetalHooks, ...window.LiveforgeHooks};
const liveSocket=new LiveSocket('/live',Socket,{hooks:Hooks,params:{_csrf_token:document.querySelector('meta[name=csrf-token]').content}});
liveSocket.connect();window.liveSocket=liveSocket;
window.addEventListener('phx:page-loading-stop',()=>{document.querySelector('#connection')?.replaceChildren('● Live')});
setInterval(()=>{const e=document.querySelector('#connection');if(e)e.textContent=liveSocket.isConnected()?'● Live':'◌ Reconnecting'},1000);
