// NexGrab extension <-> NexGrab PC app (sirf is computer par, 127.0.0.1:47811)
const APP = 'http://127.0.0.1:47811';
const SITE = 'https://nexgrabapk.github.io/?url=';

async function call(path, body) {
  const r = await fetch(APP + path, {
    method: body ? 'POST' : 'GET',
    headers: { 'Content-Type': 'application/json', 'X-NexGrab': '1' },
    body: body ? JSON.stringify(body) : undefined,
  });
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
      if (msg.type === 'info') return reply({ ok: true, data: await call('/info', { url: msg.url, src: msg.src, title: msg.title }) });
      if (msg.type === 'dl') return reply({ ok: true, data: await call('/download', { token: msg.token, qid: msg.qid }) });
      if (msg.type === 'grab') {
        if (await appUp()) { await call('/grab', { url: msg.url }); return reply({ ok: true }); }
        chrome.tabs.create({ url: SITE + encodeURIComponent(msg.url) }); return reply({ ok: true, site: true });
      }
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
