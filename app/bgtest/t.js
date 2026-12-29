const {chromium}=require('playwright'),path=require('path'),{execFileSync}=require('child_process');
const EXT=path.resolve('../assets/extension'),sleep=(t)=>new Promise(r=>setTimeout(r,t));
const shot=(n)=>{try{execFileSync('powershell',['-ExecutionPolicy','Bypass','-File',process.env.SHOT,path.resolve(n)])}catch(e){console.log('shot',e.message)}};
const fs=require('fs');require('https').createServer({key:fs.readFileSync('k.pem'),cert:fs.readFileSync('c.pem')},(q,r)=>{const u=q.url.split('?')[0],f={'/watch':'page.html','/v.mp4':'v.mp4','/a.mp4':'a.mp4','/ad.mp4':'ad.mp4'}[u];if(!f){r.statusCode=404;return r.end()}r.setHeader('Content-Type',f.endsWith('html')?'text/html':'video/mp4');fs.createReadStream(f).pipe(r)}).listen(8443,'127.0.0.1');
(async()=>{const c=await chromium.launchPersistentContext(path.resolve('prof'),{headless:false,args:['--ignore-certificate-errors','--host-resolver-rules=MAP www.youtube.com:443 127.0.0.1:8443, MAP * ~NOTFOUND, EXCLUDE 127.0.0.1','--disable-extensions-except='+EXT,'--load-extension='+EXT],viewport:null,ignoreDefaultArgs:['--disable-backgrounding-occluded-windows','--disable-renderer-backgrounding','--disable-background-timer-throttling']});
 const pg=await c.newPage();let pop=null,t0=0,closed=0;c.on('page',p=>{pop=p;console.log('popup khuli',Date.now()-t0);p.on('close',()=>{closed=Date.now();console.log('popup band',closed-t0)})});
 await pg.goto('https://www.youtube.com/watch?v=aaaaaaaaaaa');await sleep(1500);await pg.mouse.move(300,200);await sleep(800);
 // app ki /info yahan asli YouTube na chherre: block pehle se yaad
 const sw=c.serviceWorkers()[0]||await c.waitForEvent('serviceworker');await sw.evaluate(()=>chrome.storage.local.set({ytBlock:Date.now()}));
 await pg.locator('.nxg-btn').first().click();await pg.waitForSelector('.nxg-q',{timeout:15000});
 t0=Date.now();await pg.locator('.nxg-q',{hasText:'720p'}).click();
 for(let i=0;i<4;i++){await sleep(700);shot('s'+i+'.png')}
 for(let i=0;i<150&&!closed;i++){await sleep(1000);if(pop&&!closed&&i%3===0)try{console.log(Date.now()-t0,await pop.evaluate(()=>{const v=document.querySelector('video');return 'asli visibility='+Object.getOwnPropertyDescriptor(Document.prototype,'visibilityState').get.call(document)+' t='+v.currentTime.toFixed(0)+' rate='+v.playbackRate+' paused='+v.paused+' btn='+document.querySelectorAll('.nxg-btn').length+' '+document.title}))}catch(e){console.log('x',e.message.split('\n')[0])}if(i===4)shot('mid.png')}
 console.log('kul sec',(closed-t0)/1000);await sleep(4000);await c.close();process.exit(closed?0:1)})().catch(e=>{console.log('GHALTI',e);process.exit(1)});
