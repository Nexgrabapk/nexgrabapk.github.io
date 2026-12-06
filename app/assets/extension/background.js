// NexGrab extension: right-click menu -> NexGrab website par link khul jata hai.
const SITE = 'https://nexgrabapk.github.io/?url=';
const open = (u) => u && chrome.tabs.create({ url: SITE + encodeURIComponent(u) });

chrome.runtime.onInstalled.addListener(() => {
  chrome.contextMenus.create({ id: 'nx-link', title: 'NexGrab se download karo', contexts: ['link', 'video', 'audio'] });
  chrome.contextMenus.create({ id: 'nx-page', title: 'Is page ki video NexGrab se download karo', contexts: ['page'] });
});

chrome.contextMenus.onClicked.addListener((info, tab) => {
  if (info.menuItemId === 'nx-link') open(info.linkUrl || info.srcUrl || info.pageUrl);
  else open(info.pageUrl || (tab && tab.url));
});

chrome.runtime.onMessage.addListener((msg) => { if (msg && msg.grab) open(msg.grab); });
