const {chromium}=require('playwright'),path=require('path'),{execFileSync}=require('child_process');
const EXT=path.resolve('../assets/extension'),sleep=(t)=>new Promise(r=>setTimeout(r,t));
const shot=(n)=>{try{execFileSync('powershell',['-ExecutionPolicy','Bypass','-File',process.env.SHOT,path.resolve(n)])}catch(e){console.log('shot',e.message)}};
(async()=>{const c=await chromium.launchPersistentContext(path.resolve('prof'),{headless:false,args:['--disable-extensions-except='+EXT,'--load-extension='+EXT],viewport:null,ignoreDefaultArgs:['--disable-backgrounding-occluded-windows','--disable-renderer-backgrounding','--disable-background-timer-throttling']});
 const ct={'/v.mp4':1,'/a.mp4':1,'/ad.mp4':1};
 await c.route('**/*',(r)=>{const u=new URL(r.request().url());if(u.hostname==='127.0.0.1')return r.continue();if(u.hostname!=='www.youtube.com')return r.abort();if(ct[u.pathname])return r.fulfill({path:'.'+u.pathname,contentType:'video/mp4'});if(u.pathname==='/watch')return r.fulfill({path:'page.html',contentType:'text/html'});r.fulfill({status:404,body:''})});
 const pg=await c.newPage();let pop=null,t0=0,closed=0;c.on('page',p=>{pop=p;console.log('popup khuli',Date.now()-t0);p.on('close',()=>{closed=Date.now();console.log('popup band',closed-t0)})});
 await pg.goto('https://www.youtube.com/watch?v=aaaaaaaaaaa');await sleep(1500);await pg.mouse.move(300,200);await sleep(800);
 // app ki /info yahan asli YouTube na chherre: block pehle se yaad
 const sw=c.serviceWorkers()[0]||await c.waitForEvent('serviceworker');await sw.evaluate(()=>chrome.storage.local.set({ytBlock:Date.now()}));
 await pg.locator('.nxg-btn').first().click();await pg.waitForSelector('.nxg-q',{timeout:15000});
 t0=Date.now();await pg.locator('.nxg-q',{hasText:'720p'}).click();
 for(let i=0;i<4;i++){await sleep(700);shot('s'+i+'.png')}
 for(let i=0;i<150&&!closed;i++){await sleep(1000);if(pop&&!closed&&i%3===0)try{console.log(Date.now()-t0,await pop.evaluate(()=>{const v=document.querySelector('video');return 'asli visibility='+Object.getOwnPropertyDescriptor(Document.prototype,'visibilityState').get.call(document)+' t='+v.currentTime.toFixed(0)+' rate='+v.playbackRate+' paused='+v.paused+' btn='+document.querySelectorAll('.nxg-btn').length+' '+document.title}))}catch(e){console.log('x',e.message.split('\n')[0])}if(i===4)shot('mid.png')}
 console.log('kul sec',(closed-t0)/1000);await sleep(4000);await c.close();process.exit(closed?0:1)})().catch(e=>{console.log('GHALTI',e);process.exit(1)});
