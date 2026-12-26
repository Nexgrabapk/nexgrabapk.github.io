#!/bin/bash
set -e
sudo apt-get update -qq; sudo apt-get install -y -qq rar >/dev/null
mkdir -p /tmp/srv && cd /tmp/srv; echo salaam > parho.txt; zip -q z.zip parho.txt; rar a -idq r.rar parho.txt; printf '%%PDF-1.4\n%%%%EOF' > k.pdf; head -c 300000 /dev/urandom > v.mp4
(python3 -m http.server 8099 > /tmp/server.txt 2>&1 &)
