// NexGrab web - ek box: link khud pehchano, server se qualities, download. Light / dark theme.
(function () {
  var SERVER = 'https://nexgrab-api-n28k.onrender.com';
  var $ = function (id) { return document.getElementById(id); };

  // ---- theme
  var tb = $('theme');
  if (tb) tb.onclick = function () {
    var t = document.documentElement.dataset.theme === 'light' ? 'dark' : 'light';
    document.documentElement.dataset.theme = t;
    try { localStorage.setItem('nx-theme', t); } catch (e) {}
  };

  var inp = $('url'), go = $('go'), msg = $('msg'), res = $('result'), plat = $('plat'), hint = $('hint');
  if (!inp) return;

  var SITES = [
    [/youtu\.?be/i, '▶️', 'YouTube'], [/instagram\.com/i, '📸', 'Instagram'], [/tiktok\.com/i, '🎵', 'TikTok'],
    [/facebook\.com|fb\.watch/i, '📘', 'Facebook'], [/(^|\.)x\.com|twitter\.com/i, '✖️', 'X'],
    [/pinterest\.|pin\.it/i, '📌', 'Pinterest'], [/vimeo\.com/i, '🎬', 'Vimeo'], [/reddit\.com|redd\.it/i, '👽', 'Reddit'],
    [/\.onion(\/|$)/i, '🧅', 'Tor (.onion)'], [/\.(mp4|mkv|webm|mp3|m4a|zip|rar|7z|iso|apk|exe|pdf)(\?|$)/i, '📄', 'Seedhi file']
  ];
  var HINT = hint ? hint.innerHTML : '';
  function pick(t) { var m = (t || '').match(/https?:\/\/[^\s<>"]+/); return m ? m[0] : ''; }
  function detect() {
    var u = pick(inp.value), s = null;
    if (u) for (var i = 0; i < SITES.length; i++) { var h = u.replace(/^https?:\/\//, ''); if (SITES[i][0].test(h)) { s = SITES[i]; break; } }
    plat.textContent = s ? s[1] : '🔗';
    if (hint) hint.innerHTML = u ? (s ? '<b>' + s[2] + '</b> ka link pehchana ✓' : 'Link mil gaya ✓ - koshish karte hain') : HINT;
  }
  function say(t, kind) {
    msg.className = 'msg' + (kind === 'err' ? ' err' : '');
    msg.innerHTML = '';
    if (!t) return;
    if (kind === 'load') { var s = document.createElement('span'); s.className = 'spin'; msg.appendChild(s); }
    msg.appendChild(document.createTextNode(t));
  }
  $('paste').onclick = function () {
    if (navigator.clipboard && navigator.clipboard.readText) {
      navigator.clipboard.readText().then(function (t) { inp.value = pick(t) || t.trim(); detect(); grab(); }).catch(function () { inp.focus(); });
    } else inp.focus();
  };
  inp.addEventListener('input', detect);
  inp.addEventListener('keydown', function (e) { if (e.key === 'Enter') grab(); });
  go.onclick = grab;

  function grab() {
    var u = pick(inp.value);
    detect();
    if (!u) { say('Link paste karein (https:// se shuru hota hai)', 'err'); return; }
    go.disabled = true; res.hidden = true;
    say(/\.onion(\/|$)/i.test(u) ? 'Tor se dhoond rahe hain... (thora waqt lagta hai)' : 'Video dhoond rahe hain...', 'load');
    fetch(SERVER + '/api/info?url=' + encodeURIComponent(u))
      .then(function (r) { return r.json().then(function (j) { return { ok: r.ok, j: j }; }); })
      .then(function (x) {
        go.disabled = false;
        if (!x.ok) { say(x.j.detail || 'Ye link download nahi ho saka', 'err'); return; }
        var d = x.j;
        $('thumb').src = d.thumbnail || 'assets/logo-192.png';
        $('title').textContent = d.title || 'Video';
        $('meta').textContent = [d.platform, d.uploader, d.duration].filter(Boolean).join(' · ');
        var q = $('q'); q.innerHTML = '';
        (d.qualities || []).forEach(function (o) {
          var a = document.createElement('a');
          var audio = /mp3|audio|m4a/i.test(o.id + ' ' + o.label);
          a.className = audio ? 'aud' : '';
          a.href = SERVER + '/api/download?url=' + encodeURIComponent(u) + '&q=' + encodeURIComponent(o.id);
          a.rel = 'nofollow';
          a.textContent = (audio ? '♪ ' : '⬇ ') + o.label + ' ';
          if (o.size) { var sm = document.createElement('small'); sm.textContent = o.size; a.appendChild(sm); }
          a.onclick = function () { say('Download shuru... lambi video mein server ko file tayyar karne mein thora waqt lagta hai.', 'load'); };
          q.appendChild(a);
        });
        res.hidden = false; say('');
      })
      .catch(function () { go.disabled = false; say('Server se rabta nahi hua. 1 minute baad dobara try karein.', 'err'); });
  }
  var p = new URLSearchParams(location.search).get('url');
  if (p) { inp.value = p; grab(); } else detect();
})();
