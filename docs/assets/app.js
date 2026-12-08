// NexGrab web downloader - sirf NexGrab server se baat karta hai, koi video GitHub par nahi.
(function(){
  var SERVER = 'https://nexgrab-api-n28k.onrender.com';
  var $ = function(id){return document.getElementById(id)};
  var inp=$('url'), go=$('go'), msg=$('msg'), res=$('result');
  if(!inp) return;
  function say(t,err){msg.textContent=t;msg.className='msg'+(err?' err':'')}
  function pick(t){var m=t.match(/https?:\/\/[^\s<>"]+/);return m?m[0]:''}
  $('paste').onclick=function(){
    if(navigator.clipboard&&navigator.clipboard.readText){navigator.clipboard.readText().then(function(t){inp.value=pick(t)||t.trim();grab()}).catch(function(){inp.focus()})}else inp.focus()
  };
  inp.addEventListener('keydown',function(e){if(e.key==='Enter')grab()});
  go.onclick=grab;
  function grab(){
    var u=pick(inp.value);
    if(!u){say('Sahi link paste karein (https:// se shuru) / Paste a valid link',true);return}
    go.disabled=true;res.style.display='none';
    say(/\.onion\//i.test(u)?'Tor network se video dhoond rahe hain... (thora waqt lagta hai)':'Video ki details nikal rahe hain...');
    fetch(SERVER+'/api/info?url='+encodeURIComponent(u)).then(function(r){return r.json().then(function(j){return{ok:r.ok,j:j}})})
    .then(function(x){
      go.disabled=false;
      if(!x.ok){say(x.j.detail||'Yeh link download nahi ho saka',true);return}
      var d=x.j;
      $('thumb').src=d.thumbnail||'assets/logo-192.png';
      $('title').textContent=d.title||'Video';
      $('meta').textContent=[d.platform,d.uploader,d.duration].filter(Boolean).join(' • ');
      var q=$('q');q.innerHTML='';
      (d.qualities||[]).forEach(function(o){
        var a=document.createElement('a');
        a.href=SERVER+'/api/download?url='+encodeURIComponent(u)+'&q='+encodeURIComponent(o.id);
        a.rel='nofollow';a.textContent='⬇ '+o.label+(o.size?' ('+o.size+')':'');
        a.onclick=function(){say('Download shuru ho raha hai... server par file tayyar hone mein thora waqt lag sakta hai.')};
        q.appendChild(a)
      });
      res.style.display='flex';say('');
    }).catch(function(){go.disabled=false;say('Server se rabta nahi hua. 1 minute baad dobara try karein.',true)})
  }
  var p=new URLSearchParams(location.search).get('url');if(p){inp.value=p;grab()}
})();
