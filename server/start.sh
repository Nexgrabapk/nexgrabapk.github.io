#!/bin/sh
# Tor background mein (VPN-jaisa raasta geo-blocked aur .onion links ke liye)
if [ "${TOR:-1}" != "0" ]; then
  mkdir -p /tmp/tor
  tor --SocksPort 9050 --DataDirectory /tmp/tor --ExcludeExitNodes "{us},{gb},{fr},{au},{de},{it},{ca}" --StrictNodes 0 --Log "notice stdout" &
fi
exec uvicorn app:app --host 0.0.0.0 --port ${PORT:-7860}
