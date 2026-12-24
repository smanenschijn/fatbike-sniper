#!/bin/sh
# Runs from the nginx image's entrypoint: keep the co-op relay going next to nginx (nginx.conf proxies /coop to it).
(
  while true; do
    su -s /bin/sh nobody -c 'exec node /opt/coop/relay.js'
    echo "[coop] relay stopped, starting it again"
    sleep 1
  done
) &
