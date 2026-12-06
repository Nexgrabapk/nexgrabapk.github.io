// Video sites par neeche "⬇ NexGrab" button. Click = NexGrab website par yehi video.
(function () {
  if (window.__nexgrab) return; window.__nexgrab = true;
  const isVideoPage = () => {
    const u = location.href;
    return /youtube\.com\/(watch|shorts)|instagram\.com\/(reel|reels|p|tv)\/|tiktok\.com\/.+\/video\/|facebook\.com\/.*(videos|watch|reel)|fb\.watch|(x|twitter)\.com\/.+\/status\/|pinterest\.[a-z.]+\/pin\/|vimeo\.com\/\d|dailymotion\.com\/video\//.test(u);
  };
  const btn = document.createElement('button');
  btn.id = 'nexgrab-btn'; btn.type = 'button'; btn.textContent = '⬇ NexGrab';
  btn.title = 'Is video ko NexGrab se download karo';
  btn.addEventListener('click', (e) => { e.preventDefault(); e.stopPropagation(); chrome.runtime.sendMessage({ grab: location.href }); });
  const sync = () => {
    if (!document.body) return;
    if (isVideoPage()) { if (!btn.isConnected) document.body.appendChild(btn); }
    else if (btn.isConnected) btn.remove();
  };
  sync();
  let last = location.href;
  setInterval(() => { if (location.href !== last) { last = location.href; sync(); } else if (isVideoPage() && !btn.isConnected) sync(); }, 1000);
})();
