// NexGrab extension <-> NexGrab PC app (sirf is computer par, 127.0.0.1:47811)
const APP = 'http://127.0.0.1:47811';
const SITE = 'https://nexgrabapk.github.io/?url=';

async function call(path, body, ms) {
  const ac = new AbortController();
  const t = setTimeout(() => ac.abort(), ms || 30000);
  let r;
  try {
    r = await fetch(APP + path, {
      method: body ? 'POST' : 'GET',
      headers: { 'Content-Type': 'application/json', 'X-NexGrab': '1' },
      body: body ? JSON.stringify(body) : undefined,
      signal: ac.signal,
    });
  } catch (e) {
    if (ac.signal.aborted) throw new Error('Bahut der lag gayi. Video ko thora chala kar dobara Download dabayein.');
    throw e;
  } finally { clearTimeout(t); }
  const j = await r.json().catch(() => ({}));
  if (!r.ok) throw new Error(j.error || ('Error ' + r.status));
  return j;
}

async function appUp() {
  try { await call('/ping'); return true; } catch (e) { return false; }
}

chrome.runtime.onInstalled.addListener(() => {
  chrome.contextMenus.create({ id: 'nx-link', title: 'NexGrab se download karo', contexts: ['link', 'video', 'audio', 'image'] });
  chrome.contextMenus.create({ id: 'nx-page', title: 'Is page ki video NexGrab se download karo', contexts: ['page'] });
});

chrome.contextMenus.onClicked.addListener(async (info, tab) => {
  const u = info.menuItemId === 'nx-link' ? (info.linkUrl || info.srcUrl || info.pageUrl) : (info.pageUrl || (tab && tab.url));
  if (!u) return;
  if (await appUp()) { try { await call('/grab', { url: u }); return; } catch (e) {} }
  chrome.tabs.create({ url: SITE + encodeURIComponent(u) });
});

chrome.runtime.onMessage.addListener((msg, sender, reply) => {
  (async () => {
    try {
      if (msg.type === 'ping') return reply({ ok: await appUp() });
      if (msg.type === 'info') {
        // Player ne jo stream (m3u8 / mp4) chalayi woh bhi saath bhejo: anime waghera sites ke doosre servers
        // (embed players) par yt-dlp page na pehchane to NexGrab wohi stream utaar leta hai (IDM jaisa)
        const tabId = sender.tab ? sender.tab.id : -1;
        let origin = '';
        try { origin = new URL(msg.url).origin; } catch (e) {}
        const all = MEDIA.get(tabId) || [];
        const mine = all.filter((m) => m.ref.startsWith(origin));
        const media = (mine.length ? mine : all).slice(-6).reverse();
        return reply({ ok: true, data: await call('/info', { url: msg.url, src: msg.src, title: msg.title, media }, 110000) });
      }
      if (msg.type === 'dl') return reply({ ok: true, data: await call('/download', { token: msg.token, qid: msg.qid }) });
      if (msg.type === 'grab') {
        if (await appUp()) { await call('/grab', { url: msg.url, list: !!msg.list }); return reply({ ok: true }); }
        chrome.tabs.create({ url: SITE + encodeURIComponent(msg.url) }); return reply({ ok: true, site: true });
      }
      // YouTube, IDM jaisa: Chrome mein chalti video ka data (yt-page.js) -> PC app
      if (msg.type === 'capStart') return reply({ ok: true, ...(await call('/cap/start', msg.v)) });
      if (msg.type === 'capPoll') {
        const j = await call('/cap/poll', { token: msg.token });
        if (j.state === 'go') await chrome.windows.create({ url: j.url, type: 'popup', width: 420, height: 320, focused: false });
        return reply({ ok: true, state: j.state });
      }
      if (msg.type === 'capHello') {
        const j = await call('/cap/hello', { id: msg.id });
        if (j.ok) {
          await chrome.storage.session.set({ ['cap' + sender.tab.id]: msg.id });
          chrome.tabs.update(sender.tab.id, { muted: true }).catch(() => {});
          const w = await chrome.windows.get(sender.tab.windowId);
          if (w.type === 'normal') chrome.windows.create({ tabId: sender.tab.id, type: 'popup', width: 420, height: 320, focused: false }).catch(() => {});
        }
        return reply({ ok: !!j.ok });
      }
      if (msg.type === 'capData') return reply({ ok: true, ...(await call('/cap/data', { id: msg.id, k: msg.k, reset: msg.reset, d: msg.d })) });
      if (msg.type === 'capStat') return reply({ ok: true, ...(await call('/cap/stat', { id: msg.id, p: msg.p, end: msg.end, err: msg.err })) });
      if (msg.type === 'capClose') { reply({ ok: true }); chrome.tabs.remove(sender.tab.id).catch(() => {}); return; }
      if (msg.type === 'site') { chrome.tabs.create({ url: SITE + encodeURIComponent(msg.url) }); return reply({ ok: true }); }
    } catch (e) {
      const off = /Failed to fetch|NetworkError/i.test(String(e));
      reply({ ok: false, off, error: off ? 'NexGrab PC app band hai' : String(e.message || e) });
    }
  })();
  return true;
});

