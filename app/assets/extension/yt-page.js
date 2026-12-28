// YouTube page ke andar (page ki apni duniya). IDM jaisa: YouTube se alag se kuch nahi poochte, jo video data
// Chrome khud player ko de raha hai wohi jama karte hain. Sirf tab jab user ne Download dabaya ho (#nxcap=id.height).
(() => {
  const say = (o, tr) => postMessage({ __nx: 1, ...o }, location.origin, tr || []);
  const player = () => document.getElementById('movie_player') || document.getElementById('shorts-player');
  const resp = () => { try { return player().getPlayerResponse(); } catch (e) { return null; } };

  // Extension poochti hai: is video ki kaun si qualities hain?
  addEventListener('message', (e) => {
    if (e.source !== window || !e.data || e.data.__nxq !== 1) return;
    const r = resp(), d = (r && r.videoDetails) || {}, s = (r && r.streamingData) || {};
    const by = {};
    for (const f of s.adaptiveFormats || []) if (/avc1/.test(f.mimeType || '') && f.height) {
      const h = Math.min(f.height, f.width || f.height); // khari video: 1080x1920 = 1080p
      by[h] = Math.max(by[h] || 0, +f.contentLength || 0);
    }
    const au = Math.max(0, ...(s.adaptiveFormats || []).filter((f) => f.itag === 140).map((f) => +f.contentLength || 0));
    say({ t: 'opts', id: d.videoId || '', title: d.title || '', len: +d.lengthSeconds || 0, live: !!(d.isLive || d.isUpcoming), drm: !!s.licenseInfos,
      ok: !!r && (r.playabilityStatus || {}).status === 'OK', audio: au,
      q: Object.keys(by).map(Number).sort((a, b) => b - a).map((h) => ({ h, size: by[h] ? by[h] + au : 0 })) });
  });

  const m = /^#nxcap=(\d+)\.(\d+)$/.exec(location.hash);
  if (!m) return;
  const H = +m[2];
  const Q = { 144: 'tiny', 240: 'small', 360: 'medium', 480: 'large', 720: 'hd720', 1080: 'hd1080' }[H] || (H ? 'hd1080' : 'tiny');

  // H.264 + AAC: har player mein chalne wali MP4 bane
  const no = (t) => /av01|vp0?9|vp8|opus|vorbis/i.test(t || '');
  for (const C of [window.MediaSource, window.ManagedMediaSource]) if (C) { const o = C.isTypeSupported.bind(C); C.isTypeSupported = (t) => !no(t) && o(t); }
  const mc = navigator.mediaCapabilities;
  if (mc && mc.decodingInfo) {
    const o = mc.decodingInfo.bind(mc);
    mc.decodingInfo = (c) => (no((c.video || {}).contentType) || no((c.audio || {}).contentType)) ? Promise.resolve({ supported: false, smooth: false, powerEfficient: false }) : o(c);
  }

  let armed = false, main = null, vid = '', len = 0, tries = 0, done = false, busy = false, wait = 0, lastT = -1, lastMove = Date.now(), pct = 0;
  const groups = [], out = []; // out: app ko jane wale tukre
  const add = MediaSource.prototype.addSourceBuffer, app = SourceBuffer.prototype.appendBuffer;
  MediaSource.prototype.addSourceBuffer = function (t) {
    const sb = add.call(this, t);
    if (armed) {
      let g = groups.find((x) => x.ms === this);
      if (!g) groups.push(g = { ms: this, q: [], init: { v: 0, a: 0 } });
      sb.__nx = { g, k: /^video/.test(t) ? 'v' : 'a' };
    }
    return sb;
  };
  SourceBuffer.prototype.appendBuffer = function (d) {
    const x = this.__nx;
    if (x && !done) {
      const u = d instanceof ArrayBuffer ? new Uint8Array(d) : new Uint8Array(d.buffer, d.byteOffset, d.byteLength);
      if ((u[4] === 0x66 && u[5] === 0x74 && u[6] === 0x79 && u[7] === 0x70) || (u[0] === 0x1a && u[1] === 0x45)) x.g.init[x.k]++;
      const c = u.slice();
      (x.g === main ? out : x.g.q).push({ k: x.k, u: c });
      if (x.g === main) wait += c.length;
    }
    return app.call(this, d);
  };

  // YouTube quality / awaz / raftaar yaad rakhta hai: user ki apni settings kaam ke baad wapas wahi
  const keep = {};
  const mine = (k) => /^yt-player/.test(k);
  try { for (const k of Object.keys(localStorage)) if (mine(k)) keep[k] = localStorage.getItem(k); } catch (e) {}
  function putBack() {
    try {
      for (const k of Object.keys(localStorage)) if (mine(k) && !(k in keep)) localStorage.removeItem(k);
      for (const k in keep) if (localStorage.getItem(k) !== keep[k]) localStorage.setItem(k, keep[k]);
    } catch (e) {}
  }
  addEventListener('pagehide', putBack);

  function fail(s) { if (!done) { done = true; say({ t: 'err', e: s }); } }
  function restart() {
    if (++tries > 3) return fail('YouTube player ne quality qabool nahi ki. Koi aur quality chunein.');
    const p = player();
    main = null; groups.length = 0; out.length = 0; wait = 0; armed = true; lastMove = Date.now();
    try { p.setPlaybackQualityRange(Q, Q); } catch (e) {}
    p.loadVideoById({ videoId: vid, startSeconds: 0 });
    try { p.setPlaybackQualityRange(Q, Q); } catch (e) {}
  }

  // 1 MB ke tukre, ek ke baad ek (pehla pohanch jaye to agla)
  let acked = true, reset = true;
  function push() {
    if (!acked || !main) return;
    if (!out.length) { if (busy) { busy = false; } return; }
    const k = out[0].k, part = []; let n = 0;
    while (out.length && out[0].k === k && n < 1048576) { const c = out.shift().u; part.push(c); n += c.length; }
    const b = new Uint8Array(n); let at = 0;
    for (const c of part) { b.set(c, at); at += c.length; }
    wait -= n; acked = false; busy = true;
    say({ t: 'data', k, reset, b: b.buffer }, [b.buffer]); reset = false;
  }
  addEventListener('message', (e) => {
    if (e.source !== window || !e.data || e.data.__nxa !== 1) return;
    if (e.data.t === 'go') begin();
    if (e.data.t === 'ack') { acked = true; push(); }
    if (e.data.t === 'stop') { done = true; armed = false; out.length = 0; const v = document.querySelector('video'); if (v) v.pause(); putBack(); }
  });

  function begin() {
    // Chhoti window kisi aur ke peeche ho to bhi YouTube video chalata rahe
    try {
      Object.defineProperty(document, 'hidden', { get: () => false }); Object.defineProperty(document, 'visibilityState', { get: () => 'visible' });
      addEventListener('visibilitychange', (e) => e.stopImmediatePropagation(), true);
    } catch (e) {}
    const t0 = Date.now();
    let t = 0, ran = 0;
    const tick = () => {
      if (done) return clearInterval(t);
      if (Date.now() - ran < 200) return;
      ran = Date.now();
      const p = player(), v = document.querySelector('video');
      if (!vid) {
        const r = resp(), st = r && r.playabilityStatus;
        if (!p || !p.loadVideoById || !r || !r.videoDetails) { if (Date.now() - t0 > 45000) fail('YouTube ka page nahi khula'); return; }
        if (st && st.status !== 'OK') return fail('YouTube: ' + (st.reason || st.status));
        if (r.videoDetails.isLive || !+r.videoDetails.lengthSeconds) return fail('Live video is tareeqe se nahi utarti');
        if ((r.streamingData || {}).licenseInfos) return fail('Is video par copy lock (DRM) hai');
        vid = r.videoDetails.videoId; len = +r.videoDetails.lengthSeconds;
        return restart();
      }
      if (!v) return;
      v.muted = true;
      const ad = !!p.classList && p.classList.contains('ad-showing');
      const g = groups.filter((x) => isFinite(x.ms.duration) && Math.abs(x.ms.duration - len) <= 2).pop();
      if (g && !ad && g !== main) { // ishtihar ka data nahi, sirf asal video
        main = g; out.length = 0; wait = 0; reset = true;
        for (const c of g.q) { out.push(c); wait += c.u.length; }
        g.q = [];
      }
      if (main && main.init.v > 1) return restart(); // beech mein quality badal gayi: saaf naye sire se
      if (v.paused && !v.ended) v.play().catch(() => {});
      if (v.currentTime !== lastT) { lastT = v.currentTime; lastMove = Date.now(); }
      if (Date.now() - lastMove > 90000) return fail('Video ruk gayi, YouTube se data nahi aa raha. Net dekh kar dobara karein.');
      if (ad || !main) { v.playbackRate = 1; say({ t: 'stat', p: 0, ad }); return; }
      const end = v.buffered.length ? v.buffered.end(v.buffered.length - 1) : 0, ahead = end - v.currentTime;
      v.playbackRate = wait > 41943040 ? 1 : ahead > 20 ? 16 : ahead > 8 ? 8 : 2;
      pct = Math.max(pct, Math.min(1, end / main.ms.duration));
      push();
      if (end >= main.ms.duration - 0.35) {
        v.pause();
        if (!out.length && acked) { done = true; armed = false; say({ t: 'end' }); }
        return;
      }
      say({ t: 'stat', p: pct, ad: false });
    };
    t = setInterval(tick, 300);
    addEventListener('timeupdate', tick, true); // window peeche ho to Chrome timer sust kar deta hai, ye nahi
  }
  say({ t: 'ready' });
})();
