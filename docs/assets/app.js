// NexGrab web: theme, sahi device ka button pehle, aur taza version GitHub se.
(function () {
  var root = document.documentElement, tb = document.getElementById('theme');
  if (tb) tb.onclick = function () {
    var t = root.dataset.theme === 'light' ? 'dark' : 'light';
    root.dataset.theme = t;
    try { localStorage.setItem('nx-theme', t); } catch (e) {}
  };

  // PC par Windows wala button pehle
  var cta = document.getElementById('cta');
  if (cta && /Windows/i.test(navigator.userAgent)) {
    var w = cta.querySelector('[data-os=windows]'), a = cta.querySelector('[data-os=android]');
    cta.insertBefore(w, a); w.classList.remove('alt'); a.classList.add('alt');
  }

  // 3D figures: sirf jab nazar aane lagein
  var figs = document.querySelectorAll('[data-fig]');
  if (figs.length && 'IntersectionObserver' in window) {
    var io = new IntersectionObserver(function (es) {
      if (!es.some(function (e) { return e.isIntersecting; })) return;
      io.disconnect();
      var s = document.createElement('script'); s.src = 'assets/figures.js?v=4'; document.body.appendChild(s);
    }, { rootMargin: '200px' });
    figs.forEach(function (f) { io.observe(f); });
  }

  // Version, size, tareekh, SHA256: page mein likhe hue hain, naya release aaye to khud taza
  var spots = document.querySelectorAll('[data-rel]');
  if (!spots.length || !window.fetch) return;
  var M = 'January February March April May June July August September October November December'.split(' ');
  function day(s) { var p = s.slice(0, 10).split('-'); return +p[2] + ' ' + M[p[1] - 1] + ' ' + p[0]; }
  fetch('https://api.github.com/repos/Nexgrabapk/nexgrabapk.github.io/releases/latest')
    .then(function (r) { if (!r.ok) throw 0; return r.json(); })
    .then(function (d) {
      var by = {}; d.assets.forEach(function (x) { by[x.name] = x; });
      spots.forEach(function (el) {
        var f = by[el.dataset.rel], k = el.dataset.k, v = '';
        if (k === 'tag') v = d.tag_name.replace(/^v/, '');
        else if (k === 'date') v = day(f ? f.updated_at : d.published_at);
        else if (f && k === 'size') v = f.size >= 1e6 ? Math.round(f.size / 1e6) + ' MB' : Math.round(f.size / 1e3) + ' KB';
        else if (f && k === 'sha' && f.digest) v = f.digest.replace('sha256:', '');
        if (v) el.textContent = v;
      });
    }).catch(function () {});
})();
