# Case File 4: Two Sites

Case File 3 put a name on Meridian's domain. Case File 4 finds out the
domain has more than one site. A second Domain Controller —
"frontdesk," a regional branch's own AD server — is reachable from the
same foothold, and its SMB shares leak something Case Files 1 and 2
didn't: a credential already in NTLM hash form.

That's not something you crack. It's something you use directly — a
straight pass-the-hash authentication against a second, internal-only
host this branch keeps hidden behind frontdesk's own relayed ports.
That internal host runs a hand-rolled API, and the API over-fetches:
ask it for one field, it hands back several, including a Linux SSH
credential it had no business returning.

SSH in, escalate with what's lying around in sudo's own
misconfigurations, and Case File 4 is done. Two sites, one pattern:
Meridian builds things fast and never checks what they leak.
