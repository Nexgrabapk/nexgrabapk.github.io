# NexGrab: YouTube ki JS paheli (challenge) phone ke Chrome engine (WebView / V8) mein hal karo - QuickJS se kai guna tez.
# yt-dlp paheli ka script NexGrab app ke chhote local server (sirf 127.0.0.1) ko bhejta hai; app WebView mein chala kar
# jawab deti hai. Kuch bhi ghalat ho to yt-dlp khud purane tareeqe (QuickJS) par chala jata hai.
from __future__ import annotations

import urllib.request

from yt_dlp.extractor.youtube.jsc._builtin.ejs import EJSBaseJCP
from yt_dlp.extractor.youtube.jsc.provider import (
    JsChallengeProvider,
    JsChallengeProviderError,
    JsChallengeRequest,
    register_preference,
    register_provider,
)
from yt_dlp.extractor.youtube.pot._provider import configuration_arg


@register_provider
class NexGrabWebViewJCP(EJSBaseJCP):
    PROVIDER_NAME = 'nexgrab'
    PROVIDER_VERSION = '1.0.0'
    BUG_REPORT_LOCATION = 'NexGrab app'
    JS_RUNTIME_NAME = 'phone browser (WebView)'

    def _arg(self, key):
        args = (self.ie.get_param('extractor_args') or {}).get('nexgrabjsc') or {}
        return configuration_arg(args, key, [None])[0]

    def is_available(self, /) -> bool:
        return bool(self._arg('port'))

    def _run_js_runtime(self, stdin: str, /) -> str:
        port, key = self._arg('port'), self._arg('key') or ''
        req = urllib.request.Request(
            f'http://127.0.0.1:{port}/jsc', data=stdin.encode('utf-8'), method='POST',
            headers={'Content-Type': 'text/plain; charset=utf-8', 'X-Key': key})
        # Proxy (Tor) kabhi nahi - ye sirf phone ke andar ki baat hai
        opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
        try:
            with opener.open(req, timeout=60) as r:
                out = r.read().decode('utf-8')
        except Exception as e:
            raise JsChallengeProviderError(f'WebView solver nahi chala: {e}') from e
        if not out.strip().startswith('{'):
            raise JsChallengeProviderError(f'WebView solver ka jawab sahi nahi: {out[:200]}')
        return out


@register_preference(NexGrabWebViewJCP)
def preference(provider: JsChallengeProvider, requests: list[JsChallengeRequest]) -> int:
    return 2000  # QuickJS (850) se pehle
