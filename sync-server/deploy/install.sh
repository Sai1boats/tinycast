#!/bin/sh
set -eu
app=/opt/tinycast-sync
conf=/etc/tinycast-sync
data=/srv/tinycast-sync
unit=tinycast-sync.service
cd "$app"
if ! systemctl is-active --quiet "$unit"; then
    if ss -H -ltn '( sport = :60001 or sport = :60002 )' | grep -q .; then
        echo 'Tinycast ports are already occupied' >&2
        exit 1
    fi
fi
if ! id tinycast-sync >/dev/null 2>&1; then
    useradd --system --user-group --home-dir "$data" --no-create-home --shell /usr/sbin/nologin tinycast-sync
fi
install -d -m 0755 "$conf" "$conf/tls"
install -d -m 0700 -o tinycast-sync -g tinycast-sync "$data"
if [ ! -x .venv/bin/python ]; then
    python3.11 -m venv --without-pip .venv
fi
pip3 --python "$app/.venv/bin/python" --disable-pip-version-check install --no-cache-dir -r requirements.lock
.venv/bin/python -m server.config
chown tinycast-sync:tinycast-sync "$data/vapid.json"
chmod 0600 "$conf/config.json" "$conf/tls/ca.key" "$conf/tls/server.key" "$data/vapid.json"
install -m 0644 deploy/tinycast-sync.service "/etc/systemd/system/$unit"
systemctl daemon-reload
systemctl enable "$unit"
systemctl restart "$unit"
systemctl is-active "$unit"
