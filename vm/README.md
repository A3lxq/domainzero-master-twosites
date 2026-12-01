# VM / OVA -- Two Sites

Guest OS: **Ubuntu Server 24.04 LTS** (official cloud image), via
QEMU/KVM + cloud-init (NoCloud). Native build -- the first **multi-host**
box in this VM series.

## Multi-host -> single-VM design

The original Docker/Kubernetes build uses two separate hosts:
`frontdesk` (a real Samba AD DC, the only host with published ports)
and `backoffice` (an internal-only Flask GraphQL API + SSH, with *no*
published port of its own under either backend). Because `backoffice`
is otherwise completely unreachable from outside, `frontdesk` runs a
tiny protocol-unaware TCP relay (`tcp_relay.py`) forwarding its own
ports 2222 and 4000 to `backoffice:22` and `backoffice:4000` -- without
it, a real external player who recovers a `backoffice` credential would
have no network path to actually use it.

A single VM has no such restriction, so this VM runs **both hosts'
services directly on the one guest** instead:
- `frontdesk`'s role (Samba AD DC, SMB shares) -- unchanged from
  `domainzero-intermediate-domainedge`'s own proven pattern.
- `backoffice`'s Flask GraphQL API, on port 4000, run as an
  **unprivileged** systemd service (`User=svc`) -- matches the Docker
  build's own `user=svc` in `supervisord.conf`; the GraphQL bugs
  themselves never hand you root, that's the separate `boadmin` Linux
  account + `sudo perl` escalation.
- `backoffice`'s own SSH, as a **second sshd instance** listening on
  port 2222 with its own config (`/etc/ssh/sshd_config_backoffice`,
  its own host keys, its own systemd unit `sshd-backoffice.service`),
  scoped to the `boadmin` account only via a `Match User` block --
  distinct from port 22 (`ctfbuilder`, key-only, build/provisioning
  only, untouched).

`tcp_relay.py` itself is **not needed and not present** here -- there is
nothing to relay to; backoffice's ports are just published directly.
The security *property* the Docker build gets from container network
isolation (every bug must be reached over a real network path, never
assumed via shell access) holds exactly the same way here, because a
remote player only ever has network access to this VM in the first
place, regardless of whether "backoffice" is a second container or a
second port on the same guest.

**This is the reference pattern for every other multi-host box in this
series** -- read this before touching `domainzero-expert-directory` or
`cloudbreak-master-frontdoor`'s own `vm/` directories.

Flags are **static**, baked in once at provisioning time from a fixed
release secret (not a per-deployment secret like the Docker build
uses) -- every copy of the exported OVA has the same flags. The
release secret itself is never committed; `organizer/release-secret.txt`
(gitignored) holds it, and `organizer/verify.py` uses it to check
submissions.

`verify.sh` drives the real exploit chain end-to-end: anonymous SMB
recon recovers a leaked NTLM hash, a genuine **pass-the-hash** GraphQL
login uses that raw hash string as the credential (never cracked back
to plaintext), a GraphQL over-fetch bug (`record.internalNotes` with no
per-field authorization check) leaks a second, distinct Linux SSH
credential, and the final privesc is a GTFOBins `perl` escape
(`exec "/bin/sh", "-c", "..."`) -- deliberately not reusing any
GTFOBins binary already used elsewhere in this project. GraphQL request
bodies are built with Python's `json.dumps` rather than hand-escaped
bash string nesting, which is exactly the kind of fragile quoting that
silently broke an earlier box's own inline-code GTFOBins escape in this
project.

## Layout

```
vm/
    images/            base cloud image (downloaded, gitignored, large)
    cloud-init/        user-data.yaml, meta-data.yaml, network-config.yaml
                       (committed -- this IS the reproducible setup)
    seed/              generated cloud-init seed.img (gitignored)
    disks/             the VM's writable qcow2 disk (gitignored, large)
    keys/              build-only SSH keypair (gitignored -- never shared
                       with players; regenerate your own if rebuilding)
    scripts/
        box.sh                full build in one command (create -> boot
                               -> provision -> verify -> export -> OVA)
        create-disk.sh         build the disk + seed from the base image
        boot-vm.sh             start the VM (host-only networking, 2GB RAM
                               -- a real AD DC needs more than the 1GB
                               default every simple single-host box uses)
        stop-vm.sh             clean shutdown
        provision.sh           (host) deploy both "hosts'" own content via SSH
        remote-provision.sh    (runs inside the VM) actual setup logic for
                               BOTH original hosts -- see the design note
                               above. NOT safely re-runnable against an
                               already-provisioned domain -- rebuild the
                               disk from scratch (create-disk.sh --force)
                               to retry.
        verify.sh               proves all 10 flags work, over SSH, incl.
                               the real pass-the-hash GraphQL login and
                               the perl GTFOBins escape
        export-vm.sh            snapshot + flatten to a standalone qcow2
        export-ova.sh            package that into a standard OVA
```

## Build from source

```
cd vm
# put ubuntu-24.04-server-cloudimg-amd64.img in images/ first
# put your own ed25519 keypair in keys/ctfbuilder_ed25519[.pub],
# and reference the .pub in cloud-init/user-data.yaml
# generate a release secret: openssl rand -hex 32 > ../organizer/release-secret.txt
./scripts/box.sh
```

Or run the individual steps by hand (same sequence `box.sh` runs):
`create-disk.sh` -> `boot-vm.sh` -> `provision.sh` -> `verify.sh` ->
`export-vm.sh` -> `export-ova.sh`.

Before committing or uploading, run `../scripts/check-flag-leak.sh`
from the repo root to confirm no real flag value ever landed in the
tracked source tree.

## Using the pre-built OVA

Download the `.ova` from this repo's Releases page, then File > Import
Appliance in VirtualBox (or Open in VMware Workstation/Fusion). Power
it on and wait for boot -- a real AD DC takes longer than a simple
single-host box, budget a couple of minutes. Find its IP (depends on
your chosen networking mode) and browse to SMB (445/139), the GraphQL
API (4000), or SSH (22 for build-only key access -- players use 2222
for `boadmin`, once they have the credential).

**This is an intentionally vulnerable machine. Import it only on an
isolated network.**
