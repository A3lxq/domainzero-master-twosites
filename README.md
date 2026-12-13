# Domain Zero Directory -- Two Sites

![banner](banner.jpeg)

**Difficulty: Master tier.** The fourth box of **Domain Zero
Directory**, a new 8-tier red-team game -- a separate ladder from
[The Halcyon Protocol](https://github.com/A3lxq?tab=repositories&q=synnefo-)
series, telling one escalating on-prem corporate red-team engagement
against the fictional "Meridian Systems" enterprise.

This box: a real Samba AD DC (`frontdesk`) leaks an NTLM-hash-format
credential via an SMB share; that raw hash is used directly as the
authentication material against a second, internal-only host
(`backoffice`)'s hand-rolled GraphQL API -- a genuine pass-the-hash
attack, no cracking needed. A GraphQL over-fetch bug on that same API
then leaks a Linux SSH credential; SSH foothold, sudo/GTFOBins
(`perl`) privilege escalation to root. `frontdesk` also relays
`:2222`->`backoffice:22` and `:4000`->`backoffice:4000` so the box
stays completable end-to-end over its own published ports alone. 10
real flags, no decoys.

> "GHOST-0 was never closed. Whoever opened that ticket thought it was
> one account. It wasn't." — see [`STORY.md`](STORY.md) for the full
> case file.

## Running it

This box is built and provisioned per-team by
[ctf-orchestrator](https://github.com/A3lxq/CTF-orchestrator) (Docker
or Kubernetes backend) -- this repo holds the box's own source
(`docker/frontdesk/`, `docker/backoffice/`, the per-team
`CTF_SECRET`/HMAC flag scheme) which the orchestrator pulls in as a
git submodule under its own `boxes-src/domainzero-master-twosites/`.

To build and run it standalone for testing, build both images and run
them on a shared user-defined bridge network with `backoffice` given
the network alias `backoffice`:
```bash
docker network create dz-twosites-test
docker build -t ctf-boxes/domainzero-master-twosites-backoffice:latest -f docker/backoffice/Dockerfile .
docker run -d --name backoffice --network dz-twosites-test --network-alias backoffice \
    -e CTF_SECRET=<any-string> ctf-boxes/domainzero-master-twosites-backoffice:latest

docker build -t ctf-boxes/domainzero-master-twosites-frontdesk:latest -f docker/frontdesk/Dockerfile .
docker run -d --name frontdesk --network dz-twosites-test --cap-add SYS_ADMIN --cap-add NET_ADMIN \
    -e CTF_SECRET=<any-string> \
    -p 445:445 -p 139:139 -p 389:389 -p 636:636 -p 88:88 -p 464:464 -p 53:53 -p 135:135 -p 3268:3268 -p 3269:3269 \
    -p 2222:2222 -p 4000:4000 \
    ctf-boxes/domainzero-master-twosites-frontdesk:latest
```

Note the required `--cap-add SYS_ADMIN --cap-add NET_ADMIN` on
`frontdesk` -- a plain `docker run` without these will fail during
the AD domain provision step.

## More

- [`STORY.md`](STORY.md) — the in-universe case file
