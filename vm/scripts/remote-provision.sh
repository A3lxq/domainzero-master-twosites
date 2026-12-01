#!/usr/bin/env bash
# remote-provision.sh — runs INSIDE the guest (invoked by provision.sh
# over SSH as ctfbuilder, with sudo). Native build of BOTH of this
# box's original hosts (frontdesk, a real Samba AD DC; backoffice, an
# internal-only Flask GraphQL API + SSH) onto this one guest -- a
# direct translation of frontdesk/entrypoint.sh + backoffice/entrypoint.sh
# + backoffice/app.py (see
# ctf-orchestrator/boxes-src/domainzero-master-twosites/docker/).
#
# MULTI-HOST -> SINGLE-VM DESIGN NOTE (read this before touching another
# multi-host box's own remote-provision.sh): the Docker/K8s build needs
# frontdesk/tcp_relay.py purely because backoffice has no published port
# of its own under either backend -- without a relay, a real external
# player would have no network path to it at all. A single VM has no
# such restriction: backoffice's own SSH and GraphQL API just listen
# directly on their own ports (2222, 4000) on this one guest, published
# the normal way. No relay process is needed or present here. The
# security PROPERTY the Docker build gets from container network
# isolation (a remote player can only ever reach backoffice through a
# real network path, never by assuming shell access) holds just as well
# here, because a remote player only ever has network access to begin
# with, regardless of whether "backoffice" is a second container or a
# second port on this same guest.
#
# NOT safely re-runnable against an already-provisioned domain --
# rebuild the disk from scratch (create-disk.sh --force) to retry.
#
# Flags are STATIC (release-secret-derived), same convention as every
# other Halcyon-series VM.
set -euo pipefail

: "${RELEASE_SECRET:?RELEASE_SECRET must be passed in (never hardcode it here -- this script is public)}"
export CTF_SECRET="$RELEASE_SECRET"

flag() { python3 /tmp/app/generate_flags.py "$1"; }

REALM="DOMAINZERO.LOCAL"
DOMAIN="DOMAINZERO"
ADMIN_BOOTSTRAP_PASSWORD="Pr0vis10n-Only-2024!"  # provisioning-only, never meant to be found by a player
BOADMIN_PASSWORD="Back0ffice-Recovery-9x!"  # fixed/narrative -- discoverable only via the GraphQL over-fetch bug

echo "========================================================="
echo "== PART 1: frontdesk -- real Samba AD DC"
echo "========================================================="

echo "== Stopping the package's own auto-started standalone smbd/nmbd/winbind =="
sudo systemctl stop smbd nmbd winbind 2>/dev/null || true
sudo systemctl disable smbd nmbd winbind 2>/dev/null || true
sudo systemctl mask smbd nmbd winbind 2>/dev/null || true
sudo pkill -9 -f '/usr/sbin/smbd' 2>/dev/null || true
sudo pkill -9 -f '/usr/sbin/nmbd' 2>/dev/null || true
sudo rm -f /run/samba/smbd.pid /run/samba/nmbd.pid

echo "[*] Provisioning the DOMAINZERO domain (frontdesk, two-sites engagement)..."
sudo rm -f /etc/samba/smb.conf
sudo samba-tool domain provision \
    --use-rfc2307 \
    --realm="${REALM}" \
    --domain="${DOMAIN}" \
    --server-role=dc \
    --dns-backend=SAMBA_INTERNAL \
    --adminpass="${ADMIN_BOOTSTRAP_PASSWORD}" | sudo tee /tmp/provision.log >/dev/null

echo "== Custom file shares, guest-accessible (same reasoning as the Docker build: =="
echo "== this box's real gate is pass-the-hash onto backoffice, not an SMB-auth puzzle) =="
sudo mkdir -p /srv/shares/reception /srv/shares/ops-archive
sudo cp /tmp/shares/reception/welcome.txt /srv/shares/reception/
sudo cp /tmp/shares/ops-archive/readme.txt /tmp/shares/ops-archive/svc_backoffice_pwdump.bak /srv/shares/ops-archive/

sudo sed -i "s/FLAG1_PLACEHOLDER/$(flag 1)/" /srv/shares/reception/welcome.txt
sudo sed -i "s/FLAG2_PLACEHOLDER/$(flag 2)/" /srv/shares/ops-archive/readme.txt
sudo sed -i "s/FLAG3_PLACEHOLDER/$(flag 3)/" /srv/shares/ops-archive/svc_backoffice_pwdump.bak
sudo chmod -R a+rX /srv/shares

sudo tee -a /etc/samba/smb.conf >/dev/null <<EOF

[reception]
    path = /srv/shares/reception
    guest ok = yes
    browseable = yes
    read only = yes

[ops-archive]
    path = /srv/shares/ops-archive
    guest ok = yes
    browseable = no
    read only = yes
EOF

echo "[*] Installing samba as a real systemd service (survives reboot) =="
sudo systemctl unmask samba-ad-dc 2>/dev/null || true
sudo systemctl enable samba-ad-dc
sudo systemctl start samba-ad-dc