// IDM jaisa: Chrome ka har file download NexGrab PC app pakar leta hai (app chalu ho to)
const SKIP = /\.(crx|xpi)$/i;
// Chrome khulte hi (PC restart) purane / bahaal hue downloads NexGrab ko na bhejo
chrome.runtime.onStartup.addListener(() => { chrome.storage.session.set({ boot: Date.now() }).catch(() => {}); });
chrome.downloads.onCreated.addListener(async (d) => {
  try {
    const st = await chrome.storage.local.get('catch');
    if (st.catch === false) return;
    // Sirf abhi user ka shuru kiya hua naya download (purana / resume / doosri extension ka nahi)
    if (d.state && d.state !== 'in_progress') return;
    if (d.byExtensionId) return;
    const started = Date.parse(d.startTime || '') || Date.now();
    if (Date.now() - started > 30000) return;
    try {
      const b = (await chrome.storage.session.get('boot')).boot || 0;
      if (b && Date.now() - b < 20000) return; // Chrome abhi khula: tabs bahaal ho rahe hain
    } catch (e) {}
    const u = d.finalUrl || d.url || '';
    if (!/^https?:/.test(u) || SKIP.test(u) || u.startsWith('http://127.0.0.1')) return;
    if (!(await appUp())) return; // app band: Chrome khud download kare
    await chrome.downloads.cancel(d.id).catch(() => {});
    chrome.downloads.erase({ id: d.id }).catch(() => {});
    let cookie = '';
    try { cookie = (await chrome.cookies.getAll({ url: u })).map((c) => c.name + '=' + c.value).join('; '); } catch (e) {}
    await call('/file', { url: u, name: d.filename || '', referrer: d.referrer || '', cookie, ua: navigator.userAgent });
  } catch (e) {}
});

// IDM jaisa: link khulne par server video / audio bheje (Chrome download nahi karta, apne player mein chala deta hai)
// to bhi NexGrab pakde. Misal: "Download Here" wale link (googleusercontent video-downloads waghera).
const MEDIA_SEEN = new Map();
chrome.webRequest.onHeadersReceived.addListener((det) => {
  try {
    if (det.type !== 'main_frame' || det.tabId < 0) return;
    if (det.statusCode < 200 || det.statusCode >= 300) return;
    const h = {};
    for (const x of det.responseHeaders || []) h[x.name.toLowerCase()] = x.value || '';
    const ct = (h['content-type'] || '').toLowerCase();
    if (!/^(video|audio)\//.test(ct)) return;
    if (/attachment/i.test(h['content-disposition'] || '')) return; // ye Chrome download hai -> upar wala onCreated pakadta hai
    const u = det.url;
    if (!/^https?:/.test(u) || u.startsWith('http://127.0.0.1')) return;
    const now = Date.now();
    if (MEDIA_SEEN.get(u) > now - 15000) return; // ek hi link dobara na bhejo
    MEDIA_SEEN.set(u, now);
    if (MEDIA_SEEN.size > 50) MEDIA_SEEN.delete(MEDIA_SEEN.keys().next().value);
    let name = '';
    const m = /filename\*?=(?:UTF-8'')?"?([^";]+)"?/i.exec(h['content-disposition'] || '');
    if (m) { try { name = decodeURIComponent(m[1]); } catch (e) { name = m[1]; } }
    if (!name) {
      // URL ka aakhri hissa lamba code ho (jaise googleusercontent) to saaf naam: video-20261209-2105.mp4
      let last = '';
      try { last = decodeURIComponent(new URL(u).pathname.split('/').pop() || ''); } catch (e) {}
      if (/\.[a-z0-9]{2,5}$/i.test(last) && last.length <= 80) name = last;
      else {
        const ext = { 'video/mp4': '.mp4', 'video/webm': '.webm', 'video/quicktime': '.mov', 'video/x-matroska': '.mkv',
          'audio/mpeg': '.mp3', 'audio/mp4': '.m4a', 'audio/webm': '.webm', 'audio/ogg': '.ogg', 'audio/wav': '.wav' }[ct.split(';')[0].trim()] || (ct.startsWith('audio') ? '.mp3' : '.mp4');
        const d = new Date(), p2 = (n) => String(n).padStart(2, '0');
        name = (ct.startsWith('audio') ? 'audio-' : 'video-') + d.getFullYear() + p2(d.getMonth() + 1) + p2(d.getDate()) + '-' + p2(d.getHours()) + p2(d.getMinutes()) + ext;
      }
    }
    handleMediaTab(det.tabId, u, name, det.initiator || '');
  } catch (e) {}
}, { urls: ['http://*/*', 'https://*/*'], types: ['main_frame'] }, ['responseHeaders']);

