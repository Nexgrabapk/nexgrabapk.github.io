// IDM jaisa: chalti / nazar aati video par "⬇ Download" button. Click -> resolutions -> chuno -> NexGrab PC app mein download.
(function () {
  if (window.__nexgrab2) return; window.__nexgrab2 = true;
  const S = (t, c) => { const e = document.createElement(t); if (c) e.className = c; return e; };
  // Extension dobara load / update hui ho to purane khule page mein chrome.runtime gayab ho jata hai
  const STALE = 'NexGrab extension naya load hua hai - is page ko ek dafa refresh (F5) karein';
  const send = (m) => new Promise((res) => { if (!(window.chrome && chrome.runtime && chrome.runtime.id)) return res({ ok: false, error: STALE }); try { chrome.runtime.sendMessage(m, (r) => res(r || { ok: false, error: chrome.runtime.lastError && chrome.runtime.lastError.message })); } catch (e) { res({ ok: false, error: String(e) }); } });

  const btn = S('div', 'nxg-btn'); btn.textContent = '⬇ Download';
  btn.title = 'NexGrab: is video ko download karo';
  const panel = S('div', 'nxg-panel');
  let cur = null, hideT = 0;

  function pageUrl() {
    // Iframe (embedded player) ho to iframe ka apna link, warna page ka
    return location.href;
  }
  function place(v) {
    const r = v.getBoundingClientRect();
    if (r.width < 200 || r.height < 110 || r.bottom < 0 || r.top > innerHeight) { btn.remove(); return; }
    btn.style.top = Math.max(4, r.top + 8) + 'px';
    btn.style.left = Math.max(4, r.right - 128) + 'px';
    if (!btn.isConnected) (document.body || document.documentElement).appendChild(btn);
  }
  function show(v) { cur = v; clearTimeout(hideT); place(v); }
  function hideSoon() { clearTimeout(hideT); hideT = setTimeout(() => { if (!panel.isConnected) btn.remove(); }, 2500); }

  function closePanel() { panel.remove(); panel.innerHTML = ''; }
  function openPanel(html) {
    panel.innerHTML = '';
    const r = btn.getBoundingClientRect();
    panel.style.top = (r.bottom + 6) + 'px';
    panel.style.left = Math.max(4, Math.min(r.right - 260, innerWidth - 268)) + 'px';
    const head = S('div', 'nxg-head'); head.innerHTML = '<b>NexGrab</b>';
    const x = S('span', 'nxg-x'); x.textContent = '✕'; x.onclick = (e) => { e.stopPropagation(); closePanel(); };
    head.appendChild(x); panel.appendChild(head);
    const body = S('div', 'nxg-body'); panel.appendChild(body);
    if (html) body.innerHTML = html;
    (document.body || document.documentElement).appendChild(panel);
    return body;
  }

  // YouTube playlist / mix: saare videos NexGrab ki list mein
  function listBtn(body) {
    let l = '';
    try { const u = new URL(pageUrl()); if (/(^|\.)youtube\.com$/.test(u.hostname)) l = u.searchParams.get('list') || ''; } catch (e) {}
    if (!l) return;
    const b = S('button', 'nxg-q');
    b.textContent = l.startsWith('RD') ? '☰ Poora mix (50 videos tak)' : '☰ Poori playlist (sab videos)';
    b.onclick = (ev) => { ev.stopPropagation(); send({ type: 'grab', url: pageUrl(), list: true }); closePanel(); };
    body.appendChild(b);
  }

  btn.addEventListener('mouseenter', () => clearTimeout(hideT));
  btn.addEventListener('mouseleave', hideSoon);
  btn.addEventListener('click', async (e) => {
    e.preventDefault(); e.stopPropagation();
    const v = cur;
    const src = v && v.currentSrc && /^https?:/.test(v.currentSrc) ? v.currentSrc : '';
    const body = openPanel('<div class="nxg-msg">Resolutions dhoondh raha hai…</div>');
    listBtn(body);
    const r = await send({ type: 'info', url: pageUrl(), src, title: (window.top === window ? document.title : '') });
    if (!r.ok) {
      body.innerHTML = r.off
        ? '<div class="nxg-msg">NexGrab PC app band hai.<br>Start menu se <b>NexGrab</b> kholein, phir dobara dabayein.</div>'
        : '<div class="nxg-msg nxg-err"></div>';
      if (!r.off) body.firstChild.textContent = r.error || 'Video nahi mili';
      const w = S('button', 'nxg-q'); w.textContent = 'Website par try karo';
      w.onclick = () => { send({ type: 'site', url: pageUrl() }); closePanel(); };
      body.appendChild(w);
      listBtn(body);
      return;
    }
    const d = r.data; body.innerHTML = '';
    const t = S('div', 'nxg-title'); t.textContent = d.title || ''; body.appendChild(t);
    (d.qualities || []).forEach((q) => {
      const b = S('button', 'nxg-q');
      b.innerHTML = '<span></span><i></i>';
      b.firstChild.textContent = q.label; b.lastChild.textContent = q.size || '';
      b.onclick = async (ev) => {
        ev.stopPropagation();
        body.innerHTML = '<div class="nxg-msg">Download shuru ho raha hai…</div>';
        const k = await send({ type: 'dl', token: d.token, qid: q.id });
        body.innerHTML = k.ok ? '<div class="nxg-msg nxg-ok">✓ Download NexGrab mein shuru ho gaya</div>' : '<div class="nxg-msg nxg-err"></div>';
        if (!k.ok) body.firstChild.textContent = k.error || 'Download nahi hua';
        setTimeout(closePanel, k.ok ? 2500 : 6000);
      };
      body.appendChild(b);
    });
    listBtn(body);
  });

  document.addEventListener('click', (e) => { if (panel.isConnected && !panel.contains(e.target) && e.target !== btn) closePanel(); }, true);

  function hook(v) {
    if (v.__nxg) return; v.__nxg = true;
    v.addEventListener('mouseenter', () => show(v));
    v.addEventListener('mousemove', () => { if (cur !== v || !btn.isConnected) show(v); });
    v.addEventListener('mouseleave', hideSoon);
    v.addEventListener('play', () => { show(v); hideSoon(); });
  }
  const scan = () => document.querySelectorAll('video').forEach(hook);
  scan();
  new MutationObserver(scan).observe(document.documentElement, { childList: true, subtree: true });
  // Player ke upar dusri layer ho (YouTube) to bhi: mouse jahan ho wahan video dhoondo
  document.addEventListener('mousemove', (e) => {
    const vs = document.querySelectorAll('video');
    for (const v of vs) {
      const r = v.getBoundingClientRect();
      if (e.clientX >= r.left && e.clientX <= r.right && e.clientY >= r.top && e.clientY <= r.bottom && r.width >= 200) { if (cur !== v || !btn.isConnected) show(v); clearTimeout(hideT); hideSoon(); return; }
    }
  }, { passive: true });
  addEventListener('scroll', () => { if (cur && btn.isConnected) place(cur); if (panel.isConnected) closePanel(); }, { passive: true });
})();
