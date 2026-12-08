const fs=require('node:fs'),path=require('node:path');
const root=path.resolve(__dirname,'..'),out=path.join(root,'apps/consumer_smoke/priv/static/assets');fs.mkdirSync(out,{recursive:true});
for(const [pkg,file] of [['phoenix','phoenix.min.js'],['phoenix_live_view','phoenix_live_view.min.js']])fs.copyFileSync(path.join(root,'vendor',pkg,'priv/static',file),path.join(out,file));
fs.writeFileSync(path.join(out,'app.mjs'),`import {Hooks} from '/liveforge-ui/hooks.mjs';\nconst {Socket}=window.Phoenix,{LiveSocket}=window.LiveView;\nconst liveSocket=new LiveSocket('/live',Socket,{hooks:Hooks,params:{_csrf_token:document.querySelector('meta[name=csrf-token]').content}});liveSocket.connect();window.liveSocket=liveSocket;\n`);
console.log('Consumer loads CSS and hooks directly from the library static plug.');
