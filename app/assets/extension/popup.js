const u = document.getElementById('u');
chrome.tabs.query({ active: true, currentWindow: true }, (t) => { if (t && t[0] && /^https?:/.test(t[0].url)) u.value = t[0].url; });
document.getElementById('go').onclick = () => {
  const v = u.value.trim(); if (!v) return u.focus();
  chrome.tabs.create({ url: 'https://nexgrabapk.github.io/?url=' + encodeURIComponent(v) }); window.close();
};