async function handleMediaTab(tabId, u, name, ref) {
  try {
    const st = await chrome.storage.local.get('catch');
    if (st.catch === false) return;
    if (!(await appUp())) return; // app band: Chrome hi chalaye
    let cookie = '';
    try { cookie = (await chrome.cookies.getAll({ url: u })).map((c) => c.name + '=' + c.value).join('; '); } catch (e) {}
    await call('/file', { url: u, name, referrer: ref.startsWith('http') ? ref + '/' : '', cookie, ua: navigator.userAgent });
    // Chrome ka player hatao: pichla page wapas, naya tab tha to band
    chrome.tabs.goBack(tabId).catch(() => chrome.tabs.remove(tabId).catch(() => {}));
  } catch (e) {}
}

// Khud update: NexGrab PC app apne update par extension ke folder mein naya version rakh deti hai.
// App batati hai ke us ke paas kaunsa version hai; naya ho to extension khud reload (folder se nayi files).
function newer(a, b) {
  const x = String(a).split('.').map(Number), y = String(b).split('.').map(Number);
  for (let i = 0; i < Math.max(x.length, y.length); i++) { const d = (x[i] || 0) - (y[i] || 0); if (d) return d > 0; }
  return false;
}
async function checkUpdate() {
  try {
    const j = await call('/ping');
    const mine = chrome.runtime.getManifest().version;
    if (!j.ext || !newer(j.ext, mine)) return;
    const st = await chrome.storage.local.get('reloadFor');
    if (st.reloadFor === j.ext) return; // ek version ke liye sirf ek dafa (folder alag ho to baar baar reload na ho)
    await chrome.storage.local.set({ reloadFor: j.ext });
    chrome.runtime.reload();
  } catch (e) {}
}
chrome.alarms.create('nx-update', { periodInMinutes: 15 });
chrome.alarms.onAlarm.addListener((a) => { if (a.name === 'nx-update') checkUpdate(); });
chrome.runtime.onStartup.addListener(() => setTimeout(checkUpdate, 30000));

// IDM jaisa stream pakadna: har tab mein player jo m3u8 / mpd / mp4 mangwata hai, yaad rakho (sirf link, koi data nahi)
const MEDIA = new Map(); // tabId -> [{u, ref, t}]
const STREAM = /\.(m3u8|mpd)(\?|$)/i;
chrome.webRequest.onHeadersReceived.addListener((det) => {
  try {
    if (det.tabId < 0 || det.statusCode < 200 || det.statusCode >= 300) return;
    const u = det.url;
    if (!/^https?:/.test(u) || u.startsWith('http://127.0.0.1')) return;
    let ct = '';
    for (const x of det.responseHeaders || []) if (x.name.toLowerCase() === 'content-type') ct = (x.value || '').toLowerCase();
    const isStream = STREAM.test(u) || /mpegurl|dash\+xml/.test(ct);
    const isMp4 = det.type === 'media' && /^video\//.test(ct) && !/\.(ts|m4s)(\?|$)/i.test(u);
    if (!isStream && !isMp4) return;
    const list = MEDIA.get(det.tabId) || [];
    const base = u.split('?')[0];
    if (list.some((m) => m.u.split('?')[0] === base)) return;
    list.push({ u, ref: det.initiator ? det.initiator + '/' : '', t: Date.now(), k: isStream ? 'hls' : 'mp4' });
    if (list.length > 20) list.shift();
    MEDIA.set(det.tabId, list);
  } catch (e) {}
}, { urls: ['http://*/*', 'https://*/*'], types: ['xmlhttprequest', 'media', 'other'] }, ['responseHeaders']);
chrome.tabs.onUpdated.addListener((id, ch) => { if (ch.url) MEDIA.delete(id); });
chrome.tabs.onRemoved.addListener(async (id) => {
  MEDIA.delete(id);
  const k = 'cap' + id, c = (await chrome.storage.session.get(k))[k];
  if (!c) return;
  chrome.storage.session.remove(k);
  call('/cap/stat', { id: c, p: 0, err: 'Chrome band ho gaya ya video wali window band ho gayi' }).catch(() => {}); // mukammal ho chuki ho to app ise nahi ginti
});