echo "========================================================="
echo "== PART 2: backoffice -- internal-tools Flask GraphQL API + SSH"
echo "========================================================="

echo "== Python venv + the app's real pip dependency (Flask) =="
sudo python3 -m venv /opt/venv
sudo /opt/venv/bin/pip install -q --no-cache-dir -r /tmp/app/requirements.txt

echo "== Deploying the app source, run as an UNPRIVILEGED account (matches =="
echo "== the Docker build's own user=svc -- the GraphQL bugs never hand you root =="
echo "== directly; boadmin's separate Linux account + sudo perl is the real privesc) =="
sudo id -u svc >/dev/null 2>&1 || sudo useradd -m -s /usr/sbin/nologin svc
sudo mkdir -p /opt/app
sudo cp /tmp/app/app.py /tmp/app/generate_flags.py /opt/app/
sudo chown -R svc:svc /opt/app

sudo tee /etc/systemd/system/dz-backoffice-app.service >/dev/null <<EOF
[Unit]
Description=domainzero-master-twosites -- Back Office internal tools API
After=network.target

[Service]
ExecStart=/opt/venv/bin/python3 /opt/app/app.py
WorkingDirectory=/opt/app
Environment=CTF_SECRET=${CTF_SECRET}
Restart=always
User=svc

[Install]
WantedBy=multi-user.target
EOF
sudo systemctl daemon-reload
sudo systemctl enable --now dz-backoffice-app

echo "== boadmin account (backoffice's own SSH foothold, on port 2222) =="
sudo id -u boadmin >/dev/null 2>&1 || sudo useradd -m -s /bin/bash boadmin
echo "boadmin:${BOADMIN_PASSWORD}" | sudo chpasswd

HOME_DIR="/home/boadmin"
flag 7 | sudo tee "$HOME_DIR/user.txt" >/dev/null
sudo tee "$HOME_DIR/notes.txt" >/dev/null <<'EOF'
To-do (leftover from the last admin):
- Stop reusing this recovery password everywhere.
- IT gave this account passwordless sudo on 'perl' ages ago for a
  one-off log-parsing script and never walked it back.
EOF
sudo chown -R boadmin:boadmin "$HOME_DIR"
sudo chmod 600 "$HOME_DIR/user.txt"
sudo chmod 644 "$HOME_DIR/notes.txt"

echo "== A root-only file, reachable via the GTFOBins 'perl' escape (flag 8) =="
sudo tee /var/log/backoffice_audit.log >/dev/null <<EOF
[audit] boadmin recovery password unchanged since onboarding
[audit] sudo perl rule still in place -- nobody ever asked IT to remove it

Flag 8: $(flag 8)
EOF
sudo chown root:root /var/log/backoffice_audit.log
sudo chmod 600 /var/log/backoffice_audit.log

echo "== sudoers: boadmin may run 'perl' as root, no password =="
echo "boadmin ALL=(ALL) NOPASSWD: /usr/bin/perl" | sudo tee /etc/sudoers.d/boadmin >/dev/null
sudo chmod 440 /etc/sudoers.d/boadmin

echo "== Post-escalation checkpoint (flag 9) + final root flag (flag 10) =="
sudo mkdir -p /root
sudo tee /root/checkpoint_notes.txt >/dev/null <<EOF
This workstation was meant to be decommissioned alongside the rest of
the backoffice migration. It's still here -- which is probably how
you got this far.

Flag 9: $(flag 9)
EOF
sudo chmod 600 /root/checkpoint_notes.txt

flag 10 | sudo tee /root/root.txt >/dev/null
sudo chmod 600 /root/root.txt

echo "== A SECOND sshd instance on port 2222, scoped to boadmin only -- =="
echo "== this VM's own representation of 'backoffice's own SSH', distinct from =="
echo "== port 22 (ctfbuilder, key-only, build/provisioning only) =="
sudo mkdir -p /etc/ssh/backoffice
sudo ssh-keygen -q -t ed25519 -f /etc/ssh/backoffice/ssh_host_ed25519_key -N ""
sudo ssh-keygen -q -t rsa -b 3072 -f /etc/ssh/backoffice/ssh_host_rsa_key -N ""
sudo tee /etc/ssh/sshd_config_backoffice >/dev/null <<EOF
Port 2222
HostKey /etc/ssh/backoffice/ssh_host_ed25519_key
HostKey /etc/ssh/backoffice/ssh_host_rsa_key
PidFile /run/sshd_backoffice.pid
PasswordAuthentication no
PubkeyAuthentication no
Match User boadmin
    PasswordAuthentication yes
EOF
sudo sshd -t -f /etc/ssh/sshd_config_backoffice

sudo tee /etc/systemd/system/sshd-backoffice.service >/dev/null <<'EOF'
[Unit]
Description=backoffice's own sshd (port 2222) -- domainzero-master-twosites
After=network.target

[Service]
ExecStart=/usr/sbin/sshd -D -e -f /etc/ssh/sshd_config_backoffice
Restart=always

[Install]
WantedBy=multi-user.target
EOF
sudo systemctl daemon-reload
sudo systemctl enable --now sshd-backoffice

echo "Done."
