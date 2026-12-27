# Setting up a server

The servers are dor-lomin (Morwen), taniquetil (Manwë), Rivendell and
esgaroth. cloud-init does a server's first boot, and the Ansible playbook in
[`ansible/`](../ansible) does the rest, from the laptop only, never from GitHub
or the mini. Ansible owns the system; its last step applies this repo as
`server`, which owns the home folder. Only the new dor-lomin has been set up
with it so far (see [Snags from the new dor-lomin](#snags-from-the-new-dor-lomin));
taniquetil, Rivendell and esgaroth haven't.

The other guides: [the mini](setup-mini.md) and [personal Macs](setup-macs.md).
Back to the [README](../README.md).

## Before any server

From `ansible/`, once:

```sh
uv run ansible-galaxy collection install --no-deps -r requirements.yml
```

A run's last step clones this repo onto the server, so the repo has to stay
public on GitHub, readable without credentials; without it a first run fails
at the very end, after all the hardening is done. A full run takes about 48
minutes from the laptop, most of it the `nmap` scan.

## A new server

1. `uv run ansible-playbook cloud-init.yml -e out=<file>` writes its
   user-data with the login key from `keys.yaml`: your admin user, key-only,
   no password, no `ubuntu` account. Check it with `cloud-init schema -c
   <file>` on any Ubuntu machine and paste it into the provider's user-data.
   A provider that takes no user-data and hands over a default user with a
   password instead, as OVH does with `ubuntu`: skip the paste, and after
   step 2, with 22 open in the provider's firewall if it has one, log in
   once by hand with `ssh -o PubkeyAuthentication=no -p 22 ubuntu@<address>`
   and `exit`. Check the host key it shows against the provider's console,
   and set a new password if the provider asks for one: Ansible can do
   neither, since it refuses a password login to a host key it doesn't know
   and has no terminal for a password change. Then run `uv run
   ansible-playbook bootstrap.yml -e target=<name> -e first_user=ubuntu -k
   -K` once. `-k` asks the default user's password and `-K` its sudo
   password (Enter reuses the first). It leaves the server as the user-data
   would: your admin user with the login key and passwordless sudo, password
   login off, and no `ubuntu`. It removes `ubuntu` only after your admin user
   has logged in with the login key, and turns passwords off only after
   that, so a run that stops while `ubuntu` is still there can be run again
   (if the server restarted in between and `ubuntu` can't log in any more,
   your admin user can: go on with step 3 and run `sudo userdel -r ubuntu`
   there). One that stops after `ubuntu` is gone has done its part, unless it
   stopped at your admin user's login after sshd's reload, which needs the
   provider's console: go on with step 3, whose run turns password login off
   and removes the sudoers file. While
   the server's DNS name still points at another machine, give this run and
   site.yml's `-e hosts_file=<a copy of hosts.yaml whose address for it is
   its IP>`, and, since no `Host` block in the SSH config matches the IP,
   `--private-key ~/.ssh/login.pub --ssh-common-args='-o IdentitiesOnly=yes'`
   so ssh offers the login key alone.
2. Add the server to `home/.chezmoidata/hosts.yaml` and give it
   `ansible/hosts/<name>.yml` and a line in `ansible/packages.yml`
   (`tests/ansible.sh` fails until both exist). Make its DNS record (and any
   AAAA record) too: the playbook connects by name. Then `chezmoi apply` on
   the laptop, for its SSH config.
3. Open the server's SSH port in the provider's own firewall, if it has one.
   Then `uv run ansible-playbook site.yml -e target=<name> -e first_port=22`.
   The first connection asks you to trust the server's host key on 22; check
   it against the fingerprint the provider's console shows. The run opens the
   new SSH port in UFW, moves sshd to it, trusts the same host key on the new
   port, reconnects there and only then closes 22. At the end it asks for a
   sudo password and removes cloud-init's passwordless sudo. Keep that
   password in 1Password: the provider's console takes it if SSH ever fails
   (see [Everything lost](#everything-lost)). A run that stops at "Wait until
   the new port answers" is finished by the next run without `first_port`.
   Close 22 in the provider's firewall too.
4. On a server that deploys, the run also sets up `deploy`'s checkout. It
   pins GitHub's host keys, makes a read key for each repo `deploy` fetches
   (one each, since GitHub takes a deploy key on one repository only) and
   prints every key GitHub doesn't take yet, or says it couldn't ask when
   GitHub doesn't answer; its last play lists where each repo stands. Add each to its repo as a read-only deploy
   key (Settings → Deploy keys), then run again: that run clones the checkout
   at `deploy_repo` and makes the folders its containers write in
   (`deploy_owned_dirs`). A key taken off GitHub later sends that repo's
   fetches back the way they went before, at the next run. A repo moved to
   `deploy_retired_repos` loses its read key, alias and URL rewrite at the
   next run; delete its deploy key on GitHub by hand. For Húrin, add
   the age key the run printed to the repo's `.sops.yaml` and
   [re-seal](#re-sealing-secrets) its secrets. Rivendell and Manwë read
   1Password and have no sealed secrets.

Until a first run has finished, the admin user has no password, so a provider
console can't log in; after it, the console takes the sudo password.

## Every run after

For the existing servers, and a new one after its first run:

```sh
uv run ansible-playbook site.yml -e target=<name> -K
```

A second run changes nothing. `--check` shows what a run would change, without
the checks and Lynis, which need a real run, and without asking GitHub about
`deploy`'s read keys, so it shows no key, clone or switch to an alias;
`--skip-tags lynis,scan` skips the slow parts, and `--tags scan` runs only the
scan, from the laptop, without logging in to the servers. A run cut off during a
port move finishes it the next time. Where sudo is sudo-rs and `sudo.ws` is
installed, as on Ubuntu 26.04, the run becomes root through `sudo.ws`, the
original sudo Ubuntu keeps beside it, since Ansible can't read sudo-rs's
password prompt. Without `sudo.ws`, a sudo-rs server works only while its sudo
takes no password.

Keep a second SSH session open to the server for the whole of any run. The run
counts on it if the new port or a new sshd turns out not to take logins.

## Snags from the new dor-lomin

Setting up the new dor-lomin (OVH, Ubuntu 26.04) on 2026-12-10 hit each of
these. [#113](https://github.com/ctejada10/dotfiles/issues/113) tracks taking
the hand steps out of the setup.

**Before the first run**

- OVH takes no user-data and hands over `ubuntu` with a password. Use
  `bootstrap.yml` as step 1 of [A new server](#a-new-server) says (#109).
- Cloudflare's DNS record was proxied at first, so the name led to
  Cloudflare's address, not the server's, and SSH by name never reached it.
  A server's record is "DNS only", except Rivendell's, which is Cloudflare's
  tunnel for its web apps: the Macs reach Rivendell at the IP that
  `run_after_66-ssh-local` writes into `~/.ssh/config.local` from 1Password,
  and the scan follows the address SSH resolves.
- Two 1Password items with the same title make `op read` refuse to choose.
  Keep one item per title; archiving the extra isn't enough for a service
  account (below).
- In `op read ... | pbcopy`, a failed `op read` prints its error to the
  terminal, the pipeline still exits 0, and the clipboard doesn't hold the
  secret. A password prompt that refuses a pasted password right after is the
  first thing to suspect. Check with `op read ... >/dev/null` first, and clear
  the clipboard with `pbcopy < /dev/null` after a paste.

**During the first run**

- A first run that stops before the ssh role leaves sshd on 22. Run it again
  with `-e first_port=22`; without it, the run tries 6969 and gets
  "Connection refused".
- The last step's `chpasswd` refused the admin user's sudo password as weak:
  passwdqc enforced its rules on root too. Fixed by `enforce=users` in the os
  role (#110).
- The port scan wanted every declared port open, but nothing listens on 80
  or 443 until the server's proxy runs, so it failed, and that skipped the
  last play, which says where each repo's checkout stands and points back to
  the read key printed earlier. Fixed so the scan fails only on
  a port that answers undeclared (#111).
- The scan took about 46 minutes. `--skip-tags scan` (or `lynis,scan`) leaves
  it out of a run. Running it alone with `--tags scan` needs #112 (below).
- Ubuntu 26.04 makes sudo-rs its `sudo`. sudo-rs wraps Ansible's password
  prompt in its own text and Ansible doesn't recognise it, so once the first
  run has removed passwordless sudo, a run with `-K` times out after 12
  seconds at its first `become` task (fact gathering). Until #112 picks the
  classic sudo on its own, add `-e ansible_become_exe=sudo.ws` to every run
  that needs `-K` on such a server.
- `--tags scan` alone scans nothing on main: the play that builds the
  inventory isn't tagged, so the scan finds no servers. #112 fixes that.

**After the run**

- The checkout is cloned only once GitHub takes `deploy`'s read key, and a
  run without it ends with no error and no checkout. Add the key the run
  printed, run again, and check with
  `ssh -t <server> 'sudo -u deploy ssh -T git@github-<repo>'`.
- Tailscale was joined by hand (`sudo tailscale up` and a browser login), and
  the tailnet policy's tags and grants were added in the admin console.
- A check of `deploy`'s files run as the admin user fails, because `deploy`'s
  home is mode 0750. Run it as `deploy`:
  `ssh -t <server> 'sudo -u deploy sh -c "test -d ~/morwen && echo ok"'`.

**Morwen's first deploy**

- Morwen's `setup.sh` said "not signed in" while 1Password was signed in:
  with the app integration, `op whoami` says so until `op signin` has run in
  that shell. Run `op signin` first.
- The server's service account reads items by title and sees only the vaults
  it is granted. An item kept in Private wasn't found, and an archived item
  with the same title as a live one made the read fail with "deleted or
  archived". Copy each item into Morwen's vault, and rename archived
  duplicates (to `archived-<id>`) so no title matches twice.
- A deploy failed with "another deploy is running" long after the last one
  ended: `op` left `op daemon` running, and it held `deploy.sh`'s lock.
  `ssh -t dor-lomin 'sudo -u deploy pkill -x op'` clears it until
  morwen#332 lands.
- Every job that called out over HTTPS logged Unreachable: the image had no
  CA bundle, so every TLS handshake failed certificate verification.
  morwen#333 adds it; until it lands, Morwen's HTTPS calls fail.
- `gh run watch` right after `gh workflow run` picked the previous run,
  since the new one wasn't listed yet. Wait a few seconds, or pass the run's
  id.

## Before the first run on taniquetil and Rivendell

Read-only checks, each for something a replica couldn't show, for a server
with an old install under it. Manwë's taniquetil is a fresh VPS (see
[A new taniquetil for Manwë](#a-new-taniquetil-for-manwë)), as the new
dor-lomin was, and needs none of these: the lines about taniquetil below are
about the VPS that was called dor-lomin, which Manwë no longer moves to.

- `ssh -v -o PreferredAuthentications=publickey -p <port> ctejada@<address> true`
  logs in as the playbook does, with keys only: it offers the login key and
  nothing before it, and says `Authenticated to ... using "publickey"`.
  Without that option a key the server turns down falls through to the
  password prompt, which the playbook never answers, so the run would stop at
  its first task. If it fails, add the `login` key from `keys.yaml` to
  `~/.ssh/authorized_keys` there first (on taniquetil, through the link into
  the old checkout). The run lowers MaxAuthTries to 2, so a client that
  offers two wrong keys first is disconnected once sshd restarts.
- On the laptop, `ssh-keygen -F '[<address>]:<port>'` shows an `ssh-ed25519`
  key, and `ssh-keyscan -t rsa -p <port> <address> | ssh-keygen -lf -` says
  3072. An RSA key of any other size is replaced.
- `sudo ufw show added`: rules stored while UFW was off go live when the run
  turns it on. Find out why it was turned off first. On taniquetil, fail2ban
  bans through UFW for 30 minutes, every port included, and those bans start
  working once UFW is on.
- `sudo journalctl -u ssh --since -30d | grep -oE 'Accepted [^ ]+ for [^ ]+' | sort | uniq -c`
  counts every login by method and account; if the journal doesn't reach
  back that far, run the same `grep` over `sudo zcat -f /var/log/auth.log*`.
  After the run only your user and `deploy` may log in (`AllowUsers`), root
  not at all, and `ubuntu` loses its passwordless sudo, so any other account
  in that list is cut off. Password login goes too, on Rivendell as on
  taniquetil, and both `password` and `keyboard-interactive/pam` there are
  passwords: any device that still logs in with one needs its key in
  `keys.yaml` first (see [Phones and tablets](#phones-and-tablets)), and the
  run refuses to turn password login off until every device listed there has
  a key. From the phone and the iPad, log in to taniquetil with Blink before
  the run.
- `sudo find /root /home -maxdepth 2 -name .netrc`: the run deletes them.
- How `deploy` fetches today, which the run leaves alone until GitHub takes its
  new read key: `sudo ls -la ~deploy/.ssh`, `sudo cat ~deploy/.ssh/config`,
  `ls /etc/ssh/ssh_config.d` and `sudo -u deploy git -C <deploy_repo> config
  --get-regexp '^(remote|submodule|url|core)\.'`. If `~deploy/.ssh` already
  holds a `github_manwe` or `github_rivendell`, rename it, and whatever names
  it, first: the run makes its
  read keys at those names, leaves a repo alone when the key there isn't one
  it made (its comment isn't `deploy@<server> <repo>`), and fails at its end
  naming it. The switch to the new key rewrites only URLs written
  `git@github.com:<owner>/<repo>.git`: Rivendell's origin must read
  `git@github.com:ctejada10/rivendell.git`. Set it to that form first, or
  once GitHub takes the key the run fails at its very end, after everything
  else is set up, naming the URL. A `core.sshCommand` there decides how Git
  connects whatever the alias says, and the run
  fails the same way while one is set; take it out first. If today's fetch
  depends on that URL or that setting, change it after GitHub has the new
  read keys, right before the run that switches to them, not before the run
  that prints them: until that switch `deploy` still fetches the old way.
- On taniquetil `~/.ssh` and `~/.gnupg`, and on Rivendell `~/.gnupg`, link
  into the old checkout, `~/src/tilde`, and the run replaces only the shell,
  Git and tmux links: `find ~ -maxdepth 3 -lname '*src/tilde*'` lists what
  still points there. Until `~/.ssh` is a real folder, the run writes the
  login key through the link into the old checkout. Before `~/src/tilde` is
  deleted, reset or pulled, with a second session open, make both real
  folders:
  `for d in ~/.ssh ~/.gnupg; do [ -L "$d" ] && cp -aT "$(readlink -f "$d")" "$d.new" && rm "$d" && mv "$d.new" "$d"; done`.
  `cp -a` keeps each folder's owner and modes, which sshd checks. Test a new
  login from another terminal before closing the first.
- On taniquetil, `sudo grep -r manage_etc_hosts /etc/cloud
  /var/lib/cloud/instance/`: if it's set, cloud-init puts the old name back
  in `/etc/hosts` at every boot.
- On Rivendell, `tailscale debug prefs` and `sudo iptables -t nat -S
  PREROUTING`: the run makes reverse-path filtering strict and turns IPv6
  forwarding off, which matters if it forwards anything into the tailnet.
- On Rivendell, 80, 443 and 32400 will answer over IPv6 too once UFW allows
  them by name; today UFW drops them there.
- On Rivendell, `apt-get -s remove cups cups-browsed cups-daemon` shows what
  goes with CUPS. The run also moves Docker to its own noble repository, so
  the next `apt upgrade` by hand offers Docker 29 and restarts dockerd; hold
  the packages or plan for it.

On Rivendell, `deploy`'s old age key, from the day `SOPS_AGE_KEY` went into
GitHub, is already moved aside, and the deploy reads 1Password instead of
SOPS. Delete `~deploy/.config/sops/age/keys.txt.old` if it is still there.
Then look in your own home there: `ls -la ~/.config/sops/age/`. A `keys.txt`
there is a copy of a personal age key, and that `~/.config` is mode 777, so
any account on the server can replace what's in it. Nothing on Rivendell reads
it, so delete it and take the write bit off for others:
`chmod go-w ~/.config`.

The old tilde's secure-mode timer restarts sshd every minute on taniquetil
until the run stops it, so a run can stop early as unreachable; run it again.
Once Rivendell is key-only, Húrin's plex-collection-suggest can't log in to it
with its password, so its Rivendell step fails until the task *Stop Húrin
writing into the old checkout* replaces that login.

## What a run does

- devsec.hardening's SSH and OS roles, pinned at 11.0.0. Key-only login,
  root login off, `AllowUsers`, no agent forwarding; TCP forwarding stays on
  for VS Code's Remote-SSH and ProxyJump. sshd listens on IPv4 and IPv6, as
  today, keeps Ubuntu's 3072-bit RSA host key, and gives files made over SFTP
  (and so scp) Ubuntu's umask of 022. Key exchange follows
  `home/.chezmoidata/kex.yaml`, post-quantum first, less what the server's
  `ssh -Q kex` doesn't list; devsec's own list for OpenSSH 8.5 and later
  leaves out ML-KEM. `sshd -T` and the SSH units' state are checked after.
- UFW, one named rule at a time, never reset. Docker and Tailscale come from
  their own apt repositories, each key checked against the fingerprint in
  `pins.yml`; chezmoi, sops and age are pinned by checksum.
- Unattended upgrades reboot for a new kernel at each server's
  `reboot_time`; Rivendell's containers restart themselves after it, Samba
  included: it's published on the Tailscale address, which tailscale0 may not
  hold yet when Docker starts at boot, so the run lets Docker bind that
  address early (`net.ipv4.ip_nonlocal_bind`). CUPS goes, and apport is turned
  off, since it turns setuid core dumps back on at every boot.
- Docker keeps containers running while dockerd restarts (`live-restore`), so
  a reboot leaves them to the end of shutdown, and one whose main process
  ignores SIGTERM, as a shell script running as PID 1 does, holds the reboot
  90 s. `init: true` on that compose service fixes it.
- Side effects of the OS role: `/proc` is mounted `hidepid=2`, so `ps` and
  `htop` as your user show only your own processes, not containers or
  services; where password login is off, five wrong sudo passwords lock sudo
  for ten minutes (SSH isn't affected); every account's `.netrc` and
  `.rhosts` are deleted; auditd keeps five audit logs of 6 MB in
  `/var/log/audit` and deletes the oldest; and from the next boot `/tmp` is
  a tmpfs of up to half the memory, emptied at every boot. Whatever the
  disk's own `/tmp` holds at that first reboot stays on the disk under the
  tmpfs, out of sight and never cleared, so empty it of anything large
  before you reboot.
- A deploy part on the servers that deploy: the `deploy` user, sops, age,
  and a post-quantum age key made on the server, whose public half the run
  prints. Where
  the host file sets `deploy_op_token_ref` (Rivendell and taniquetil), also
  1Password's CLI, pinned by checksum, and the service account token that reference names,
  read from 1Password on the laptop. A run therefore asks the laptop's
  1Password to unlock, `--check` included. Its
  deploy gate runs a commit's `scripts/deploy.sh` to the end even when the
  workflow's connection drops, so cancelling a run doesn't stop a deploy
  half-way; the last deploy's output is in
  `~deploy/.local/state/deploy-gate/last-deploy.log`.
- Lynis on the first run and on every run after, with both scores shown.
  The reports stay on the server, in `/var/log`.
- From the laptop, an `nmap` of each public address that fails when a port
  answers that isn't the SSH port or in `public_ports`, which catches Docker
  publishing past UFW. A declared port with nothing listening yet passes, and
  so does a scan that finds nothing open.

The only Claude Code plugin on the servers is pstack.
Sessions there default to `opusplan` and get the opus-escalation and
repo-scout agents, as on the laptop ([its guide](setup-macs.md#claude-code-on-the-laptop)).

## Not yet, on purpose

- **Docker's default address** stays `0.0.0.0` on Rivendell until its compose
  file publishes its public ports with an explicit `0.0.0.0:`; then set
  `docker_loopback_default: true` in its host file. Docker settings apply at
  its next restart, which the playbook never does.
- **Joining the tailnet**: on a server with `tailscale: true`, Tailscale is
  installed, not logged in.
- **esgaroth**: the run stops at its first check unless it runs Ubuntu or
  Debian, and before UFW goes on unless Tailscale is logged in there, since SSH
  then comes from the tailnet only. Its home-network ports in
  `ansible/hosts/esgaroth.yml` (Home Assistant's 8123 for now) need checking
  before its first run.
- **The deploy key** that can only ask the gate for a deploy. The steps are in
  [Moving a repo's deploy to the gate](#moving-a-repos-deploy-to-the-gate).

## Moving a repo's deploy to the gate

The deploy key that can only ask the gate for a deploy goes in, in this order.

1. Add the age key the run printed to the deploy repo's `.sops.yaml` and
   [re-seal](#re-sealing-secrets), since the gate decrypts with the server's
   own key. Rivendell reads 1Password instead, and skips the re-seal: its
   values go in the vault "Rivendell", and a read-only service account,
   `rivendell-deploy`, may read that vault and nothing else. Make it with
   `op service-account create rivendell-deploy --vault Rivendell:read_items`
   and keep its token in your Private vault as the `credential` field of
   "Service Account - Rivendell Deploy", which `deploy_op_token_ref` names. The
   run reads it there, on the laptop, and writes it to
   `/etc/rivendell/op-token`, readable by root and `deploy` only.
2. Make the new key in 1Password, one per repo:
   `op item create --category "SSH Key" --title "SSH Key - Hurin Deploy" --vault Private --ssh-generate-key ed25519`.
   Rivendell's is "SSH Key - Rivendell Deploy". Set the host file's
   `deploy_public_key_ref` to its public half,
   `op://Private/SSH Key - Hurin Deploy/public key`, and run: the run reads it from
   1Password on the laptop. A host file never holds the key itself.
3. In the repo's settings, make an environment named `production` whose
   deployment branches are limited to `main` (Settings → Environments → New
   environment, then Deployment branches and tags → Selected branches →
   `main`): the deploy job runs in it, so no other branch's workflow can read
   the key. If `production` is already listed, a Deploy run made it by running
   first, with no branch rule; set the rule all the same.
4. Set the secret there straight from 1Password, so the private half never
   touches a disk or the screen:
   `op read "op://Private/SSH Key - Hurin Deploy/private key?ssh-format=openssh" | gh secret set VPS_SSH_KEY --env production -R ctejada10/hurin`.
   The same line sets it again when a repo is recreated.
5. Add the Actions variables the gate's workflow reads: `VPS_HOST`,
   `VPS_PORT` and `VPS_USER`, which today's workflow reads as secrets (Húrin's
   writes its port in as 6969), and `VPS_HOST_KEY`, set to what the run
   printed.
6. Only then merge the change that moves the repo's Deploy workflow to the
   gate, while no Deploy run is in progress: the old workflow's runs neither
   wait in the new one's queue nor take the gate's lock. The first deploy
   through the gate is the Deploy run that starts by itself once CI passes on
   the merge (Húrin's CI takes 11 to 14 minutes); a Run workflow before the
   merge runs the old workflow and proves nothing about the gate. If that run
   stops on a setting, fix it and re-run it. The repo's commits need an
   executable `scripts/deploy.sh`, or the gate refuses them.
7. Once it passes, on taniquetil, where Húrin was built, run `docker builder
   prune -af` once as `deploy`: deploys before the gate left the decrypted
   files in Docker's build cache.
8. Delete the repository-level secrets today's workflow used, which the
   gate's doesn't read: `VPS_SSH_KEY` (today's key), `SOPS_AGE_KEY` (the age
   key it decrypts with), `VPS_HOST`, `VPS_USER`, and `HEALTH_API_KEY` on
   Húrin or `VPS_PORT` on Rivendell. Until they are gone, re-running a Deploy
   run from before the merge runs the old workflow, around the gate.
9. Put today's unrestricted key in `deploy_retired_keys` and run again, which
   takes it out.
10. The keys `deploy` fetched with before stay on GitHub until you delete
    them. A run that couldn't ask GitHub still passes, and so does a deploy on
    the old key, so go by the list the run prints at its end ("Say where each
    repo deploy fetches stands"): each repo there must say GitHub takes its
    read key and Git fetches it through its alias.
    `sudo -u deploy git -C <deploy_repo> remote get-url origin` then prints
    `git@github-hurin:ctejada10/hurin.git` (on Rivendell
    `git@github-rivendell:ctejada10/rivendell.git`). Once a
    run has passed with every line saying so and a deploy through the gate
    has passed, delete hurin's `hurin-server-repo-access` and rivendell's
    `github-actions-deploy` (Settings → Deploy keys). rivendell's can also
    push, so check its last use there first for a push nothing explains.

## Phones and tablets

Each phone and tablet logs in to the servers and the mini with a key of its
own, held by Blink Shell. The iPhone's and the iPad's are RSA keys, not Secure
Enclave ones. For a new device, make the key in the Secure Enclave, so its
private half never leaves the device.

1. In Blink, type `config`, then Keys, +, Generate SE Key, named after the
   device. Copy the key's public half (it starts `ecdsa-sha2-nistp256`) and get
   it to the laptop with Universal Clipboard or AirDrop.
2. Put it in `home/.chezmoidata/keys.yaml` under `ssh.devices`, on that
   device's line (`iphone`, `ipad`, or a new name), and push it like any other
   change.
3. On the laptop, `chezmoi update --init`, then from `ansible/`, one server at a
   time, `uv run ansible-playbook site.yml -e target=<name> -K`: `-K` asks
   once and gives every server in the run the same sudo password. On the
   mini, `chezmoi update --init` writes its `authorized_keys`.
4. From the device, log in to each server and to the mini. For the mini, and
   for esgaroth, the device needs Tailscale and a host in Blink, as
   [SSH from the iPhone and iPad](setup-mini.md#ssh-from-the-iphone-and-ipad)
   describes.

A device whose line is empty has no key yet, and the playbook won't turn
password login off on a server that still takes passwords until every device
has one.

**A new device in place of an old one.** Make the new key as above and put it
on that device's line. Move the old public half to `ssh.retiredLogin`: each
server's next run takes it out of `authorized_keys`, and the mini's next apply
drops it, since chezmoi writes that whole file. Wipe the old device once the
new one logs in everywhere.

**A lost device, away from the laptop.** From the other device, take the lost
key out on each server and on the mini, with the long middle part of the lost
key in place of `<key>` and each machine's address, port and user from
`hosts.yaml`:

```
ssh -p <port> <user>@<address> "sed -i.bak '\|<key>|d' ~/.ssh/authorized_keys"
```

Back at the laptop, move it to `ssh.retiredLogin` as above before anything
applies on the mini, whose next apply would otherwise put it back.

### Everything lost

The login key lives in 1Password, not on the laptop. On any Mac, sign in to
1Password and turn on its SSH agent (Settings, Developer), and to Tailscale for
esgaroth and the mini, then log in as from the laptop and add the new devices'
keys. If SSH itself fails, each VPS's provider console takes
the admin user and its sudo password, also in 1Password.

## Re-sealing secrets

Rivendell and Manwë read 1Password and have no sealed files, so this section is
Húrin's alone. Once Húrin's first re-seal is done, every sealed file in it
opens with two keys: the personal age key, which lives only in 1Password as "Age Key -
Dotfiles" (its public half is in `home/.chezmoidata/keys.yaml`), and
the key of the server it deploys to, which the playbook makes on that server
and whose public half its run prints.

Both are post-quantum, `age1pq1…`, since a sealed file sits in a repo anyone
with access can copy. sops 3.13 seals to them and opens with them. A server
whose deploy already had a classical key keeps it next to the new one, so
what is sealed to the old key still opens, and the run says which key to put
in `.sops.yaml` in its place. Once no sealed file needs the old server key,
delete its three lines (two comments and the key) from
`~deploy/.config/sops/age/keys.txt` by hand. No Mac keeps the personal key on disk. On the mini,
1Password's CLI integration stays off except during a re-seal or a MonoLisa
upgrade, Claude Code denies `op`, and the rules every agent there reads
(`~/.codex/AGENTS.md`, Codex's and Claude Code's alike) forbid it. To add a
server's key, replace a server or drop an old key:

1. In a worktree of the repo on the mini, put the new public half in
   `.sops.yaml` next to the one it replaces.
2. Turn 1Password's CLI integration back on on the mini for this step, then in
   that worktree run
   `SOPS_AGE_KEY="$(op item get 'Age Key - Dotfiles' --vault Private --fields label=password --reveal)" make secrets-reseal`
   and turn the integration off again. Húrin's first re-seal is the
   exception: until then the personal key doesn't open its blobs. Tilde's old
   key (`age1qmu9…`), kept in the note of "Age Key - Tilde", opens Húrin's,
   so that run reads `op://Private/Age Key - Tilde/notesPlain` instead, and the
   old keys step 3 removes are that one and `age198t3…`.
3. Commit, push and open the PR. Once a deploy passes with the new key, remove
   the old one from `.sops.yaml` and re-seal the same way.

Húrin has no `secrets-reseal` target yet; it comes with the work that moves
its deploy to the gate. It runs `sops updatekeys -y` on every sealed file,
which never writes a plaintext to disk, and two things come first. sops picks
a `.sops.yaml` rule by the name it's given, here the sealed file's, and
Húrin's rules for the job list and the two settings files match only the
plaintext names, so `updatekeys` stops with "no matching creation rules
found". And Húrin's whole-file blobs need `--input-type binary`, or sops
writes them back as YAML, which the deploy's
`sops --decrypt --input-type=binary` can't read.

## Metrics

Every machine this repo sets up runs node_exporter on :9100, reachable from
the tailnet only. Prometheus on taniquetil, part of Manwë's stack, scrapes it
there by the machine's Tailscale name, and Manwë finds the machines itself
through Tailscale's API: every Linux and macOS device seen in the last 7 days.
Nothing in ctejada10/manwe lists them. A new machine reaches Manwë's Machines
card and Grafana in two steps:

1. Join the tailnet.
2. Apply this repo: `chezmoi apply` on a Mac, `site.yml` for a server.

Manwë shows it within 5 minutes.

- **A server** gets `prometheus-node-exporter` from the playbook's
  node_exporter role, which runs once UFW is on. It starts at boot with the
  package's empty `ARGS`, so it listens on every address; the checks role fails
  the run if it isn't so. UFW denies 9100 from
  outside and allows everything on `tailscale0`, and the scan after each run
  fails if 9100 answers on a public address. taniquetil's UFW also lets
  private addresses in, since Prometheus scrapes its own host from a Docker
  network.
- **A Mac** gets Homebrew's `node_exporter`, run by a LaunchAgent on
  127.0.0.1:9100, and the apply publishes it on the Mac's tailnet address with
  `tailscale serve` once Tailscale is signed in.

To leave a machine out, add its name to `nodeExporterOptOut` in
`home/.chezmoidata/hosts.yaml`. A server's next `site.yml` run removes the
package. A Mac's next apply removes the LaunchAgent's file; stop what runs
with `launchctl bootout gui/$(id -u)/com.carlosetejada.node-exporter` and
`tailscale serve --tcp 9100 off`.

**When Manwë shows a machine down**, try `curl -s -m 5 http://<name>:9100/metrics | head -1`
from taniquetil:

- *Connection refused* (or, on a Mac, an empty reply, since `tailscale serve`
  takes the connection first): nothing serves :9100. On a server, read
  `systemctl status prometheus-node-exporter`; on a Mac,
  `launchctl print gui/$(id -u)/com.carlosetejada.node-exporter` and
  `tailscale serve status`. Applying this repo again fixes both.
- *A timeout*: the connection never arrives. Check the 9100 grant in the
  [tailnet policy](setup-mini.md#the-tailscale-admin-console), and on a server
  `sudo ufw status` for its `tailscale0` rule.

## A new taniquetil for Manwë

Manwë runs on a fresh VPS named taniquetil, set up as the new dor-lomin was.
Its host file, `ansible/hosts/taniquetil.yml`, and its entry in `hosts.yaml`
(port 6969) are already here. Once, by hand, in this order:

1. In 1Password's Private vault, make "SSH Key - Manwe Deploy" and
   "Service Account - Manwe Deploy", the token of a read-only service account
   for the Manwe vault, in its `credential` field, as steps 1 and 2 of
   [moving a deploy](#moving-a-repos-deploy-to-the-gate) do. The run reads both
   on the laptop and stops without them. Keep one item per title (see
   [Snags](#snags-from-the-new-dor-lomin)).
2. Create the VPS. A provider that takes user-data gets `cloud-init.yml`'s
   output now, as step 1 of [A new server](#a-new-server) says. Then point
   `taniquetil.middlearth.io` at it, "DNS only". If the name pointed at another
   machine before, drop its old host keys on the laptop:
   `ssh-keygen -R taniquetil.middlearth.io` and
   `ssh-keygen -R '[taniquetil.middlearth.io]:6969'`. Then `chezmoi apply`.
3. Finish steps 1 and 3 of [A new server](#a-new-server) (`bootstrap.yml`
   when the provider took no user-data). The first run has no `-K`, since
   the admin user has no password yet and sudo needs none:
   `uv run ansible-playbook site.yml -e target=taniquetil -e first_port=22`.
   It ends by setting the sudo password, so every run after it drops
   `first_port` and adds `-K`:
   `uv run ansible-playbook site.yml -e target=taniquetil -K`. Add the read key
   the first run prints to ctejada10/manwe as a read-only deploy key, and run
   again until the last play says GitHub takes its read key and Git fetches it
   through `github-manwe`; that run clones the checkout. `--skip-tags scan`
   saves the long scan on runs in between.
4. `sudo tailscale up --ssh --advertise-tags=tag:taniquetil` on taniquetil,
   turn off its key expiry, and check its grants and SSH rule in the
   [tailnet policy](setup-mini.md#the-tailscale-admin-console), so Prometheus
   reaches :9100 on the other machines.
5. Give ctejada10/manwe its `production` environment as in steps 3 to 5 of
   [moving a deploy](#moving-a-repos-deploy-to-the-gate), with
   "SSH Key - Manwe Deploy": `VPS_SSH_KEY`, and `VPS_HOST`, `VPS_PORT` (6969),
   `VPS_USER` (`deploy`) and `VPS_HOST_KEY`, set to what the run printed.
6. If the VPS that was called dor-lomin is still running, stop what runs there
   (`docker compose down`, never with `-v`) and cancel it at its provider once
   nothing on it is needed.

## Adding or renaming a server

**Adding one.** Choose its name, then add it to `home/.chezmoidata/hosts.yaml`,
which the laptop's SSH config and the Ansible inventory both come from, and
give it `ansible/hosts/<name>.yml` and a line in `ansible/packages.yml`. No
template changes. Then follow [A new server](#a-new-server).

**Renaming one.** Run `chezmoi init --prompt` on it, give the new name, then
`chezmoi apply`. Then check by hand:

- DNS, and the deploy workflows' host variables;
- the names Plex and Samba show;
- the old name's lines in `~/.ssh/known_hosts` on the laptop and the devices.
