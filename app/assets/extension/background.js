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
