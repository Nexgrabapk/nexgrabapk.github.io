const u = document.getElementById('u'), st = document.getElementById('st');
chrome.tabs.query({ active: true, currentWindow: true }, (t) => { if (t && t[0] && /^https?:/.test(t[0].url)) u.value = t[0].url; });
chrome.runtime.sendMessage({ type: 'ping' }, (r) => {
  st.textContent = r && r.ok ? ' • PC app connected' : ' • PC app band hai';
  st.style.color = r && r.ok ? '#34d399' : '#f87171';
});
document.getElementById('go').onclick = () => {
  const v = u.value.trim(); if (!v) return u.focus();
  chrome.runtime.sendMessage({ type: 'grab', url: v }, () => window.close());
};

const ck = document.getElementById('catch');
chrome.storage.local.get('catch', (s) => { ck.checked = s.catch !== false; });
ck.onchange = () => chrome.storage.local.set({ catch: ck.checked });
