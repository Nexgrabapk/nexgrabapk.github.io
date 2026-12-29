// yt-page.js (page) <-> NexGrab PC app. Sirf us chhoti window mein jagta hai jo Download dabane par khulti hai.
(() => {
  const m = /^#nxcap=(\d+)\.(\d+)$/.exec(location.hash);
  if (!m) return;
  const id = m[1];
  const ask = (o) => new Promise((res) => { try { chrome.runtime.sendMessage(o, (r) => res(r || { ok: false, error: (chrome.runtime.lastError || {}).message })); } catch (e) { res({ ok: false, error: String(e) }); } });
  const tell = (t) => postMessage({ __nxa: 1, t }, location.origin);
  let box, over = false, statBusy = false;
  function show(s) {
    if (!box) { box = document.createElement('div'); box.style.cssText = 'position:fixed;inset:0;z-index:2147483647;background:#0f1320;color:#e8ecf5;display:grid;place-items:center;text-align:center;font:600 15px Segoe UI,Arial;padding:16px;white-space:pre-line'; }
    if (!box.isConnected && document.documentElement) document.documentElement.appendChild(box);
    box.textContent = 'NexGrab\n' + s;
    document.title = 'NexGrab ' + id; // PC app isi se pehchan kar window chhupati hai
  }
  const b64 = (buf) => { const u = new Uint8Array(buf); let s = ''; for (let i = 0; i < u.length; i += 32768) s += String.fromCharCode.apply(null, u.subarray(i, i + 32768)); return btoa(s); };
  function finish() { over = true; tell('stop'); ask({ type: 'capClose' }); }
  async function hello() {
    const r = await ask({ type: 'capHello', id });
    if (!r.ok) return; // ye app ka mangwaya hua nahi: aam YouTube page
    show('Video aa rahi hai...\nYe window band na karein, khud band ho jayegi.');
    tell('go');
  }
  addEventListener('message', async (e) => {
    if (e.source !== window || !e.data || e.data.__nx !== 1 || over) return;
    const d = e.data;
    if (d.t === 'ready') hello();
    if (d.t === 'data') {
      let r = {};
      const body = { type: 'capData', id, k: d.k, reset: !!d.reset, d: b64(d.b) };
      for (let i = 0; i < 3 && !r.ok; i++) r = await ask(body);
      if (!r.ok || r.stop) return finish();
      tell('ack');
    }
    if (d.t === 'stat' && !statBusy) {
      statBusy = true;
      show(d.ad ? 'YouTube ka ishtihar chal raha hai, phir video shuru hogi...' : Math.floor(d.p * 100) + '%\nYe window band na karein, khud band ho jayegi.');
      const r = await ask({ type: 'capStat', id, p: d.p });
      statBusy = false;
      if (r.ok && r.stop) finish();
    }
    if (d.t === 'end') { await ask({ type: 'capStat', id, p: 1, end: true }); finish(); }
    if (d.t === 'err') { await ask({ type: 'capStat', id, p: 0, err: d.e }); finish(); }
  });
})();
