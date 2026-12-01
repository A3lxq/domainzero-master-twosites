#!/usr/bin/env bash
# provision.sh — runs ON THE HOST. Copies both "hosts'" own content
# (frontdesk's shares, backoffice's Flask app) and remote-provision.sh
# into the VM and runs it there.
set -euo pipefail
cd "$(dirname "$0")/.."

KEY="keys/ctfbuilder_ed25519"
PORT=2221
HOST="ctfbuilder@127.0.0.1"
SSH_OPTS=(-i "$KEY" -p "$PORT" -o StrictHostKeyChecking=accept-new -o UserKnownHostsFile=/dev/null -o ConnectTimeout=10)

echo "== Waiting for SSH =="
for i in $(seq 1 60); do
  if ssh "${SSH_OPTS[@]}" "$HOST" 'echo ok' >/dev/null 2>&1; then
    echo "SSH is up."
    break
  fi
  sleep 5
  [ "$i" -eq 60 ] && { echo "VM never came up over SSH after 5 minutes." >&2; exit 1; }
done

echo "== Waiting for cloud-init to fully finish =="
ssh "${SSH_OPTS[@]}" "$HOST" 'sudo cloud-init status --wait'

RELEASE_SECRET=$(cat ../organizer/release-secret.txt)

echo "== Copying frontdesk's shares content, backoffice's app, and remote-provision.sh =="
ssh "${SSH_OPTS[@]}" "$HOST" 'mkdir -p /tmp/shares/reception /tmp/shares/ops-archive /tmp/app'
scp -i "$KEY" -P "$PORT" -o StrictHostKeyChecking=accept-new -o UserKnownHostsFile=/dev/null \
  ../docker/frontdesk/shares/reception/welcome.txt "$HOST:/tmp/shares/reception/"
scp -i "$KEY" -P "$PORT" -o StrictHostKeyChecking=accept-new -o UserKnownHostsFile=/dev/null \
  ../docker/frontdesk/shares/ops-archive/readme.txt ../docker/frontdesk/shares/ops-archive/svc_backoffice_pwdump.bak "$HOST:/tmp/shares/ops-archive/"
scp -i "$KEY" -P "$PORT" -o StrictHostKeyChecking=accept-new -o UserKnownHostsFile=/dev/null \
  ../docker/backoffice/app.py ../flags/generate_flags.py ../docker/backoffice/requirements.txt "$HOST:/tmp/app/"
scp -i "$KEY" -P "$PORT" -o StrictHostKeyChecking=accept-new -o UserKnownHostsFile=/dev/null \
  scripts/remote-provision.sh "$HOST:/tmp/"

echo "== Running remote-provision.sh =="
# RELEASE_SECRET is passed over the SSH session's environment only --
# never written into remote-provision.sh itself (that file is public).
ssh "${SSH_OPTS[@]}" "$HOST" "RELEASE_SECRET='$RELEASE_SECRET' bash /tmp/remote-provision.sh"

echo "Done. Next: ./scripts/verify.sh"
