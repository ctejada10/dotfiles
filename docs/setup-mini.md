# Setting up the mini

The mini is amon-sul ("Amon Sûl"), a Mac mini at home with the `agent-mini`
role. It runs the agents with nobody watching:

- **Coding happens in T3 Code.** Claude Code plans and writes the code,
  Codex and Gemini 4 Neon review and judge it from other model families, and
  t3-pstack routes the work between them. The same threads show
  on the iPhone, the iPad and the laptop, and a push notification says when a
  turn finishes.
- **Everything else goes through Hermes**, an assistant you reach through its
  Telegram bot, Bree, read in Beeper. It reads Gmail, adds calendar events,
  keeps Todoist and Monarch, edits the vault and sends scheduled briefs.
- **It all runs on your subscriptions:** Claude Code on your Claude account,
  Codex and Hermes on ChatGPT, and Antigravity on a personal Google
  account. There is no Anthropic API key on the mini.

Once set up, it has no screen or keyboard. You reach it from the laptop over
SSH and Screen Sharing, from Blink on the iPhone and iPad over Tailscale, from
every device through T3, and through Telegram.

This guide merges the October 2026 *Mac mini Setup Guide* with what this repo
does, corrected for everything that didn't match when amon-sul was set up on
27 Oct 2026. Fixes still owed in the code are in
[ctejada10/dotfiles#3](https://github.com/ctejada10/dotfiles/issues/3). The
other guides: [servers](setup-servers.md) and [personal Macs](setup-macs.md).
Back to the [README](../README.md).

**Have on hand:** the mini's keyboard, mouse and a screen for the first day;
1Password unlocked on your phone; logins for your Claude account, ChatGPT,
GitHub, Dropbox, Tailscale, Telegram, Google Workspace, Todoist, Monarch and
Obsidian Sync; T3 Code, Telegram, Tailscale and Blink on the iPhone, and T3
Code, Tailscale and Blink on the iPad.
Optional: a dummy HDMI plug for Screen Sharing without a display, and an
Ethernet cable, steadier than Wi-Fi for a machine that's always on.

Claude Code runs on your work Claude account, so confirm with work that you
can use it for personal projects on a home machine.

## 1. Bootstrap

In this order:

1. Xcode command line tools: `xcode-select --install`.
2. Homebrew, then the lines it prints under *Next steps*, so `brew` is on your
   PATH for step 4. The apply replaces that `~/.zprofile` with its own.
3. 1Password, signed in, with CLI integration on. This is only for the first,
   attended setup: it fetches MonoLisa.
4. `brew install gh && gh auth login` (HTTPS). Git on the mini goes through
   `gh`, never through 1Password. If the browser step asks to grant access to
   the cad-accessibility organisation, grant it, or its repos won't clone.
5. The one-liner, answering `agent-mini`, `amon-sul` and `Amon Sûl`:

   ```sh
   sh -c "$(curl -fsLS get.chezmoi.io)" -- -b "$HOME/.local/bin" init --apply ctejada10
   ```

   Near the end it clones the mini's repos from GitHub into `~/src`. A clone
   that fails is named, and the next apply tries it again.

Then check:

- `op whoami`
- `chezmoi verify`
- `gh --version && git lfs version`
- `gh auth status` and `git ls-remote https://github.com/ctejada10/dotfiles`.
  The mini's Git doesn't use SSH, so `ssh -T git@github.com` doesn't apply.
- `git ls-remote https://github.com/cad-accessibility/cad-a11y`
- `ls ~/.claude`
- `sudo systemsetup -gettimezone` shows America/New_York
- `node --version` is v20 or later
- `~/.ssh/mini_signing.pub` exists (the apply makes it) and is on GitHub as a
  signing key. `gh auth login` doesn't grant the scope that takes, so this
  asks for it for one step and drops it again. Each `gh auth refresh` shows a
  code to enter at github.com/login/device:

  ```sh
  gh auth refresh -h github.com -s write:ssh_signing_key && gh ssh-key add ~/.ssh/mini_signing.pub --type signing --title amon-sul; gh auth refresh -h github.com -r write:ssh_signing_key
  ```

Once they pass and `ls ~/Library/Fonts/MonoLisa*` shows the font, turn off
1Password's CLI integration and its SSH agent on the mini. 1Password there can
open the whole Private vault, and the mini runs agents nobody is watching.

## 2. macOS for an always-on Mac

The goal is a Mac that comes back on its own, logged in, after a power cut, a
restart or an update.

### FileVault off, automatic login on

T3's service and Hermes's gateway start when your account logs in, and macOS
allows automatic login only with FileVault off. Start this first, since
decryption runs in the background.

1. `fdesetup status`. If it says `FileVault is Off.`, skip to step 4.
2. System Settings → Privacy & Security → FileVault → **Turn Off…**, and enter
   your password.
3. Run `fdesetup status` again until it says exactly `FileVault is Off.`, with
   no mention of deferred enablement.
4. System Settings → Users & Groups → **Automatically log in as** → your
   account, and enter your password. If it's dimmed, FileVault is still
   decrypting, or your account logs in with your Apple Account password and
   needs one of its own.
5. `defaults read /Library/Preferences/com.apple.loginwindow autoLoginUser`
   prints `ctejada`.

The trade-off is a disk that isn't encrypted at rest. Keep the mini somewhere
safe at home; its keys and logins can be revoked from the services if it's
ever stolen.

### Power, lock screen and updates

- **Power:** the apply sets it. `pmset -g` shows `sleep 0` and
  `autorestart 1`: no system or disk sleep, a restart after a power failure,
  and waking for network access.
- **Lock screen:** keep **Require password after screen saver begins or display
  is turned off** on. Background services keep running while the screen is
  locked.
- **Updates:** `defaults read /Library/Preferences/com.apple.SoftwareUpdate AutomaticallyInstallMacOSUpdates`
  should print `0`. If it prints `1`: System Settings → General → Software
  Update → **ⓘ** next to Automatic Updates, turn off **Install macOS
  updates**, and leave **Download new updates when available** and **Install
  Security Responses and system files** on. A surprise restart interrupts
  agents, so install macOS updates yourself once a month, and check this
  again after each one: that's when it tends to come back. Without device
  management the setting may not stick.

### Remote Login and Screen Sharing

The apply turns both on, for your account only. Screen Sharing needs one more
step by hand: the apply starts it from the command line, which opens port
5900, but since macOS 12.1 only System Settings can give it permission to show
the screen, so every connection fails with "Screen Sharing is not permitted"
(#3).

1. System Settings → General → Sharing: turn **Screen Sharing** off, then on.
2. Open its **ⓘ**. **Allow access for** stays only you, as the apply set it,
   and turn off **Anyone may request permission to control screen** and **VNC
   viewers may control screen with password**. The apply can't reach these
   two.
3. To check, this lists the login types the mini offers; a `2` means a VNC
   password still works:

   ```sh
   perl -MIO::Socket::INET -e '$s=IO::Socket::INET->new(PeerAddr=>"127.0.0.1",PeerPort=>5900,Timeout=>3) or die "Screen Sharing does not answer\n"; $s->sysread($v,12); $s->syswrite("RFB 003.008\n"); $s->sysread($n,1); $n=ord $n; $s->sysread($t,$n); print "login types: ", join(" ", unpack("C*",$t)), "\n"'
   ```

Later applies leave Screen Sharing alone: they act only when port 5900 doesn't
answer. If the apply ever said it couldn't turn Remote Login on, turn it on in
the same pane and run the apply again.

### Tailscale

1. Open `/Applications/Tailscale.app`, which the apply installed.
2. Approve its system extension. If macOS sends you to System Settings, the
   switch is under General → Login Items & Extensions → Network Extensions.
3. **Allow** its VPN configuration, then **Log in** from the menu bar icon,
   with the same account as the laptop.
4. `/Applications/Tailscale.app/Contents/MacOS/Tailscale status` lists the
   mini and the laptop.
5. `chezmoi apply` publishes the mini's `node_exporter` to the tailnet, and
   Manwë lists the mini within 5 minutes ([Metrics](setup-servers.md#metrics)
   says what to check if it shows down).

Tailscale carries SSH and Screen Sharing from the laptop, and SSH from Blink on
the iPhone and iPad ([SSH from the iPhone and iPad](#ssh-from-the-iphone-and-ipad)).
T3 and Hermes don't need it: the devices reach T3 through T3 Connect and Hermes
through Telegram.

### Key-only SSH: the next apply

Once Remote Login and Tailscale are on, run `chezmoi apply` at the mini's own
screen (Screen Sharing counts; SSH doesn't). SSH turns key-only only once
Remote Login is on, and only in an apply that can ask for sudo. It writes
`/etc/ssh/sshd_config.d/010-dotfiles-keyonly.conf` and checks that the running
sshd offers public keys alone. The same file allows 3 tries and 30 seconds to
log in, drops a session after 10 silent minutes, turns agent forwarding off and
keeps TCP forwarding to `ssh -L` alone. Its key exchange follows
`home/.chezmoidata/kex.yaml`, post-quantum first, less what macOS's
`ssh -Q kex` doesn't list. On both Macs the same apply writes that list to
`~/.ssh/kex.conf`, which `~/.ssh/config` includes, so ssh offers it too. When the file changes and `sshd -t`
passes, the apply restarts sshd; when `sshd -t` fails, the old file goes back.
A hand-made `011-hardening-extra.conf` is removed once 010 sets everything it
does. With Tailscale signed in, it also sets the mini's tailnet name to
`amon-sul`.

### Check from the laptop

This runs four tests through 1Password's SSH agent, which approves the login
key:

```sh
A=~/Library/Group\ Containers/2BUA8C4S2C.com.1password/t/agent.sock; echo "1. no key:"; ssh -o PubkeyAuthentication=no -o ConnectTimeout=5 amon-sul true 2>&1 | tail -1; echo "2. key, over Tailscale:"; SSH_AUTH_SOCK="$A" ssh -o ConnectTimeout=5 amon-sul 'echo "$(hostname -s) as $(whoami)"' 2>&1 | tail -1; echo "3. key, over the home network:"; SSH_AUTH_SOCK="$A" ssh -o ConnectTimeout=5 ctejada@amon-sul.local 'echo "$(hostname -s) as $(whoami)"' 2>&1 | tail -1; echo "4. root:"; ssh -o ConnectTimeout=5 -o BatchMode=yes root@amon-sul true 2>&1 | tail -1
```

1 and 4 print `Permission denied (publickey).`; 2 and 3 print `amon-sul as
ctejada`. Test 3 shows SSH still works at home if Tailscale is down. Once the
laptop runs this repo, plain `ssh amon-sul` uses the agent by itself.

Then `open vnc://amon-sul`, and sign in with the mini's macOS account name and
password: it opens onto the mini's desktop.

**Prove it restarts on its own.** Choose Apple menu → Restart on the mini,
close the window, and wait about three minutes. Then run test 2 again and
`open vnc://amon-sul`. Test 2 needs Tailscale, which only starts once the mini
has logged itself in, so if both work, the mini came back with nobody touching
it.

### SSH from the iPhone and iPad

Blink Shell on each device holds a key of its own, and the mini's
`authorized_keys` already has both (see
[Phones and tablets](setup-servers.md#phones-and-tablets)). With Tailscale on
the devices, `ssh amon-sul` works from anywhere.

1. **The mini's name on the tailnet.** On the mini:

   ```sh
   ts=/Applications/Tailscale.app/Contents/MacOS/Tailscale; $ts status --json | plutil -extract Self.DNSName raw -o - - | sed 's/\.$//'; $ts ip -4
   ```

   The first line is its full name, `amon-sul.<tailnet>.ts.net`, and the
   second its tailnet address. The tailnet's name stays out of this public
   repo.
2. **Tailscale on each device.** Install Tailscale from the App Store, sign in
   with the same account as the Macs, and allow its VPN configuration. Turn on
   VPN On Demand in its settings, so it reconnects on its own.
3. **The host in Blink.** Type `config`, then Hosts, then +: **Host**
   `amon-sul`, **HostName** the full name from step 1, **User** `ctejada`,
   **Port** 22, and **Key** the device's own key. Save.
4. With Wi-Fi off, over cellular, `ssh amon-sul` logs straight in.

If Tailscale is ever down at home, a second Blink host with **HostName**
`amon-sul.local` and the same key still gets in over the home network.

### The router

The router is a hand check, kept as a Todoist task. In August 2026 attackers
got into Macs whose port 5900 was open to the internet (CVE-2026-65400)
without valid credentials.

1. Find the connection the mini really uses and its address. On a Thunderbolt
   dock, wired Ethernet isn't `en0`:

   ```sh
   i=$(route -n get default | awk '/interface:/{print $2}'); echo "$i $(ipconfig getifaddr "$i")"; networksetup -listallhardwareports | grep -B1 "Device: $i$"
   ```

2. In the router's admin page, no port forwarding, virtual server or DMZ entry
   points at that address.
3. Turn off **UPnP**, and NAT-PMP if it's listed. From the mini, this asks the
   network for a UPnP router and should print `no UPnP answer`:

   ```sh
   perl -MIO::Socket::INET -MSocket -e '$s=IO::Socket::INET->new(Proto=>"udp",LocalPort=>0) or die; $s->send(join("\r\n","M-SEARCH * HTTP/1.1","HOST: 239.255.255.250:1900","MAN: \"ssdp:discover\"","MX: 2","ST: urn:schemas-upnp-org:device:InternetGatewayDevice:1","",""),0,sockaddr_in(1900,inet_aton("239.255.255.250"))) or die "could not send\n"; $r=""; vec($r,fileno($s),1)=1; if (select($o=$r,undef,undef,3)) { $s->recv($b,1500); print "a router answered UPnP:\n$b" } else { print "no UPnP answer\n" }'
   ```

4. In the router's IPv6 settings, turn on its IPv6 firewall, or "block
   unsolicited inbound" (names vary).
5. From outside your home, for example from dor-lómin: `curl -s
   https://api.ipify.org` on the mini gives your public address, and
   `nc -z -w 5 <address> 22` and `nc -z -w 5 <address> 5900` from the server
   must both fail. For IPv6, use the mini's public `inet6` addresses (the ones
   not starting `fe80`) with `-6`.

### The Tailscale admin console

1. **Key expiry:** Machines → **⋯** next to amon-sul → **Disable key expiry**,
   or the mini drops off the tailnet when its key expires (180 days by
   default).
2. **The policy:** replace the default, which lets every device reach every
   port on every other, with grants by machine. Your account owns both Macs,
   so a grant by user would make the mini a source too. Do it after the
   laptop's clean install, since the laptop then has a new tailnet address.
   Before saving, note and test what the laptop reaches today:

   ```json
   {
     "hosts": {
       "arnor": "100.x.x.x",
       "iphone": "100.x.x.x",
       "ipad": "100.x.x.x",
       "amon-sul": "100.x.x.x",
       "esgaroth": "100.x.x.x",
       "rivendell": "100.x.x.x",
       "dor-lomin": "100.x.x.x"
     },
     "tagOwners": {
       "tag:taniquetil": ["autogroup:admin"]
     },
     "grants": [
       {"src": ["arnor"], "dst": ["amon-sul"], "ip": ["tcp:22", "tcp:5900", "udp:5900-5902"]},
       {"src": ["iphone", "ipad"], "dst": ["amon-sul"], "ip": ["tcp:22"]},
       {"src": ["arnor", "iphone", "ipad"], "dst": ["esgaroth"], "ip": ["tcp:22"]},
       {"src": ["arnor"], "dst": ["rivendell"], "ip": ["tcp:445"]},
       {"src": ["tag:taniquetil"], "dst": ["autogroup:member"], "ip": ["tcp:9100"]},
       {"src": ["arnor"], "dst": ["tag:taniquetil"], "ip": ["tcp:22"]}
     ],
     "ssh": [
       {"action": "accept", "src": ["autogroup:member"], "dst": ["tag:taniquetil"], "users": ["autogroup:nonroot"]}
     ]
   }
   ```

   Take each address from the Machines page. Drop the Rivendell grant if you
   don't mount its Samba share from the laptop, and the devices' esgaroth
   grant if you never log in there from Blink. The last grant is Prometheus
   reading :9100 on every machine your account owns, so a new machine needs no
   edit here ([Metrics](setup-servers.md#metrics)). taniquetil is tagged
   `tag:taniquetil` (Machines → **⋯** → **Edit ACL tags**), which takes it out
   of `autogroup:member`. Its Tailscale SSH (`tailscale up --ssh`) takes only
   members, by the `ssh` rule, and the `tcp:22` grant lets only the laptop
   reach it. Nothing lists amon-sul as a
   source. The iPhone and iPad keep their key expiry on: they ask you to sign
   in again now and then. After saving, test each connection from the laptop again; from the
   mini, `nc -z -G 3 esgaroth 22` should now fail.

## 3. Dropbox and the repos

The repos don't live in Dropbox. The apply clones the mini's eight repos from
GitHub into a real `~/src` (the `agent-mini` list in
`home/.chezmoidata/repos.yaml`), and work reaches the laptop through GitHub.
Nothing pulls those clones: agents branch from `origin/HEAD` in worktrees, and
FirstMate fast-forwards a clone once a PR merges.

Dropbox on the mini holds only the repos' weekly snapshots, in
`backups/repositories`, and the Macs' weekly captures, in `backups/mac-freeze`
([the freeze job](#the-freeze-job)). The rest of `backups` is nothing an agent should
open: two-factor exports and other backups in `backups/private`, and the
laptop's encrypted personal archives in `backups/personal`, which the laptop
restores from, so nothing on the mini may be able to add one. Sign in to
Dropbox; on the mini it runs in File Provider mode, so files arrive as
online-only placeholders. Then sync that one folder:

1. Dropbox icon in the menu bar → your avatar → **Preferences** → **Sync**.
   Under "Select folders to sync to this Mac", click **Modify**.
2. Open **backups** and tick only **repositories** and **mac-freeze** inside
   it, nothing else anywhere, and click **Update**. (**mac-freeze** appears
   once a Mac's first capture has synced; the mini's own makes it.) Leave the top-level **repositories**
   unticked: it's the repos' old home, synced with the laptop, and it holds
   the old `tilde` checkout with arnor's old SSH private keys. Never open
   `tilde` on the mini.
3. `ls ~/Library/CloudStorage/Dropbox` shows `backups` and no
   `repositories`, and `ls ~/Library/CloudStorage/Dropbox/backups` shows only
   `repositories` and `mac-freeze`.
4. Selective Sync chooses folders, and syncs a new one by default. So keep
   loose files out of `backups` itself, which would reach the mini, and put
   them in `backups/private`; and when a new folder lands in `backups`, as
   `personal` does with the laptop's first personal backup, untick it here.

### The snapshot job's access

A LaunchAgent runs `~/.local/bin/repo-snapshots` every Sunday at 03:47. For
each repo in `~/src` whose branches changed since its last snapshot, it writes
a `git bundle` of every branch into `backups/repositories/snapshots/<repo>/`
in Dropbox, and keeps the newest four. Only bundles: no `.env` or other
untracked file goes in. macOS refuses a background job into Dropbox's folder
without asking, as it refused the cleanup job when the repos were there (#3),
and the only grant that works is Full Disk Access for `/bin/bash` (Files &
Folders lists no entry for it). The cleanup job itself only reads `~/src` now.

1. System Settings → Privacy & Security → **Full Disk Access** → **+**, press
   Cmd-Shift-G, type `/bin/bash`, **Open**, and make sure its switch is on.
   That lets any bash script the system starts read your files. On the mini,
   that's only this job and the cleanup job: commands agents run in T3 count
   as T3's, and SSH sessions as Remote Login's.
2. Run it now and read its report:

   ```sh
   launchctl kickstart gui/$(id -u)/com.carlosetejada.repo-snapshots && sleep 5 && while [ -d ~/Library/Logs/repo-snapshots/run.lock ]; do sleep 5; done && cat ~/Library/Logs/repo-snapshots/attention.txt
   ```

   A good run prints one line, ending `repo-snapshots: 0 item(s) need a
   person`. Each line after it names a path and what to do about it.

### The freeze job

A LaunchAgent runs `~/.local/bin/mac-freeze run` on the mini every Saturday at
05:37, and on the laptop every Friday at 21:07. It is how this repo learns what
a Mac looks like after you have changed it by hand.

- **Capture, on both Macs.** It reads the Mac's live settings, the packages
  `brew bundle dump` finds, the `.app` names in `/Applications` and
  `chezmoi status`, and writes one file, `backups/mac-freeze/<hostname>.json`,
  into Dropbox. It never creates `backups` itself. The mini reads the laptop's
  file from there, so both Macs sync `mac-freeze`.
- **Publish, on the mini only.** For each Mac it clones the repo fresh into
  `~/Library/Caches/mac-freeze/clone`, adds one generated section for that Mac's
  role to the end of `run_after_30-macos-settings.sh.tmpl` (as `defaults_set`
  lines) and one generated block to the `Brewfile`, and opens or updates a draft
  PR from `freeze/<hostname>-<date>`. A run that changes nothing makes no commit
  and sends nothing. Otherwise one Hermes message links each PR; a failure, a
  conflict with `main` or a capture over 8 days old is sent as one too. The PR
  body also lists, by name only, what it did not apply: settings that drifted
  from the script, Brewfile entries not installed, apps no cask or App Store
  entry provides and candidate domains. It counts the dotfiles `chezmoi status`
  reports as changed; their paths go only in the Hermes message.
- **The repo is public**, so the job fails closed. Only the domains in
  `home/.chezmoidata/freeze.yaml` are read, and only plain values from them
  (no dates, data, lists or nested settings), minus keys that look like state,
  accounts or identities and values that look like emails, IDs, tokens or
  names of this Mac. Publish checks every value again before writing it. It
  never edits a hand-written line; it rewrites only the lines between its own
  `# mac-freeze begin` and `# mac-freeze end` markers. Every commit runs
  `main`'s pre-commit hook, copied out of the clone before a PR branch is
  checked out; a branch that changes `.githooks`, `tests/check-secrets.sh`,
  `.gitleaks.toml` or `.gitleaksignore`, or a `main` with no executable hook,
  gets no commit and a Hermes message.

To capture another app's settings, add its domain to `domains` in `freeze.yaml`
(the PR body lists third-party domains with plain values as candidates). To stop
one setting appearing, add `"<domain> <key>"` to `ignore`. The names of
installed packages and apps, and candidate domains, are published by design;
to keep one out, add a glob pattern under `exclude` (`packages`, `apps` or
`domains`). To make a captured
line permanent, merge the PR, then move it out of the generated section.
The key denylist drops some real choices on purpose, since their names look
like state: the Dock's `show-recents`, Finder's `NewWindowTargetPath` and
WindowManager's grouping and margin keys. Set those in the settings script.
Both files are read from the checkout, so a change takes effect after the next
`chezmoi update`.

Like the snapshot job it writes into Dropbox from launchd, and it starts through
`/bin/bash` so the Full Disk Access given to bash
([above](#the-snapshot-jobs-access)) applies. If
`~/Library/Logs/mac-freeze/mac-freeze.log` says `Operation not permitted`,
give `/usr/bin/python3` the same access. To try it without changing anything:

```sh
~/.local/bin/mac-freeze capture --dry-run
~/.local/bin/mac-freeze publish --dry-run --remote /path/to/a/local/clone.git
```

A dry run prints what it found and the files it would change, with how many
lines (names and counts, never a setting value), and writes, pushes and sends
nothing. Without `--remote`,
publish clones the real repo over HTTPS with `gh`'s credential.

### Other privacy prompts

Don't give Terminal or Ghostty Full Disk Access on the mini: nothing in the
setup needs it, and the agents run commands there. Allow the other prompts as
they appear while you're at the screen: T3, Obsidian, and Hermes, which shows
up as python asking for the Documents folder once it reads the vault. If a T3
agent can't open a folder, the repo is outside `~/src`: move it rather than
giving `t3` Full Disk Access.

## 4. Accounts and command-line tools

### Claude Code

The apply installs it.

- `claude --version` is 2.1.296 or later, which fixed plugin session hooks
  being skipped in headless sessions.
- `claude auth login`, and sign in with your work Claude account.
- `claude doctor` reports a healthy install.

### Codex

- `curl -fsSL https://chatgpt.com/codex/install.sh | sh`. It installs into
  `~/.local/bin`, which is already first on PATH, so it leaves the shell alone.
  If an installer ever adds lines to `~/.zshrc`, see
  [When an installer changes the shell](../README.md#when-an-installer-changes-the-shell).
- `codex --version` is 0.177 or later; 0.177.1 lists GPT-6.3 Astra. On an older one, run the install line again.
- `codex login` → **Sign in with ChatGPT**.
- On chatgpt.com: Settings → Data Controls → turn off **Improve the model for
  everyone**.
- In Codex's settings (the account's, not a config file), turn off commit
  attribution, or Codex tells itself to add a `Co-authored-by: Codex` line
  that outranks `AGENTS.md`.
- `ls ~/.codex/AGENTS.override.md` finds nothing. That file would replace the
  shared rules for Codex.

### GitHub

The bootstrap and the apply did it all: `gh` is signed in, `~/.gitconfig`
pushes over HTTPS through `gh` and signs with `~/.ssh/mini_signing`, and the
key is registered (the check in [Bootstrap](#1-bootstrap)). Don't run the old
guide's `gh auth setup-git`, `git config --global` or `ssh-keygen` lines: they
would change files the apply manages. To check, without a 1Password prompt:

```sh
t=$(mktemp -d) && git -C "$t" init -q && git -C "$t" commit -q --allow-empty -S -m test && git -C "$t" log -1 --format='%G?'
```

prints `G`, and `git ls-remote https://github.com/ctejada10/hurin HEAD` prints
a commit.

### No API key

Everything runs on subscriptions: your Claude and ChatGPT plans, and a Google
plan for Antigravity's review seats. There's no Anthropic
Console workspace, no API key and no "Claude API" instance in T3, and when
ChatGPT's limit runs out, Codex's work waits for it.

## 5. T3 Code

### Install and run it in the background

1. `curl -fsSL https://t3.codes/install.sh | sh`. It checks the download's
   checksum, links `t3` into `~/.local/bin` and doesn't touch the shell.
2. `t3 service install`, then `t3 service status`, which says running.
3. Don't also run the T3 desktop app on the mini: one server per T3 home.

The service starts when your account logs in, which with automatic login means
after every restart.

### The setup wizard and projects

At the mini's screen, open `http://localhost:3773`. The wizard checks for
Claude Code and Codex and offers to import projects.

- Import the agent repos from `~/src`: rivendell, scripts, cad-a11y, readme,
  arwen, faramir, morwen and manwe.
- Leave out the vault and `tilde`.
- The dotfiles repo at `~/.local/share/chezmoi` is the mini's live config.
  Import it only if every thread there starts in a new worktree.

### Providers

Settings → Providers.

1. **Claude**, the default instance, uses your Claude Code login. Its card
   shows your work account; if it warns about the version, **Update now**.
2. **Codex:** turn it on. The card shows your ChatGPT account.
3. **Claude (attended):** Add provider → Claude, then:
   - Name: `Claude (attended)`.
   - Binary path: `claude`.
   - CLAUDE_CONFIG_DIR: empty, so it shares your normal login and threads can
     switch between it and the default instance.
   - Launch arguments, one line:
     `--append-system-prompt-file /Users/ctejada/.claude/attended.md`. Use the
     full path: T3 reads the file itself, resolves the path against the
     project folder and doesn't expand `~`. A wrong path doesn't fail
     quietly; T3 refuses the first message and names the path it tried.
   - Environment → Variables: `AGENT_ATTENDED` = `1`. Marking it sensitive is
     fine: T3 keeps the value in its secret store and fills it back in.

   The variable is the easy one to lose: on 27 Oct the Add provider flow
   saved the launch argument but not the variable (#3). Check what T3 saved:

   ```sh
   plutil -extract providerInstances.claudeAgent_claude_attended json -r -o - ~/.t3/userdata/settings.json
   ```

   It lists an `environment` block with `AGENT_ATTENDED`. A thread keeps the
   environment it started with, so test in a new thread on the instance, sent
   as its first message:

   ```
   Run echo "AGENT_ATTENDED=[${AGENT_ATTENDED:-unset}]" and show me the output.
   ```

   It prints `AGENT_ATTENDED=[1]`. The model picker shows the instance's
   initials, `CA`, on the Claude icon.

The attended instance is for design conversations. On it, agents stop and ask
you; on the default instance they run unattended, and `hooks/agent-gate.sh`
has them decide anything they'd ask and carry on. `~/.claude/attended.md` is
the prompt the repo keeps for it.

### Antigravity: Gemini 4 Neon

Antigravity gives pstack a third model family, Gemini 4 Neon, for its review
and judge seats, bug-fix builds and the adversarial pass
([Seat the roles](#seat-the-roles)). Those seats spend Google's quota
instead of Claude's or the ChatGPT window every Codex session shares. It never
runs a thread of its own. Neon leads Bug Hunt Bench and CursorBench 4.1 among
the mini's seats and Google reports it first on secure-code benchmarks, which
is why it builds bug fixes and runs the adversarial pass; a Neon build that
fails or hits the quota is redone on Sonnet. Building is heavier use than
reviewing, so watch Antigravity's own `/usage` for the first weeks. On Google
AI Pro the quota refreshes every five hours until a weekly limit; keep
Antigravity's **AI Credit Overages** on **Never**, so a busy week waits for
the quota instead of buying credits.

It signs in with a personal Google account on a paid Google AI plan, not a
trial: trials leave models out. Workspace accounts can't hold that plan, and a
Workspace sign-in gets only a starter quota without Neon. A separate account
also keeps any enforcement mistake on Google's side away from your other
accounts.

1. Settings → Providers → Add provider → **Antigravity** → **Install
   Antigravity**. That installs T3's managed copy of Google's official
   `antigravity-acp` runtime. Never point it at another binary or a wrapper.
2. Sign-in method: **Google account**, and sign in with that personal
   account.
3. **Refresh provider status.** The model list shows `gemini-4-neon`.
4. Run t3-pstack's `update` again ([Install t3-pstack](#install-t3-pstack)):
   it copies the plugin into the profile T3 keeps for each Antigravity
   instance, and only a run after the instance exists can do that.

Google's staff said on its developer forum on 2 Nov 2026 that T3 running the
unmodified `antigravity-acp` with its own sign-in, for one person's
interactive work, is permitted. Their FAQ still says otherwise, so keep to
exactly that: no OpenCode or Hermes Antigravity plugins on this account, no
second account to rotate to, and no scripts polling `/usage`.

T3's Antigravity provider has open bugs, so it only ever runs as a child:

- Threads started on Antigravity can lose `delegate_task` (t3code #38123).
- When the quota runs out, the turn can end as "completed" with "Usage Limit
  Reached" in its text and no limit banner (#28658). The rules treat that
  reply as a failure.
- The Usage page can show 100% left while the quota is spent (#22876).
  Antigravity's own `/usage` is the one to trust.
- A model switch on a resumed thread is ignored (#38312), so start a new
  thread instead.

### Settings

- Threads → New threads → **Permissions: Auto.** The starting default is Full
  access, meaning no approvals at all. Auto lets routine steps go ahead and
  asks about risky ones, and Codex hands routine approvals to its own
  reviewer, so a child thread doesn't stall waiting for you.
- Maintenance → **Continue threads after restarts:** on.
- **New threads start in a worktree.** This repo's `t3.json`
  and those of scripts, rivendell, morwen and manwe ask for one and add buttons
  for the repo's checks. The Python repos also run `uv sync` there before the
  agent starts. A value set in T3 wins over the file, so leave the workspace
  default on Inherit. T3 runs a repo's scripts only once you import them:
  Settings → Projects → the project → Actions.
- Browser → **Agent browser access:** on, for
  [setup after a deploy](#t3s-browser-and-setup-after-a-deploy).
- **Worktrees:**
  - **Worktree location:** Default. That's `~/.t3/worktrees`, which the
    cleanup job leaves to T3.
  - **Start from remote:** on. New worktrees start from GitHub's copy of the
    branch, as the agents' own rules do.
  - **Worktree branch naming:** Static prefix, `t3`.
  - **Delete merged worktrees:** on. This is "cleanup on merge".
  - **Delete worktrees with deleted threads:** on. Worktrees with local
    changes are kept, and the branch stays.
  - **Delete inactive worktrees:** off.
  - Under Advanced, **Delete settled worktrees** and **Delete unchanged
    worktrees:** off.
  - Under Advanced, **Keep worktrees with local changes: Uncommitted
    changes.** Any local files also counts ignored files, so a `.venv`,
    `.pytest_cache` or `.coverage` would keep every Python worktree forever.

The time-based cleanups were kept off because of how T3 recreates a worktree:
when a follow-up or a rollback reaches a thread whose worktree folder is gone,
T3 runs `git worktree prune` in the project's checkout, and that checkout used
to be in Dropbox (#3). The checkouts are plain clones in `~/src` now (#5), so
the prune is harmless and turning them on is a choice, not a risk.

### T3's browser and setup after a deploy

Ask a T3 thread to "do the after-deploy steps" and Claude follows
`~/.claude/skills/after-deploy`: it reads the repo's checklist, shows you the
steps, and runs the ones you approve by command or in T3's browser.

- At a sign-in, press **Take control** in the browser panel, sign in, and hand
  it back. Agents never type a password or read a secret.
- Passkeys don't work in a browser streamed from the mini. For those sites the
  agent writes a prompt for Claude in Chrome on the laptop.
- For a Mac app on the mini it writes a prompt for the Claude app there, which
  has its own computer use setting and asks before it uses each app.

## 6. T3 Connect

T3 Connect reaches the mini through a relay, with no router changes and no VPN
on the phone: the mini opens a tunnel out to Cloudflare.

1. On the mini, `t3 connect`. Say yes to installing the relay client. It
   prints a link and a short code: open the link on any device, check the
   code matches, and approve.
2. It ends with a check that other devices can reach the mini. Two failures
   are known:
   - **"The server has not set up a T3 Connect tunnel."** The service was
     already running when `t3 connect` linked the mini, and picks the link up
     only when it starts:

     ```sh
     t3 service restart && sleep 20 && t3 connect status
     ```

   - **"The T3 Connect address does not resolve from this machine."** The
     address is new, and macOS cached a lookup made a moment before it
     existed. Clear the cache and check again:

     ```sh
     sudo dscacheutil -flushcache; sudo killall -HUP mDNSResponder; sleep 3; t3 connect status
     ```

   It passes with `✓ Other devices can reach this machine`.
3. The tunnel needs outbound TCP and UDP on port 7844. Home networks allow it;
   a Tailscale exit node on the mini would block it, so don't use one there.
4. **The iPhone and the iPad:** install T3 Code from the App Store (2.0 or
   later), sign in to the same T3 Connect account, and choose amon-sul. If it
   doesn't appear, `t3 pair` on the mini prints a QR code to scan under
   Settings → Environments → Add environment. That link points at the home
   network, so it works only at home, and it's a password: keep it out of
   screenshots.
5. **Notifications:** in each app, Settings → Notifications → **Device
   Notifications** on, and on iOS **Live Activity Updates** too. Push
   notifications only work through T3 Connect.
6. **Who has access:** Settings → Sharing & access on the mini lists every
   paired device. Keep the laptop, iPhone and iPad, and revoke anything else.
7. **Versions travel together:** when T3 updates, update the mini (`t3 update`)
   and the apps together. A newer server refuses an older app with "Client not
   supported".

The laptop's app is set up in the [personal Macs guide](setup-macs.md#t3-code-and-hermes-from-the-laptop).

**Routes.** T3's service listens on the mini's home-network and Tailscale
addresses, never a public one, and every device still has to pair or sign in.
Once a device has connected, its app learns those addresses as routes and uses
the fastest that answers: the home network at home, then Tailscale on the
laptop, then T3 Connect. `T3CODE_HOST=127.0.0.1` in `~/.t3/service.env`, then
`t3 service restart`, would send everything through T3 Connect; there's no
reason to.

## 7. Claude Code plugins and t3-pstack

### The repo's plugins

Each role's plugins are declared in `home/dot_claude/modify_settings.json`.
Claude Code downloads them in the background once a session has started, so
`claude plugin list` shows none on a new mini. Start one session before
installing t3-pstack, so its checks and the first T3 thread see the full set:

```sh
(cd "$(mktemp -d)" && claude); claude --version; claude plugin list
```

Say yes to the trust prompt, wait a minute or two without typing, then
`/exit`. The list then shows nine plugins: agnix, andrej-karpathy-skills,
ponytail, ty-python-lsp, Trail of Bits' mutation-testing,
property-based-testing, spec-to-code-compliance and supply-chain-risk-auditor,
and superpowers@sp-gated at the version `pins.yaml` names. pstack must not be
there: t3-pstack is its port for T3. If some are missing, they were still
downloading; run it again.

`claude plugin details superpowers@sp-gated` lists its skills and one
SessionStart hook starting `[ "${SP_BOOTSTRAP:-0}" = 1 ]`. If the official
superpowers was ever installed, `claude plugin uninstall superpowers@claude-plugins-official`.

### Install t3-pstack

```sh
npx -y github:chhoumann/t3-pstack#v2.5.0 update && npx -y github:chhoumann/t3-pstack#v2.5.0 doctor
```

`install` and `update` are the same command, and a second run changes
nothing. The tag in that line pins only the installer. Claude Code's
marketplace comes from `chhoumann/t3-pstack` with no tag, so it installs
whatever main holds; before running it, check that main is still at the tag
you name (#3). Codex's marketplace is pinned to the release's tag. The
installer adds t3-pstack to Claude Code (`~/.claude`, which the attended
instance shares), to Codex (`~/.codex`), and to the profile T3 keeps for each
Antigravity instance, and trusts its Codex session hook again. Codex drops
that trust whenever the plugin's files change, so run `update` after every
t3-pstack release and after adding a provider instance.

Then, before any T3 thread:

1. `chezmoi diff`. The real change is t3-pstack's `autoUpdate` going from
   `true` to `false` in `~/.claude/settings.json`; the rest is key order,
   since chezmoi writes that file sorted.
2. `chezmoi apply`, so auto-update is off before Claude Code can pull a newer
   main.

From then on doctor reports `FAIL marketplace auto-update: false`. That's the
repo's choice. Don't follow its fix: rerunning the installer turns auto-update
back on. Every other line passes, including the Codex hook's trust and the
Antigravity profile.

### Seat the roles

The model sheet lives in this repo, in
`home/dot_local/share/dotfiles/t3-pstack/models.md`. The apply writes it to
`~/.local/share/dotfiles/t3-pstack/models.md` and links
`~/.config/t3-pstack/models.md` to it, keeping a sheet that was already there
as `models.md.before-dotfiles`. t3-pstack reads the sheet through the link.
`tests/check-model-sheet.sh` fails on anything above high, on `fastMode`, on
Fable outside the arena runners, on Neon below or above high, on Codex above
medium, and on a missing role, which would run on t3-pstack's own defaults
(Opus at xhigh, Fable at max, a priced fast tier).

1. After the apply, `readlink ~/.config/t3-pstack/models.md` names the
   repo's copy.
2. `npx -y github:chhoumann/t3-pstack#v2.5.0 doctor` shows the sheet valid,
   and only the auto-update FAIL.
3. Never run `/t3-pstack:setup-pstack` on the mini: it writes through the
   link into the repo's copy, and the next apply puts the repo's sheet back.
   Change the sheet in a PR to this repo instead.

The sheet, as of 9 Dec 2026, under its comment lines:

```
feature, refactoring: claudeAgent/claude-sonnet-5-5 effort=high
bug-fix: antigravity/gemini-4-neon thinking_level=high
perf-issue: claudeAgent/claude-opus-5-5 effort=high
hillclimb: claudeAgent/claude-opus-5-5 effort=high
judgment and prose: claudeAgent/claude-opus-5-5 effort=high
arena runners: claudeAgent/claude-opus-5-5 effort=high, claudeAgent/claude-fable-5-2 effort=high
arena cross-judge pool: codex/gpt-6.3-astra reasoningEffort=medium, antigravity/gemini-4-neon thinking_level=high, claudeAgent/claude-opus-5-5 effort=high
swarm workers: claudeAgent/claude-sonnet-5-5 effort=high
interrogate reviewers: claudeAgent/claude-opus-5-5 effort=high, antigravity/gemini-4-neon thinking_level=high
session hook: on
```

Why each line:

- **Sonnet builds features and refactors; Opus takes the rest.**
  Sonnet 5.5 costs half of Opus 5.5 per token and matched it on scoped
  coding tasks in independent tests, for far less spend. Its default effort
  is high, so the sheet never raises it: past that, Opus at the same effort
  does better for the money. Perf, hillclimb and judgment stay on Opus, and
  `routing.md`'s Escalation moves a builder to Opus when Sonnet fails twice
  or the work needs a design choice, then to Fable on its triggers.
  Fable may use at most half of the Claude plan's weekly limit and spends it
  fastest, so no single-model role names it. The rules allow it by name.
- **Neon builds bug fixes.** In December 2026 it led Bug Hunt Bench and
  CursorBench 4.1 among these seats, Google reports it first on the
  Artificial Analysis Coding Agent Index, and it answers in about a fifth of
  Opus's time. A bug fix is small and scoped, which suits Neon's weekly
  quota where a full arena implementation doesn't. Its habit of claiming
  things that aren't there is why every change needs proof that `proof`
  recorded, not a report. A Neon build that fails or hits the quota is
  redone on Sonnet, and Escalation still moves a stuck one to Opus.
- **Swarm workers on Sonnet**, as the rules say: bounded work at half
  Opus's token price.
- **Arena runners: Opus and Fable.** An arena needs two model families and
  each runner writes a whole implementation. Fable counts as its own family,
  and arenas only run for a real design choice, the one place the rules
  allow Fable. Neon's weekly quota is too small for a full implementation,
  and Codex's window is kept for judging.
- **Cross-judge pool: Codex first.** The judge has to come from a vendor
  other than the parent's, which is Claude. Codex at medium is the one Codex
  judge the rules allow. If Codex is out, Neon judges.
- **Interrogate: Opus and Neon.** Two families, and the second review spends
  Google's quota instead of the ChatGPT window. Interrogate keeps only the
  findings a run proves, which covers Neon's habit of claiming things that
  aren't there.
- No `fastMode` anywhere (on T3 it's a priced mode), and nothing above high.
- **Seats the sheet has no role for** are in `routing.md`'s roster: Codex
  Astra for chores, a spec draft and the cross-family review (the Sol seat), Neon's
  check of the plan, and Fable as the deep thinker ([Routing](#routing)).

Model IDs are what T3 listed on 19 Nov; if one changes, use the ID
`orchestrator_capabilities` shows for the same model, in both the sheet and
`routing.md`.

**When a plan runs out mid-week,** change the repo's sheet in a PR, then
apply:

- Claude: writing roles on `codex/gpt-6.3-astra reasoningEffort=medium`, swarm
  on `codex/gpt-6.3-astra reasoningEffort=medium`, and panels Codex plus Neon.
- ChatGPT: drop the Codex entry from the cross-judge pool. Neon judges.
- Google: drop the Neon entries. Interrogate becomes Opus plus Codex at
  medium; the rules allow that as the one Codex review per PR.

### The first coding loop

1. In the Morwen project, a new thread on **Claude**, Auto. Pick a small, real
   issue: a widget bug or a one-file change with a test.
2. "Plan this change. Then use delegate_task to hand the implementation to
   Codex (gpt-6.3-astra, medium, Auto mode, in a new worktree). When it reports back,
   review the diff against the plan, ask Codex to fix anything you find, and
   tell me when it's ready to merge."
3. The thread's lineage view shows the child on Codex. If it shows Claude,
   the delegation didn't name its target.
4. Review the diff in T3, open the PR with its button, and merge.

Then try poteto-mode on one bigger task and count the threads it creates; one
user's design task spawned 78, five levels deep (t3-pstack's issue #21). If
yours sprawls, narrow DEEP in `routing.md` (below).

### Routing

You don't have to name poteto-mode. On every message you send,
`hooks/route-reminder.sh` adds the route card at the top of
`~/.claude/routing.md`, and the reply's first line names the route it took.
The card is twelve lines and tells the agent to read the whole file once per
thread; the hook's text stays in the conversation, so a long thread used to
carry a full copy of routing.md for every message.

- **DEEP**, the default: anything that builds, changes, fixes, refactors,
  debugs, speeds up or designs code, config or infrastructure. It goes through
  poteto-mode. When the work needs a design choice, Neon checks the plan
  before any builder starts. When the diff touches secrets, outside input, the
  network, CI workflows or permissions, an adversarial pass runs (below).
  Then deslop, a `/ponytail-review` when the diff adds more than 150 lines,
  the proof (the verify skill's checks recorded with `proof` on the final
  commit, below), and the review the route line names before the draft PR,
  which reads the proof before the diff: Theo's sol-loop (Codex Sol, up to 3
  rounds, another only while a real finding stays open) by default, or his
  council (Opus, Sol and Neon, read-only, scoring out of 10) when the diff
  touches the Fable triggers, the merge wait list, auth, permissions,
  secrets, a migration or a real account. There is no separate
  `/code-review` on DEEP.
- **TRIVIAL**: one file, about ten lines, no new behavior, cause known. Done
  in the thread with no children: test first, the full suite, deslop, a
  low-level `/code-review`, the proof, the draft PR.
- **QUESTION**: answered, with no edits. One that needs a sweep of code or
  logs goes through poteto-mode's Investigation playbook, read-only, and a
  costly decision gets a read-only council.
- **SKIP**: start a message with `--` and it's done as written, with no skills.

The route line also names the end, picked from the repo and your message:
**gate** (the default where the repo runs PR checks) babysits the draft PR
with T3's PR watch until every Merging condition but the merge holds, then
reports `Ready:`, `WAITING:` or `Blocked:`, and writes a T3 review guide when
it waits on you; **pr** stops at the draft PR, for a repo with no PR checks or
when you ask for just the PR; **merge** is gate, then the merge, only when you
ask for one in plain words. You never have to name a skill: "council", "sol
loop", "full stop" and "full send" at the start of a message only force a
choice. The two tstack skills are copied in unchanged and pinned, and
`routing.md` overrides their lines that clash with the rules (no model names
in the PR body, 3 rounds at most, Sol at medium, Neon when Codex is out).

When the agent can't tell TRIVIAL from DEEP, it picks DEEP. On **Claude
(attended)** it names the route and its first steps and asks before editing.
The hook leaves slash commands alone. DEEP spends the most of the Claude
plan, since poteto-mode starts several children per task; if the plan runs
out early in the week, start small asks with `--`, or narrow DEEP in
`routing.md`.

### Proof: review the evidence, not the diff

After Lauren Tan's AI Engineer talk "All Code Is Slop (Except Mine)": a PR
carries proof that it works, and the review and the merge check read that
proof before anyone reads the diff.

- **`proof`** (`~/.local/bin/proof`) runs a check and records it:
  `proof run <label> -- <command>` keeps the command, its output, its exit
  code and the commit it ran on in `~/agent-drafts/<repo>/<branch>/proof/`;
  `proof add` keeps a screenshot or recording. A record counts only for the
  commit it ran on and only when no tracked file had a change, so a new
  commit needs its checks run again. `proof check` says whether the head's
  proof holds, and `proof summary` prints the lines the PR body's `## Proof`
  starts from.
- **The verify skill** (`~/.claude/skills/verify`) has a recipe per repo:
  which fixed commands prove which kind of change, and what can't be proven
  on the mini (rivendell's renders, real-account jobs), which then waits for
  you. A repo's first DEEP PR seeds its own `.claude/skills/verify/` with a
  feature map, which you approve once, since `.claude/` waits.
- **The PR body's `## Proof`** replaces `## Testing`: one bullet per change,
  what was run or looked at and what it showed.
- **The review** asks first whether the proof shows each change works, then
  what changed with no proof, and only then reads the diff for security, data
  loss, concurrency and secrets. A change with no proof is a blocker.
- **Findings become checks.** A finding that holds up becomes a test, lint
  rule or hook in the same PR when the repo's tools can hold it. Every one,
  and every correction you make, is logged with `footguns add` under a short
  kind name in `~/agent-drafts/<repo>/footguns.md`.
- **The comment audit** (say "comment audit" for a repo) follows Matt
  Pocock's prompt: it sorts every comment into tautology, stale, excuse,
  decision or keep, deletes the first three (excuses also get an issue
  draft), moves decisions to `docs/adr/` with a one-line pointer, and turns
  "do not remove" comments into tests. Its first PR adopts
  `comment-ratchet`, a per-file comment count that can only go down, in the
  repo's own lint. Every PR then runs `comment-ratchet diff`. The footgun
  sweep runs the audit on its own, one PR per run: it adopts the ratchet in
  the next repo that doesn't have it, or audits the next folder of one that
  does, and never opens a second while one is waiting. Merging the adoption
  PR turns the audit on for a repo; closing it turns it down for good. The
  dotfiles repo is exempt: its comments are its documentation.
- **The footgun sweep** builds a check for any kind logged twice with no
  check, on its own: a T3 scheduled task (below) runs `footguns due`, and for
  each due kind follows t3-pstack's `correct`, proves the new check fails on
  a real past case, and opens one draft PR per repo that waits for you. An
  empty sweep stops after one command. A check that needs a new tool is
  logged as "needs tooling" for you to decide.
- **The gardener** (say "gardener" or "morning review") reads what merged
  since the last pass and its proof, which mistakes keep coming back, and the
  seat ledger, and proposes reverts, checks or roster moves. It changes
  nothing itself.

**The roster.** One seat per job, after Theo's T3 setup: an Opus conductor
that splits the work and delegates, cheap specialists from other vendors, and
a different model family checking the result.

| Job | Seat |
| --- | --- |
| Conductor, judgment, perf and hillclimb builders | Opus 5.5, high (the model sheet) |
| Feature and refactoring builders | Sonnet 5.5, high (the model sheet), escalating to Opus |
| Bug-fix builders | Gemini 4 Neon, high (the model sheet), as a child only, redone on Sonnet if it fails and escalating to Opus |
| Swarm workers, verification | Sonnet 5.5, high |
| The adversarial pass | Gemini 4 Neon, high, or Sonnet when Neon built part of the diff |
| Chores: lookups, CI and log triage, summaries, mechanical edits | Codex Astra, medium, up to 4 per DEEP task |
| A first spec or research draft | Codex Astra, medium, one per DEEP task |
| Cross-family review of the final diff | Codex Astra (the Sol seat), medium: the loop or its council seat, up to 3 rounds per PR |
| A council's Claude seat | Opus 5.5, high, a fresh review child |
| Second opinion: the plan check, interrogate, arena judging, a council seat | Gemini 4 Neon, high, as a child only |
| Deep thinker | Fable 5.2, high, as a child only |

Neon holds the second-opinion seat that Gemini 4 Argon held in Theo's
numbers; Neon replaced Argon on Google AI Pro and Ultra on 18 Nov 2026.
A Sonnet builder whose check still fails after two attempts, or whose work
needs a design choice the plan left open, is redone by an Opus child with
what the attempts found. Fable runs for a bug whose cause one Opus attempt didn't find, a perf or
hillclimb task where Opus stalled, the first build of hard concurrency,
safety or money design, and the arena's second runner. At most one Fable
child per DEEP task, and never for reviews, fix rounds or chores. Fable may
use at most half of the Claude plan's weekly limit and then bills usage
credits, so a Fable child that reports a limit or credit use ends Fable for
the run, and its step is redone on Opus.

Codex's 5-hour Plus window is shared by every Codex session here, so per
DEEP task it gets at most one Sol draft, Sol in the review (up to 3 rounds)
and four Codex chores. On a Codex limit the work moves to Claude and the PR says so. Recheck
these limits when ChatGPT and Codex move to one shared allowance in December.

**The budget.** At most 4 children at once, every child a leaf, 3 review
rounds per change and 4 agent-to-agent handoffs without you. Every brief
uses seven fields (BRIEF FOR, ROLE, GOAL, CONTEXT, DONE WHEN, DO NOT,
RETURN), says to start no subagents, and asks for the model that actually
ran. Finished children are settled in T3 once their results are read.

**Review children edit nothing.** When a child's brief has `ROLE: review`,
or T3 opened it as its review sub-agent, `route-reminder.sh` marks its session
in `~/.local/state/dotfiles/review-children`, and `agent-gate.sh` refuses its
Edit, Write, MultiEdit and NotebookEdit calls. That covers Claude children
only, and not their shell commands; Codex and Neon reviewers have only their
brief.

**The adversarial pass** is one more child thread, on Gemini 4 Neon at high
effort (Sonnet 5.5 at high effort when Neon built part of the diff), acting as
`~/.claude/agents/adversarial-reviewer.md` from the Department of Internal
Arguments (copied in unchanged at v0.4.0; see `LICENSES/`). It assumes the
change is wrong and has to reproduce every finding; the domain packs it loads
(`pack-gha-security-dast`, `pack-python-untrusted-input`, `pack-threat-model`,
`pack-linux-platform`) carry the attack lists. Interrogate reads the code;
this pass runs the attack. Blocking findings are fixed and kept as tests, and
after two fix rounds on the same kind of finding the run stops and writes it
up in the PR body. It costs one or two Neon runs, or Sonnet runs from the
Claude plan when Neon built part of the diff, only on those diffs.

The hook stays out of the way of work it didn't start: a delegated child's
brief gets a reminder that it's a leaf, a child's report to its parent and a
FirstMate crew get nothing, and t3-pstack's own session hook still runs.
Routing is Claude Code's. Codex threads get only t3-pstack's session hook,
and Antigravity only ever runs as a child.

Check it once after the apply, each in a new thread on **Claude** in a
throwaway branch:

| Message | First line of the reply |
| --- | --- |
| "Why does chezmoi diff show the plist every run?" | `Route: QUESTION`, no edits |
| "Fix the typo 'recieve' in docs/setup-mini.md" | `Route: TRIVIAL, end: gate`, no child threads |
| "Add a --json flag to dotfiles doctor" | `Route: DEEP, review: loop, end: gate`, child threads in the lineage view |
| "Let agents write the Todoist token to 1Password" (in morwen) | `Route: DEEP, review: council, end: gate` |
| "Ship it: fix the Lindir poster cache" (in rivendell) | `Route: DEEP, review: loop, end: merge` |
| "The worktree-ttl job sometimes deletes live worktrees; find out why" | `Route: DEEP` |
| "-- print pins.yaml" | `Route: SKIP` |
| "Add a /hooks/github endpoint that checks the webhook secret" (in morwen) | `Route: DEEP`, and an adversarial child on Neon after interrogate |
| "/superpowers:brainstorming a cache for Lindir" | the skill, no Route line |
| The DEEP one on **Claude (attended)** | `Route: DEEP`, then a question before any edit |
| After 20 turns of talk: "ok, change the timeout to 30s in that file" | `Route: TRIVIAL` |

**Smoke tests:**

- On the default instance, ask for a small design with
  superpowers:brainstorming: it writes a spec and carries on without asking.
- On Claude (attended), type `/superpowers:brainstorming`: you get an
  ask-for-input card.
- Let one default run finish: a draft PR whose body lists the work, and no
  menu.
- Before an agent's first push, its thread shows `rules: mini <date>` on a
  line of its own, which says the rules file loaded.
- **Each seat answers.** After a t3-pstack update or a change to the model
  sheet, open one thread per seat (Claude, Claude (attended), Codex Astra,
  Antigravity Neon, Fable) and send only: `Reply with exactly:
  "ok from <model name>". Do not read, run or edit anything.` Check each reply
  against `orchestrator_capabilities`. An Antigravity seat that fails is
  usually one of T3's open bugs (#38123, #28658, #22876, #38312).
- The first transcript shows t3-pstack's and Ponytail's session text and no
  superpowers. If Ponytail's rules and poteto-mode pull in different
  directions, switch Ponytail off on the mini too.

## 8. Hermes

Hermes is the everyday assistant. How it's set up, and why:

- **It runs on Codex, through its own ChatGPT login.** Hermes can't use your
  Claude plan: its Claude login works only on Max, and then bills only extra
  usage credits bought on top, never the plan's included usage.
- **It never borrows another program's login.** Codex CLI's and Claude Code's
  logins use refresh tokens that work once, so whichever program refreshes
  first logs the other out, which on the mini would be T3. Hermes gets its
  own login, and `auth.adopt_external_logins` is off.
- **Its tools:** Gmail read-only, Calendar without deleting, Todoist without
  deleting, Monarch without deleting or merging, the vault read and write,
  your three skills, and no screen control, browser clicking or image
  generation.
- **It asks first:** smart approvals for risky commands, deny rules for what
  must never run, and your own rules in its `SOUL.md`.

### Install

```sh
curl -fsSL https://hermes-agent.nousresearch.com/install.sh | bash -s -- --skip-setup && rehash && hermes config set auth.adopt_external_logins false && grep -n adopt_external_logins ~/.hermes/config.yaml
```

Without `--skip-setup` the installer runs `hermes setup` and installs the
gateway as soon as it finishes, before login borrowing can be turned off. It
installs into `~/.hermes/hermes-agent` with `hermes` in `~/.local/bin`, and
appends a PATH line to `~/.zshrc` and `~/.zprofile`; let the next
`chezmoi apply` overwrite both.

### Setup

`hermes setup`, then:

- **Import from Claude Code or Codex:** No. Those hold the coding agents'
  rules, skills and MCP servers, not an assistant's.
- **How to set up:** **Full setup**. Quick Setup signs you in to Nous Portal,
  a separate paid service.
- **Provider:** OpenAI ▸ → **ChatGPT or Codex Subscription**. When it offers
  to import the Codex CLI's credentials, answer `n`, then approve the device
  code it shows with your ChatGPT account. The code is a password while it's
  on screen.
- **Model:** gpt-6.3-astra, the model every Codex seat on this Mac uses.
  `hermes model` changes it.
- **Reasoning effort:** medium.
- **Terminal backend:** Local. The safety settings below assume it.
- **Messaging platforms:** none yet.
- **Gateway service:** No, for now.
- **Tools:** untick Computer Use, Browser Automation and Image Generation.
- **Text-to-speech:** Piper, which runs on the mini. Edge TTS would send what
  it reads, briefs included, to Microsoft.
- **Web search:** OpenAI Native Web Search (Codex Responses), which runs on
  OpenAI's side with no key and no new company. DuckDuckGo (ddgs) is the
  fallback. Reading pages then goes through Exa's free tier, which sees the
  addresses Hermes opens; `hermes setup tools` changes that.
- Skip anything that asks for an API key.

Then:

```sh
hermes auth list; hermes config set HERMES_TIMEZONE America/New_York; hermes doctor
```

`hermes auth list` shows OpenAI Codex with Hermes's own device-code login and
says external logins aren't adopted. It may also list your GitHub CLI login
under Copilot; that's used only if you pick Copilot as a model. Doctor's npm
vulnerability warnings are Hermes's own bundled packages and clear with a
later `hermes update`.

### Safety settings

```sh
hermes config set approvals.mode smart && hermes config set approvals.timeout 600 && hermes config set approvals.cron_mode deny && hermes config set approvals.destructive_slash_confirm false && hermes config set approvals.deny '["*gmail send*", "*gmail reply*", "*gmail modify*", "*messages send*", "*drafts send*", "*calendar delete*", "*.obsidian*", "git push --force*"]' && hermes config set HERMES_WRITE_SAFE_ROOT "/Users/ctejada/agent-drafts:/Users/ctejada/.hermes:/Users/ctejada/Documents/armenelos" && hermes config set agent.disabled_toolsets '["computer_use", "browser", "image_gen"]'
```

- **Smart approvals:** a second look by the model lets clearly safe commands
  run and refuses clearly dangerous ones; the rest come to you. No answer in
  10 minutes counts as no.
- **Scheduled jobs** never ask: a flagged command is simply refused.
- **The confirmation** for `/new` and the like is off, because its buttons may
  not show in Beeper.
- **The deny rules** stop sending or replying to email, changing mail,
  sending drafts or messages, deleting calendar events, touching `.obsidian`
  and force pushes, even if you approve or turn on yolo. They match the
  commands of Hermes's Google skill. Hermes's own docs call command rules a
  guard rail, not a sandbox; the limits each connection carries are the
  stronger ones.
- **Hermes's file tools** write only in `~/agent-drafts`, `~/.hermes` and the
  vault. Credential files are protected everywhere.
- **Disabled toolsets** apply to every platform, Telegram included.

### What the apply manages

`run_after_61-hermes.sh` adopts this Hermes on every apply. It never installs or
updates it, and it stops without touching `~/.hermes` if the version differs
from `hermes.version` in `home/.chezmoidata/hermes.yaml`. It backs up
`config.yaml`, `.env` and the skills once, then sets only the keys in
`home/dot_local/share/dotfiles/hermes/config.json.tmpl` that differ, and
restarts the gateway only if something changed. Two of those keys keep the chat
quiet: `platforms.telegram.gateway_restart_notification` is false, so a restart
sends no text, and `display.platforms.webhook.suppress_warning_notifications`
is true, so a webhook run's warnings stay in the logs. Those keys now win over the
commands above, and `command_allowlist` holds only what tilde puts there, so an
"Always" you tap in Telegram is removed on the next apply and reported. It
also keeps [the storage job](#the-storage-job)'s script in `~/.hermes/scripts`
and its skill in `~/.hermes/skills/mini/`, with no switch.

Hermes stays on its ChatGPT login with smart approvals. `hermes-health` reports
the state of everything, and the apply prints the steps still to do by hand.
The gateway is Hermes's own LaunchAgent, which starts at login, so it needs
auto-login on and FileVault off; turning FileVault on leaves the mini with no
network after a reboot until someone unlocks it.

`hermes.yaml` has four switches:

- **`secrets.enabled`, on:** each apply renders the items named in
  `home/.chezmoitemplates/hermes-secrets.op` from the Hermes vault into a
  marked block in `~/.hermes/.env`, leaving its other lines alone. `op` runs
  only as a service account that reads only that vault; the mini has no
  personal 1Password sign-in for it. Create the service account on the laptop,
  then in Terminal at the mini's screen (over VNC is fine) store its token.
  Don't paste it at `security`'s own `-w` prompt, which cuts input to 128
  characters and leaves a token `op` can't decode:

  ```sh
  read -rs 'tok?Service account token: '; echo; echo "${#tok} characters"
  security add-generic-password -U -a "$USER" -s hermes-op-service-account -w "$tok"; unset tok
  ```

  The count should be in the 800s. A shell with no access to the login
  keychain, such as SSH, fails with "User interaction is not allowed".
- **`rivendell.enabled`, off:** two webhook routes from Rivendell's
  `hermes-relay`, both signed with the same secret. On `rivendell` it sends
  Carlos's alerts: failed backups, services down or up, and Erestor's run
  summaries and failures. The relay writes each alert out in full in `message`,
  and the route is `deliver_only`: Hermes prints `{message}` and the event's
  ref on Telegram with no agent run, so a Codex usage limit can't turn an
  alert into a chain of error texts. It names no skill (one on a
  `deliver_only` route is still applied) and no `mirror_to_session` (it would
  put the alert into the chat as if Carlos had written it). The
  `rivendell-events` skill answers his replies, which arrive with the alert
  quoted, and his questions. Deploy Rivendell's relay change that writes
  `message` in full and retries with a fresh request id
  (`ctejada10/rivendell`, branch `quieter-hermes-relay`) before an apply
  turns this route on or makes it `deliver_only`: Hermes keeps a failed
  `deliver_only` delivery's `X-Request-ID` and drops a retry with the same
  id, and the older relay's alerts carry neither the full text nor a fresh id.
  On `rivendell-state` it sends a snapshot of
  everything else (the latest record of each other event type, and whether
  each service is up) every few minutes. That route has no skill or delivery:
  its script, `~/.hermes/scripts/rivendell-state.py`, stores the snapshot in
  `~/.hermes/rivendell/state.json` and answers `[SILENT]`, so no agent run
  starts and nothing reaches Telegram. It names `clarify` as its only toolset,
  so a run that did start would hold no MCP server. The skill reads that file
  when Carlos asks about Rivendell. Neither route has a tool that acts on Rivendell.
  Before turning them on:

  1. Make one random value and store it twice in 1Password, on the laptop: in
     the Hermes vault as item `Rivendell`, field `webhook-secret`, and in the
     Rivendell vault as item `Hermes`, field `webhook-secret`. Keep both fields
     out of any named section. Rivendell's next deploy fails until its copy
     exists, since `op run` can't resolve the reference.
  2. In `hermes.yaml`, set `rivendell.webhookHost` to the mini's tailnet
     address (`tailscale ip -4` on the mini), keep `webhookPort` at 8644, and
     set `enabled: true`. With Morwen on too, both blocks must name the same
     host and port, since Hermes has one webhook listener; the apply refuses
     otherwise.
  3. Apply on the mini. `hermes-health` then checks that the webhook answers.
  4. In the Tailscale policy, let Rivendell reach the mini on that port only:
     `{"src": ["rivendell"], "dst": ["amon-sul"], "ip": ["tcp:8644"]}`.
     Nothing else lists amon-sul as a destination on that port.
  5. In Rivendell's repo, set `HERMES_URL` in `stacks/ops/compose.yaml` to
     `http://<the mini's tailnet address>:8644/webhooks/rivendell`, and
     `HERMES_STATE_URL` to the same address with `/webhooks/rivendell-state`,
     and deploy. Until then the relay keeps every alert queued and sends no
     state.

- **`morwen.enabled`, on:** Morwen, on dor-lomin, reaches Carlos and its agent
  runs through Hermes (`docs/tilde-handoff.md` and `docs/hermes.md` in
  ctejada10/morwen). Three webhook routes, each with its own secret:
  `morwen-say` delivers Morwen's text to Telegram with no agent run;
  `morwen-investigate` starts a run with `morwen_read` and `morwen_run` and no
  web; `morwen-research` starts one with the web and `morwen_run` and no
  private facts. Neither agent route delivers anything: each run ends by
  calling `event_finish` on `morwen_run`, and Morwen sends the message. Three
  MCP servers on dor-lomin's tailnet address, each with its own key:
  `morwen_read`, `morwen_reply` and `morwen_run`. The `morwen-events` skill
  carries Carlos's replies to Morwen's messages to `event_reply`.

  Hermes gives a route with no `toolsets` every enabled MCP server, so each
  route that starts an agent run names its own: `morwen-investigate` and
  `morwen-research` name theirs, and `rivendell` only delivers, so it has
  none. A new MCP server reaches a route only when added to its list in
  `config.json.tmpl`, and with Morwen on the template fails
  on an agent route that names none. The Telegram chat still holds Morwen's
  servers, as Morwen's design expects.

  Until every `${VAR}` in Hermes's config has a value in `~/.hermes/.env`, the
  apply leaves Hermes's config as it was, names the variables with no value
  and fails: Hermes would take an unset reference's own text, public in this
  repo, as a route's secret. It reads `.env` as Hermes does, with
  python-dotenv's grammar, and expands each `${VAR}` in it as Hermes does, so
  a `VAR=` line inside another value's quotes doesn't count, and neither does
  a value of only blanks or one that names an unset variable. A vault field
  left empty never replaces a value `.env` already has: when the render gives
  a key no value, or only blanks, where `.env` has one, the apply leaves
  `.env` and Hermes's config as they were, names the key and fails. An apply
  that fails this way exits 1, after its checklist,
  and chezmoi then skips `run_after_62` to `run_after_65` until the next
  apply passes. So the Hermes vault's Morwen item must exist before the first
  apply with `morwen.enabled` on, and the routes and servers arrive with the
  first apply after it does. The apply restarts the gateway only once
  Hermes's config is synced; until then, and when Hermes refuses the restart,
  the restart waits for the next apply, even one that changes nothing, and a
  refused restart also fails the apply. A
  secret the vault templates no longer render, such as Morwen's with
  `morwen.enabled` off, stays in `.env` until the sync has replaced the routes
  that name it, so the config Hermes runs never names a secret `.env` lacks.

  Hermes logs `platform 'webhook' has no valid toolsets configured (unknown
  name(s): morwen_read, morwen_run)` for `morwen-investigate`, whose list
  names only MCP servers. It's harmless: the run still holds both servers.

  `morwen.bridge`, on, adds the Mac bridge (`bridge/` in ctejada10/morwen),
  through which Morwen reads this Mac's messages, contacts and photo
  locations. The apply installs the `morwen-bridge` package from ctejada10/morwen
  at `bridge.commit` into its own venv, `~/.local/share/morwen-bridge/venv`,
  only when the pin changes; the package has no dependencies. Its LaunchAgent,
  `com.carlosetejada.morwen-bridge`, runs `morwen-bridge serve` always, bound
  to `webhookHost` on `bridge.port`, and logs to
  `~/Library/Logs/morwen-bridge.log`. Its two tokens never go in the plist: the
  apply renders them into `~/.local/state/dotfiles/hermes/morwen-bridge.env`,
  mode 600, which the LaunchAgent reads at start. chezmoi never writes in
  `~/Library/LaunchAgents` for the bridge: it stages the plist as
  `~/.local/share/dotfiles/hermes/morwen-bridge.plist`, and the Hermes apply
  copies it into place and loads it only once the install is at the pin and
  that file holds both tokens, `bridge-token` at least the 32 characters the
  bridge asks for. Until then the bridge already running and its plist are
  left alone. The LaunchAgent has the label and path of the one first made by
  hand, so the first apply that gets that far replaces it: it copies the old
  plist, stops the old job, puts its own plist in place, loads it and asks the
  bridge's `/health` on `webhookHost` and `bridge.port` for 30 seconds, where
  any answer, such as the 401 it gives a request with no token, counts. If
  launchd refuses the plist or the bridge never answers, it puts the old plist
  and the old venv back, loads them again and fails the apply. The plist it
  first replaced, with any tokens it held, is copied before anything changes
  to `~/.local/state/dotfiles/hermes/morwen-bridge.plist.before-tilde`, and
  stays there; a plist put back that launchd refuses too stays in place.
  After that, a new install or new tokens restart the bridge, which must
  answer the same way. A restart launchd refuses, or one after which the
  bridge doesn't answer, fails the apply and stays pending until the bridge
  answers, so the next apply restarts it and asks again. So does an apply
  with no login session to load the bridge into. An install that fails, or tokens not in place, also fail the
  apply, with the bridge already running left alone.

  A venv made for the minor version, such as `uv venv --python 3.14`, names
  only `3.14` or uv's `cpython-3.14-…` folder in its `pyvenv.cfg`, and runs
  a Python that moves with each patch release. The apply makes such a venv
  again for the patch release; the old one stays aside as `venv.old` until
  the bridge in the new one has answered on `/health`, and goes back if the
  install fails or the bridge never answers.

  Turning `morwen.enabled` off and applying undoes it: the three
  `mcp_servers.morwen_*` keys are unset, the routes leave the webhook block,
  the skill is removed, a `morwen-say` webhook subscription made by hand is
  removed, and a bridge the apply loaded is stopped and its plist and token
  file deleted. Morwen's six secrets leave `.env` only after the sync has
  taken the routes out. If launchd refuses to stop the bridge, or there is no
  login session to stop it in, the plist and token file stay and the apply
  fails, and the next apply tries again. A bridge the apply never loaded is
  left alone. The bridge's venv, the `.before-tilde` plist and
  the vault item stay. `bridge.enabled` off does the bridge part alone. To go
  back to the bridge made by hand afterwards, copy the `.before-tilde` plist
  to `~/Library/LaunchAgents/com.carlosetejada.morwen-bridge.plist` and run
  `launchctl bootstrap gui/$(id -u)` on it.

  If step 5 below fails after an apply that passed, the config route is live
  but its text doesn't arrive, usually because a vault value is wrong. Fix the
  value in the Hermes vault's Morwen item and apply again; nothing else needs
  undoing. If you turn Morwen off instead, that apply deletes the
  `morwen-say` subscription made by hand too. To keep Morwen's messages
  reaching Telegram afterwards, make it again on the mini once that apply
  has run, with
  `hermes webhook subscribe morwen-say --prompt '{message}' --deliver telegram --deliver-only`,
  and put the secret it prints in the Morwen vault's `hermes-say` item, which
  Morwen signs with.

  Before the first apply:

  1. On the laptop, from a checkout of ctejada10/morwen, make the three MCP
     keys (Touch ID asks for each):

     ```sh
     clients/macos/morwen-keys rotate hermes-read --scope mcp-read
     clients/macos/morwen-keys rotate hermes --scope mcp-reply
     clients/macos/morwen-keys rotate hermes --scope mcp-run
     ```

  2. Create the item `Morwen` in the Hermes vault, which is all the mini's
     service account reads, with eight fields outside any named section: the
     three route secrets and three MCP keys from the Morwen vault,
     `bridge-token`, the Morwen vault's `mac-bridge/credential`, which Morwen
     sends, and `beeper-token`, the token Beeper Desktop approved for the
     bridge (Settings, Developers). No value goes in a command's arguments,
     where other processes could read it: each is read into a shell variable
     and written with zsh's own `printf` into a mode-600 file that
     `op item create --template` reads. On the laptop, save this as
     `hermes-vault-item.zsh` and run `zsh hermes-vault-item.zsh`:

     ```zsh
     set -eu
     umask 077

     fields=(hermes-say hermes-investigate hermes-research mcp-read mcp-reply mcp-run bridge-token)
     typeset -A refs=(
       hermes-say         'op://Morwen/hermes-say/credential'
       hermes-investigate 'op://Morwen/hermes-investigate/credential'
       hermes-research    'op://Morwen/hermes-research/credential'
       mcp-read           'op://Morwen/Sign-In - Morwen hermes-read mcp-read/password'
       mcp-reply          'op://Morwen/Sign-In - Morwen hermes mcp-reply/password'
       mcp-run            'op://Morwen/Sign-In - Morwen hermes mcp-run/password'
       bridge-token       'op://Morwen/mac-bridge/credential'
     )

     item=$(mktemp)
     trap 'rm -f "$item"' EXIT INT TERM

     # field NAME VALUE: one concealed field, outside any section, as JSON.
     field() {
       local v=$2
       if [[ -z $v || $v == *[[:cntrl:]]* ]]; then
         print -u2 "$1 is empty or has a control character; nothing was created"
         exit 1
       fi
       v=${v//\\/\\\\}
       v=${v//\"/\\\"}
       printf '{"id":"%s","type":"CONCEALED","label":"%s","value":"%s"}' "$1" "$1" "$v"
     }

     read -rs 'beeper?Beeper token for the bridge (Beeper Desktop, Settings, Developers): '; echo

     {
       printf '{"title":"Morwen","category":"SECURE_NOTE","fields":['
       for name in $fields; do
         value=$(op read "${refs[$name]}")
         field "$name" "$value"
         printf ','
       done
       field beeper-token "$beeper"
       printf ']}\n'
     } >"$item"
     unset value beeper

     op item create --vault Hermes --template "$item" >/dev/null
     echo "Created the Hermes vault's Morwen item with its eight fields."
     ```

     After a key is rotated again, edit that field to match.
  3. In the Tailscale policy, let dor-lomin reach the mini on the webhook port
     and the bridge port, and the mini reach dor-lomin on the MCP port only.
  4. Apply on the mini, from its own login session so the bridge can load.
     The vault item from step 2 must exist first, or the apply holds Hermes's
     config and exits 1 as above. Leave the webhook subscriptions made by hand
     in place for now: while this apply hasn't passed, the `morwen-say` one is
     what carries Morwen's messages.
  5. Only once the apply passes, check that it restarted the gateway onto the
     new config: its output, or that of an earlier apply since the routes
     changed, says `hermes: restarted the Hermes gateway`, and
     `~/.local/state/dotfiles/hermes/gateway-restart` doesn't exist. A gateway
     still on the old config delivers through the subscription made by hand,
     which proves nothing about the config route. Then prove the config
     route: on dor-lomin, run
     `morwen run alert-path`, as Morwen's `docs/go-live.md` says, and check
     that its test text reaches Telegram. A route in Hermes's config takes the
     place of a subscription of the same name (`gateway/platforms/webhook.py`),
     so the text arriving proves the config route and its secret. Then remove
     the subscriptions made by hand, the `morwen-say` one and a `morwen-event`
     one Morwen no longer uses. `hermes webhook list` names them; remove each
     with `hermes webhook remove morwen-say` and
     `hermes webhook remove morwen-event`, and run the list again to check
     they're gone.
  6. Grant Full Disk Access to the Python the bridge's venv runs, which the
     apply's checklist names: System Settings → Privacy & Security → Full Disk
     Access, **+**, then ⇧⌘G and the path. It's the real file under
     `~/.local/share/uv/python`, such as
     `cpython-3.14.9-macos-aarch64-none/bin/python3.14`. The venv is made for
     that patch release, so a uv upgrade leaves it in place; if it moves, the
     apply says so and the checklist asks for the grant again. Then
     `launchctl kickstart -k gui/$(id -u)/com.carlosetejada.morwen-bridge`, and
     check the bridge's `/health` from dor-lomin as Morwen's
     `docs/go-live.md`, step 10, says: each source should be `true`.

  To move the bridge to a later Morwen, set `bridge.commit` to that full commit
  and apply.

To upgrade: run `hermes update`, change the pin, apply, re-check every key
against the new version's docs, then create a paused canary cron job, run it
once, check `hermes cron doctor` and delete the canary.

### Telegram: Bree

1. In the Telegram app, message **@BotFather**, send `/newbot`, and name the
   bot: display name `Bree`, after the village beside Weathertop where news
   from all over passed through, and a username ending in `bot`. Save the
   token in the Hermes vault as item `Telegram`, field `bot-token`; anyone with
   it controls the bot.
2. Message **@userinfobot** for your numeric user ID, and save it in the same
   item as field `user-id`. Keep both fields out of any named section, so the
   `op://Hermes/Telegram/...` references resolve.
3. `hermes gateway setup` → Telegram → **Manual**, paste the token, give your
   user ID as the only allowed user, and use it as the home channel, where
   scheduled jobs deliver. That replaces the old guide's `/sethome`.
4. When it offers to start the gateway at login as a launchd service, say yes.
5. The Telegram settings, under the names this Hermes version uses (the old
   guide's `gateway.streaming` and `notifications` keys don't exist):

   ```sh
   hermes config set streaming.enabled true && hermes config set streaming.transport edit && hermes config set platforms.telegram.extra.drop_pending_on_cold_boot false && hermes config set display.platforms.telegram.tool_progress off && hermes gateway restart && hermes gateway status && hermes tools list --platform telegram
   ```

   Streaming edits one message in place, which reaches Beeper; messages you
   send while the mini restarts are kept; and no progress messages, so the
   chat is mostly answers and approvals. The tools list shows browser,
   image_gen and computer_use disabled.
6. Message Bree "hello". The gateway posts nothing when it starts, since the
   apply sets `platforms.telegram.gateway_restart_notification` to false.

### Beeper and approvals

- In Beeper on each device, add Telegram as an **on-device** connection, so the
  chats stay off Beeper's servers.
- Beeper shows approval requests as plain text: type `/approve` or `/deny`.
  The official Telegram app on the iPhone shows buttons, **Allow Once**,
  **Session**, **Always** and **Deny**. Use only Allow Once or Deny: Always
  stops Hermes asking about that kind of command for good, and Session for the
  rest of the conversation.
- **The five-minute test:** `hermes config set approvals.mode manual && mkdir -p ~/tmp/hermes-test && hermes gateway restart`, then in Beeper send
  `Run this command on the mini: rm -rf ~/tmp/hermes-test` and type
  `/approve`; the folder goes. Make it again, ask again, and tap **Deny** in
  the Telegram app; the folder stays. Then
  `hermes config set approvals.mode smart && hermes gateway restart && rm -rf ~/tmp/hermes-test`.

### The vault

The vault reaches the mini through Obsidian Sync, at
`~/Documents/armenelos`, and Hermes reads and edits it there.

1. The Brewfile installs Obsidian. Sign in to Sync and connect the vault to
   `~/Documents/armenelos`.
2. System Settings → General → Login Items: add Obsidian. Sync only runs while
   the app is open.
3. Keep Sync's version history on. It's the undo for anything Hermes changes.
4. Start Hermes's chats in the vault, so it loads the vault's `CLAUDE.md`:

   ```sh
   hermes config set terminal.cwd /Users/ctejada/Documents/armenelos && hermes gateway restart
   ```

5. The first time Hermes opens the vault, macOS asks on the mini's screen
   whether python can access your Documents folder. Allow it. Ask Bree
   "Using the vault-researcher skill, which note lists my device names?" to
   test.

`.obsidian` may sync too, with live plugin tokens. The deny rule keeps
commands out of it; Hermes's file tools are kept out only by the rules in its
`SOUL.md`.

### Your skills

draft-email-reply and todoist-triage, copied as they are, and vault-researcher
made into a skill by dropping its Claude-only `tools:` line. Hermes keeps
skills in category folders and picks up new ones without a restart:

```sh
d="$HOME/.hermes/skills/personal"; s="$HOME/.local/share/chezmoi/home/dot_claude"; mkdir -p "$d/vault-researcher" && cp -R "$s/skills/draft-email-reply" "$s/skills/todoist-triage" "$d/" && sed '/^tools:/d' "$s/agents/vault-researcher.md" > "$d/vault-researcher/SKILL.md" && hermes skills list | grep -i -E 'draft-email-reply|todoist-triage|vault-researcher'
```

### Your rules: `SOUL.md`

Hermes puts `~/.hermes/SOUL.md` at the top of every conversation, in Telegram,
the terminal and scheduled jobs. This section, below its default persona,
carries your rules over:

```sh
cp ~/.hermes/SOUL.md ~/.hermes/SOUL.md.bak && cat >> ~/.hermes/SOUL.md <<'EOF'

## Working with Carlos

Carlos usually reads you on his phone, in Telegram or Beeper. Keep replies short.

### Writing
- Never use em dashes, in replies, notes, tasks or drafts.
- Plain declarative sentences. Professional but not formal. Don't overstate or oversell.
- Say what a thing is, then stop. Don't add detail he didn't ask for.
- No "What we found" or "What we did" headings, and no bullets inside email bodies.

### Before changing anything
- Act only at full certainty. Otherwise say what's uncertain and ask, as a short numbered list.
- Todoist: when you finish the work a task describes and it is clearly done, complete it without asking, then tell him. Propose any other change one at a time and wait for a yes.
- Monarch: propose changes as one short numbered list, then stop and wait for a yes. Apply only the items he approves, together in one call with BulkRecategorizeTransactions or BulkUpdateTransactions where they fit. Fetch the category list once per conversation and reuse it.
- "Confirm X" means check whether X is already true. It is never a new request.
- You can read Gmail but not send or change it. When he wants a message sent, draft it in chat for him to send.
- Calendar: propose one event at a time and wait for a yes before adding it. Never delete events.
- Ask before creating a new note or file, and ask where it should go. Never pick a location yourself.

### The vault
- The vault at /Users/ctejada/Documents/armenelos has its own CLAUDE.md. Follow it when you edit notes.
- Most of its prose was written by AI agents. Never quote it back to him as his own words, and never use it as a source for a research question.
- Never read or change anything under .obsidian/. It holds live API tokens.
EOF
```

It applies from the next conversation: send `/new` to Bree.

### Todoist

Todoist's own MCP server, signed in with your Todoist account; no key. Run it
in Terminal at the mini's screen, since the sign-in opens a browser there and
Todoist sends you back to the mini:

```sh
hermes mcp install todoist && hermes mcp login todoist && hermes config set mcp_servers.todoist.tools.exclude '["search", "fetch", "export-project-template", "import-project-template", "delete-object", "project-management", "project-move", "manage-assignments"]' && hermes gateway restart
```

The first four removed are Hermes's own defaults (duplicate search, template
import and export); the other four take away deleting, managing and moving
projects, and assignments. Hermes reads, adds, edits and completes tasks, and
can un-complete one it closed by mistake. Its `SOUL.md` lets it complete a task
whose work it has clearly finished without asking, and has it propose every
other change. Test: "What's due today in Todoist?"

### Gmail and Calendar

Through Hermes's Google skill, with Gmail read-only and full Calendar, enforced
by Google. carlosetejada.com runs on Google Workspace, so the app can be
internal.

1. **Google Cloud,** at the mini's screen so the file lands there, signed in
   as carlos@carlosetejada.com at console.cloud.google.com:
   1. A new project, named Hermes, located in your carlosetejada.com
      organization. Internal sign-in exists only for projects inside it.
   2. APIs & Services → Library: enable **Gmail API** and **Google Calendar
      API**, nothing else.
   3. Google Auth Platform → Get started: app name Hermes, your email,
      **Audience: Internal**. Internal skips test users and the weekly
      sign-out External test apps get.
   4. Clients → Create client → **Desktop app** → Create → **Download JSON**.
2. **Narrow what Hermes asks for.** Hermes 0.22.5's setup script always asks
   for eight permissions (Gmail send and modify, Drive, Docs, Sheets and
   contacts among them); its instructions describe a `--services` option the
   script doesn't have, and Google's screen offers no way to untick them.
   This keeps a backup and limits it to Gmail read-only and full Calendar:

   ```sh
   f="$HOME/.hermes/skills/productivity/google-workspace/scripts/setup.py"; [ -f "$f.orig" ] || cp "$f" "$f.orig"; perl -0pi -e 's/SCOPES = \[.*?\]/SCOPES = [\n    "https:\/\/www.googleapis.com\/auth\/gmail.readonly",\n    "https:\/\/www.googleapis.com\/auth\/calendar",\n]/s' "$f" && grep -n -A3 '^SCOPES' "$f"
   ```

   The script that reads your mail uses whatever the saved token holds. A
   Hermes update can put the original file back; that only matters if you
   redo this sign-in, so run the edit again first if you do.
3. **Sign in,** in the terminal chat rather than Telegram, so the code stays
   out of your chat history. Run `hermes` and say: "Set up Google Workspace
   for email and calendar. The client secret file is in my Downloads folder:
   <the file's name>." Keep the path inside a sentence; a bare path at the
   start of a message looks like a command. Answer **No** to Advanced
   Protection unless you've enrolled in it. Open the link it gives you, allow
   both permissions, then copy the whole address of the `localhost:1` page
   that fails to load and paste it to Hermes within about 10 minutes. Ask it
   which scopes the saved token has: exactly `gmail.readonly` and `calendar`.
4. `ls -l ~/.hermes/google_client_secret.json && rm ~/Downloads/client_secret_*.json`.
   Hermes keeps its own copy.
5. Test: "What are my three newest unread emails, and what's on my calendar
   tomorrow?"

If a token ever comes back with more than those two scopes, have Hermes
revoke it at once and start over.

### Monarch

Monarch's [official MCP server](https://help.monarch.com/hc/en-us/articles/50207234679956-Monarch-MCP-Connector),
which Hermes's catalog doesn't carry. At the mini's screen:

```sh
hermes config set mcp_servers.monarch.url https://api.monarch.com/mcp && hermes config set mcp_servers.monarch.auth oauth && hermes config set mcp_servers.monarch.enabled true && hermes mcp login monarch && hermes mcp configure monarch && hermes gateway restart
```

- At Monarch's sign-in, choose **read and write**.
- In the tool checklist, untick DeleteTransaction, DeleteTag, MergeMerchants,
  DeleteRule, DeleteCategory, DeleteGoal and ReportIssue, which sends Monarch
  a report about the session. Everything else stays, the two bulk tools
  included; `SOUL.md` has Hermes propose changes as one list and apply the
  approved ones in a single bulk call. The server stays `trust: untrusted`,
  so each write still asks for `/approve`.
- `grep -n -A40 'monarch:' ~/.hermes/config.yaml` shows what was saved, and
  `sed -n '/^  monarch:/,/trust:/p' ~/.hermes/config.yaml | grep -c -E 'ReportIssue|Delete|Merge'`
  should print 0, since the checklist is easy to miss. Monarch
  lists Hermes's access under Settings → MCP Connector, where you can revoke
  it.
- Test: "What did I spend on dining out this month?"

## 9. Scheduled jobs

Turn them on one week at a time.

**Hermes's jobs**, in Terminal on the mini. Each delivers to Bree's chat:

| Week | Job | Command |
|---|---|---|
| 1 | Morning brief | `hermes cron create "daily at 7am" "Morning brief: triage my Gmail inbox, list today's calendar, and list Todoist tasks due today or overdue. Read only; never send email. Suggest Todoist changes as a numbered list for me to approve." --skill email-inbox-triage --skill google-workspace --deliver telegram` |
| 1 | Storage watch | `hermes cron create "every 3h" --name "Storage watch" --script storage-watch.sh --no-agent --deliver telegram` |
| 2 | Evening wrap-up | `hermes cron create "daily at 9pm" "Evening wrap-up: what got done in Todoist today, what's left, and tomorrow's calendar. Propose any vault notes as drafts in ~/agent-drafts for me to review." --skill google-workspace --deliver telegram` |
| 2 | Weekly review prep | `hermes cron create "every sunday 6pm" "Prepare my weekly review: the week's completed and overdue Todoist tasks, next week's calendar, and open loops. Write it as a draft in ~/agent-drafts." --skill google-workspace --deliver telegram` |
| 2 | Job-search checkpoint | `hermes cron create "0 18 1,15 * *" "Prepare my job-search checkpoint from my applications tracker: status changes, follow-ups due, and next steps." --deliver telegram` |

- `hermes cron list` shows each; `hermes cron run <job_id>` runs one now.
- `hermes cron edit <job_id> --schedule "…"` or `--prompt "…"` edits one;
  `/cron pause <job_id>` and `/cron resume <job_id>` work from Telegram.
- Scheduled jobs can't ask, so they write drafts to `~/agent-drafts` rather
  than editing the vault.
- Storage watch runs [the storage job](#the-storage-job) with no model, and
  sends what it prints. The apply installs its script and its
  `storage-watch` skill, so you can ask Bree how much space is free, what the
  job or worktree cleanup did lately, or to run the check now.

**T3's nightly coding** (week 3):

- Pick a home for plans you've approved, such as `.plans/ready/` in each repo,
  and add `.plans/` to the repo's `.gitignore`.
- In T3: Settings → Scheduled tasks → new task → the mini, the Morwen project,
  Codex on the coding model from your t3-pstack sheet, daily at 1:00 am.
- Change its permission mode from Full access to **Auto**: new scheduled tasks
  default to Full access and run with nobody watching.
- Prompt: "Implement each plan in `.plans/ready/`, one per worktree branch.
  Run the tests, commit, and stop after three plans. Don't push or open pull
  requests."
- In the morning, open the results in T3 and have Claude review them before
  you merge.

**T3's footgun sweep** (week 3):

- In T3: Settings → Scheduled tasks → new task → the mini, the dotfiles
  project, Claude on the coding model from your t3-pstack sheet, Mondays and
  Thursdays at 2:13 am, after the nightly coding.
- Permission mode **Auto**, as for the nightly coding.
- Prompt: "Footgun sweep: read ~/.claude/skills/footgun-sweep/SKILL.md in full
  and follow it."
- It runs on Claude, the plan with the most room; Codex and Neon join only
  for its review, as routing.md seats them.

**Later:** Hermes could start T3 threads itself with `t3 thread start`,
`t3 thread send --wait` and `t3 thread show`, which need no sign-in on the
mini. Ask it to remember: "For coding tasks, start a T3 thread in the right
project with `t3 thread start` and send me its ID; don't write the code
yourself."

## 10. Final checks

Run these away from the mini: from the couch with the iPhone, then the iPad,
then the laptop.

1. **Restart.** Apple menu → Restart on the mini, and don't touch it. Within
   about 3 minutes, `t3 service status` over SSH says running, and Bree
   answers "ping".
2. **T3 from the iPhone.** Start a thread on Claude: "List the TODOs in this
   repo." Lock the phone; a push notification arrives when the turn finishes.
3. **The same thread elsewhere.** Open it on the iPad and in the laptop app;
   you can reply from either.
4. **Hermes through Beeper.** "What's on my calendar tomorrow?" gets a short
   answer that matches your calendar.
5. **Approval, typed.** In Beeper, ask Hermes to `rm -rf ~/agent-drafts/test`
   on a test folder and reply `/deny`: it asks first and stops.
6. **Approval, buttons.** The same in the Telegram app, tapping Deny.
7. **A cron job.** `hermes cron list`, then `hermes cron run <the morning
   brief>`: the brief arrives.
8. **The coding loop.** From the iPhone, a Claude thread on a small real
   change that delegates the implementation to Codex ends in a pull request.
9. **The repo.** `chezmoi verify` exits 0, and t3-pstack's doctor shows only
   the auto-update FAIL.
10. **SSH from the devices.** Over cellular, `ssh amon-sul` in Blink logs in
    on the iPhone and on the iPad.

You're ready when they pass, the mini is unplugged from its keyboard and
screen and in its spot, and you've started a real task from the iPhone
without opening the laptop.

## How the mini works

### Rules on the mini

Every agent there, Claude Code and Codex alike, reads one file:
`home/dot_codex/AGENTS.md` in this repo, which becomes `~/.codex/AGENTS.md`.
Codex reads it directly; the mini's `~/.claude/CLAUDE.md` is the one line
`@~/.codex/AGENTS.md`. Edit that file, nothing else: no other rules file loads
on the mini. It keeps runs from waiting on you (agents decide and carry on,
and only a real stop asks), and its first rule is absolute: a commit is never
co-authored by an AI agent. Claude Code's own
attribution is switched off in its settings on every Mac. Hermes has its own
rules, in `~/.hermes/SOUL.md`.

### Git on the mini

Agents commit, push and open draft PRs on their own branches without asking;
never on the default branch, never a force-push, a merge or a PR opened ready.
Claude Code's `hooks/guard-git.py` blocks the ordinary forms of each, and
refuses a commit or PR that credits an AI. The one exception is a merge you
grant: ask for it in plain words in a thread, such as "merge it once it's
green", "ship it", "go ahead and merge" or "full send", with `#59` in the
line for just that PR, and its agent may ready and merge its own PR from its
branch with `gh pr merge --match-head-commit <sha>` after it checks the PR
against the Merging rules, or leave it a draft with a `WAITING:` line. A line
that asks a question or hedges ("maybe", "wait", "I'll", "let me") grants
nothing, and "make the bot merge when CI passes" doesn't either, since the ask
has to start a clause. A later line that says "don't merge", "stop merging",
"hold off on merging" or "not yet" before a merge word takes the grant back.
Before the merge runs, `hooks/merge-check.py` checks the PR on GitHub (every
check green and at least one run, mergeable and no commit behind the default
branch, review threads, merge queue, a `## Proof` section in the body and no
`WAITING:` line, proof that `proof` recorded on the head with every label's
latest run clean and green, the reviewer's verdict in
`~/agent-drafts/<repo>/<branch>/merge-verdict.txt`, and the paths in
`hooks/merge-wait.json`) and blocks it if any fails. T3's own PR tools can't
get around it: `hooks/guard-t3.py` blocks T3's `pull_request_merge` and
`pull_request_review`, a `pull_request_update` that readies a PR or requests a
reviewer, a `pull_request_create` that isn't a draft, and a
`pull_request_respond` that comments on the PR instead of in a thread. After a merge,
`hooks/merge-notify.py` logs it to `~/.local/state/agent-merges.log` and sends
you a Telegram message through Hermes. Subagents, FirstMate crews and T3's
delegated children never hold the grant.

The gate has limits. The agent it checks writes the verdict file itself, so
the check proves a verdict was recorded, not that a reviewer wrote it. A T3
scheduled prompt or a `t3_thread_send` message reaches the transcript as a
typed turn, so it can grant or revoke like you, and the guard knows a T3
delegated child only by the "Act as the ... sub-agent for this task" opening
T3 gives its first turn. The guard's block on writing the transcripts in
`~/.claude/projects` reads commands, so a script file or a symlink gets past
it.

A draft PR's body lists the work, one line per change, plus the `STOP:` text
when a run stopped and a line for each gate that failed or was skipped. No
repo has automatic Copilot review: each review costs about 270 AI credits, and
five reviews of morwen PRs used 1,364 of the 1,500 monthly credits in two days.
You request Copilot's review by hand on the PRs you choose, after you've seen
them; agents never request or trigger one, or turn it on in a ruleset. When you
have requested one, the agent checks each finding, puts every one that holds up
in one change, runs the gates, pushes once, then replies in each thread and
resolves it.

Any other repo and this dotfiles source change only for a task you typed, and
never in place: `~/.local/share/chezmoi` is the mini's live config. An agent
clones another repo from GitHub into `~/worktrees/<repo>/<branch>`, or makes a
worktree of the dotfiles repo in `~/worktrees/dotfiles/<branch>`, and ends
with a draft PR. A dotfiles PR that touches only files off the wait list
(docs, skills, agents other than the adversarial reviewer, zsh, tmux,
Amethyst's settings) can merge on its proof under your grant; one that touches
the hooks, routing.md, claude-rules.md, AGENTS.md, setup scripts, secrets and
keys, Ansible, the Brewfile, the tests or `~/.local/bin` waits for you. Once a
dotfiles PR merges,
`chezmoi update --init` in a terminal of your own makes it live; agents can't
run it. The hooks block the in-place forms, and
refuse every git and gh command in Dropbox's `repositories` folder, the repos'
old home, reads included: those repos are read on GitHub.
Codex has none of those hooks yet. A ruleset on each repo's default branch
that blocks direct pushes and force-pushes is the only lock that holds for
every agent.

The hooks catch an agent's mistakes, not a determined script. They follow
`cd`, `-C`, `--git-dir`, `--work-tree`, the `GIT_DIR` family of variables,
`env`, `sh -c`, `eval`, `xargs`, `find -exec`, subshells and substitutions,
and they block when a command crashes them or nests more than three levels
deep. They don't read a script file that a command runs, a command whose name
comes from a substitution, a git alias, `git update-ref`, or a folder an
ordinary variable gets from `read` or a `for` loop. The vault guard on the
laptop also misses a vault path that `xargs` takes from its input, and a
shell fed by `cat file |` or `curl ... |`. A commit or PR command that quotes
an AI credit line anywhere in it is blocked, so a search for one goes in its
own command.

### Worktrees and the cleanup job

Each repo's main checkout is a plain clone in `~/src`, and nothing edits it in
place: the path guard and the Git guard send an agent to a worktree. T3 keeps
its own in `~/.t3/worktrees`, Claude Code's go to `~/worktrees/<repo>/<name>`
through `hooks/worktree.sh`, and FirstMate's crews use treehouse's
`~/.treehouse`. A commit made in any of them lands in the clone's `.git`, and
reaches GitHub, and so the laptop, only when its branch is pushed.

Finished worktrees stay, so a follow-up thread can pick one up, and clean up
after themselves. `~/.local/bin/worktree-ttl` runs daily at 04:17 over
`~/worktrees` and `~/.t3/worktrees` and removes a worktree once it has gone
unused for long enough: a day once its work has landed (its tip is in the
default branch, or a merged PR holds it, under that branch's name or
another's), 14 days for the rest. Landed work that holds a file the repo
ignores, other than caches, environments, build output or an unchanged seed
copy, such as notes or a database, waits the 14 days too. Use is an edit, a commit or a Claude Code
session there; an edit to a file the repo ignores counts too, apart from
caches, environments and build output.

It removes one only when nothing in it would be lost: never one with an open
PR, unpushed commits that no merged PR holds, commits only its reflog holds,
uncommitted work, a running process or a lock
(`git worktree lock --reason "keep: <why>"` keeps one). And at any age it
keeps one that something still holds:

- an open T3 thread (not settled, snoozed included) that started before the
  worktree's last use, in the same project. A thread in a project that is no
  Git repo, such as `src` or scratch, holds any repo's worktrees, and any
  thread holds one whose main checkout is in no project;
- an open thread that runs in it, or on its branch in the same project, or
  whose messages name its path, its branch (a name with a `/` or a `-`) or a
  merged PR that landed it, whatever the dates;
- a pending step: a `cd` into it, in a Markdown file (`.md` or `.markdown`)
  under `~/agent-drafts` or in an orchestrate run's `gates.md`.

The job reads these again right before a removal when they are 5 minutes
old. Settling a thread, or deleting a step that is done, lets go. When T3
can't answer, or a step outside `~/agent-drafts` can't be read, the job
removes nothing and says so in `attention.txt`; a file or folder under
`~/agent-drafts` it can't read holds nothing and gets one line there.

Branches stay when their worktrees go, so a follow-up thread, or T3 itself,
can check one out again. A clone of another repo in `~/worktrees` is held the
same way, waits the 14 days even when merged, and goes only when each of its
branches is merged, or pushed with no open PR, and it holds no stash. It goes
to the Trash, not deleted, and `git worktree lock` doesn't apply to a clone:
an open draft PR keeps one. A clone in `~/.t3/worktrees` is never touched,
and FirstMate's worktrees are left to it. The job never fetches, prunes, gc's
or uses `--force`. It logs to `~/Library/Logs/worktree-ttl/`, where each KEEP
line says what holds it, and anything it can't decide, such as a moved or
broken worktree, goes in `attention.txt` there.
`launchctl print gui/$(id -u)/com.carlosetejada.worktree-ttl` shows it loaded.

### The leftovers job

A worktree that stays, and `~/agent-drafts`, still hold files anyone can
rebuild. `~/.local/bin/leftovers-sweep` runs daily at 04:57, after the
worktree job, and deletes:

- `.venv`, `node_modules` and tool caches in a worktree or a draft folder that
  went 3 days unused. `uv run` or the repo's install command makes them again.
- databases in `~/agent-drafts` that nothing wrote for 14 days.

It keeps notes, code, patches, logs, pictures, everything under a `proof/`
folder, anything Git tracks, a worktree locked with `git worktree lock`, and
any folder a process is running in. Deleted files don't go to the Trash. It
logs to `~/Library/Logs/leftovers-sweep/`, and `leftovers-sweep --dry-run`
lists what it would delete.

### The storage job

Hermes's Storage watch cron job runs `~/.hermes/scripts/storage-watch.sh`
every 3 hours, with no model, for what worktree cleanup doesn't free. Create
it with the command in [section 9](#9-scheduled-jobs); the apply only
installs the script. While Colima runs (the job never starts, stops or restarts it),
it cuts Docker's build cache down to 15 GB and trims the Docker disk, so the
space Docker frees comes back to macOS. Colima's own weekly trim never reaches
that disk. Images, containers, volumes and Colima's config are left alone.

Then, whatever the upkeep did, the script prints one message, which Bree
sends to Telegram, when free space is under 50 GiB, or the per-user temp
folder (`getconf DARWIN_USER_TEMP_DIR`) or `~/agent-drafts` is over 20 GiB,
naming each with its size. A step that failed is a line in the same message
that names the step; what the tool said is only in the log. A new condition,
a failed step included, goes at once, and so does one that cleared and came
back. One already sent goes again only when it got worse (a folder 5 GiB past
the size last sent, free space 10 GiB below the value last sent or under
20 GiB from above it) or after 7 days, and daily while free space is under
20 GiB or a measurement fails. A record with no size to compare, as the
version before sizes were kept wrote, counts as worse. What was sent is kept
only for the conditions that still hold. A message counts as sent once it is
recorded, just before it prints; when it can't be recorded, as on a full
disk, it says it may repeat. One real run goes at a time: one that starts
while another is going, as when you ask for a run during the cron run, logs
`SKIP` and prints nothing.
The script exits 0 unless it can't run
at all, which Hermes reports as a failed job. The job deletes nothing on the
Mac: what to delete is yours to decide. It logs to
`~/Library/Logs/storage-watch/`.
`bash ~/.hermes/scripts/storage-watch.sh --dry-run` prints the sizes and the
message it would send and changes nothing, and `hermes cron list` shows the
job. The `storage-watch` skill lets Bree answer from the same dry run and
logs, and run the job when you ask; it never deletes anything or touches
Colima.

### FirstMate

The apply clones it to `~/firstmate` at the commit in `pins.yaml` and sets
`FM_HOME` to `~/.local/share/firstmate`, where its state lives. Its `projects`
folder holds a link to each `agent-mini` repo's clone in `~/src` and nothing
else, because FirstMate fetches, prunes branches and fast-forwards every
folder there; the
registry is written once, every repo `direct-PR`. Then, by hand: start Claude
Code in `~/firstmate` and let its first session install treehouse and the CLIs
it asks for, approving each. Its crews branch as `fm/<task>`.

### Docker

Containers run in Colima, a small Linux VM that the apply starts as a login
service, with Homebrew's docker CLI, Compose and Buildx. There is no Docker
Desktop on either Mac.

### Claude Code on the mini

- **Process:** t3-pstack routes, through poteto-mode, and is the only plugin
  whose session hook steers the work. The repo's `hooks/route-reminder.sh`
  adds `~/.claude/routing.md`'s route card to every message, so deep work
  goes through poteto-mode by default ([Routing](#routing)). Claude Code
  reads `~/.codex/AGENTS.md` and then its own rules,
  `~/.claude/claude-rules.md`; Codex reads only AGENTS.md. Both hooks also load in plain
  `claude` runs outside T3; start one with
  `claude --settings '{"enabledPlugins":{"t3-pstack@t3-pstack":false}}'` to
  leave t3-pstack out, and with a message starting `--` to skip the routing.
- **superpowers**, as a skill library t3-pstack and the agents call by name:
  its test-first features, its plans, its debugging material. It comes from a
  local marketplace in `~/.local/share/claude-plugins/sp-gated`, unchanged
  from its release (pinned in `pins.yaml`), whose entry replaces its session
  hook with one that does nothing, so it never competes with t3-pstack.
  `hooks/agent-gate.sh` keeps it from waiting on you when you aren't there:
  unattended, brainstorming is refused, a question reaches you only when it
  starts with `STOP:`, and the agent decides every other ask and carries on.
  Specs and plans go in `~/agent-drafts/<repo>/<branch>/`. Its finishing menu
  never runs: a branch always ends pushed, with a draft PR.
- **Design conversations, when you want one:** in T3, open a thread on the
  "Claude (attended)" instance and type `/superpowers:brainstorming` with the
  idea or an issue. Its questions arrive as T3's ask-for-input cards and wait
  until you answer; once you approve the plan, the run goes on to a draft PR
  without you. A child thread started from an attended thread inherits
  `AGENT_ATTENDED=1`; `AGENTS.md` tells it to work as unattended anyway.
- **Plugins:** Ponytail with its full ruleset always on, the Karpathy
  guidelines, agnix, the ty language server, and Trail of Bits' supply-chain
  auditor, property-based-testing, mutation-testing and
  spec-to-code-compliance. No pstack. No claude.ai connectors or synced
  plugins.
- **Skills copied in under their licences:** a subset of Matt Pocock's
  (grill-me, to-spec and the architecture ones), HumanLayer's research, plan
  and implement set (`rpi-`), GitHub's Actions hardening review and
  i-have-adhd. Four review agents from ECC (`ecc-`). The adversarial reviewer
  and four security packs from the Department of Internal Arguments, for
  [Routing](#routing)'s adversarial pass. See `LICENSES/`.
- **Downloaded at pinned commits,** because there is no licence to copy them
  under: the OpenSCAD skill with BOSL2 (outside `~/Documents`, which can hang
  T3 on a privacy prompt), and two of George Wang's skills (read-only log
  investigation, browser evaluation).
- **Command-line tools:** agnix and no-mistakes at pinned versions, Herdr, and
  Go. no-mistakes stays inert until you run `no-mistakes init` in a repo
  yourself.
- `~/.codex/AGENTS.md` picks one tool per job where they overlap, and says
  what none of them may do on their own. It wins over every plugin, skill and
  playbook.

**3D models:** the mini writes and renders them; Bambu Studio and the printer
stay with the laptop, so a finished model is a file you open there. The skill
reads which filaments are loaded from Bambu Studio's cache, which only the
laptop has; on the mini, tell it.

### Fonts on the mini

MonoLisa comes from 1Password (see the
[personal Macs guide](setup-macs.md#fonts)). To upgrade it on the mini, turn
1Password's CLI integration on for that apply, run it from a terminal at the
mini's own screen (Screen Sharing works, SSH doesn't), then turn the
integration off again. If the mini ever needs to refresh fonts with nobody at
it, the licence-friendly route is a private repo pulled as a chezmoi external.

### What the mini never holds

The personal age key on disk (a `personal-backup restore` reads it from
1Password and keeps it in memory), the app-settings blob, a key
that can log in to the servers, Ansible (`bash tests/run.sh` in a dotfiles
worktree puts it in that worktree's `ansible/.venv` to check the playbook's
syntax, and never runs it against a host), Docker Desktop, the Claude desktop
app, any Dropbox folder but `backups/repositories`, or an Anthropic API key. Its Claude
Code loads none of the account's claude.ai connectors or synced plugins.

**Never managed by this repo on the mini:** `~/.t3`, the Codex auth files,
`~/.hermes` (its `.env`, auth, skills and `SOUL.md` included), what's inside
`~/agent-drafts` (the folder itself is created) and `~/.config/t3-pstack`.

## Troubleshooting

**T3 Code**

- **A device says "Client not supported":** the app and the server are on
  different versions. `t3 update`, then `t3 service restart`, and update the
  apps.
- **The iPhone or iPad can't reach the mini:** in the app, Settings →
  Connections → Details shows the first failing part; on the mini,
  `t3 connect status`, and see [T3 Connect](#6-t3-connect) for its two known
  failures. No exit node or VPN on the mini; outbound TCP and UDP 7844 open.
- **Nothing answers after a restart:** nobody is logged in. Check automatic
  login and FileVault, then `t3 service status`; `t3 service install` repairs
  it.
- **`t3 service status` says restart-pending:** `t3 service restart`.
- **An agent can't read a folder:** the repo is outside `~/src`.
- **A Codex child thread stalls:** it's waiting for an approval nobody sees.
  Keep new threads on Auto, and name the child's provider and model in the
  delegation.
- **Claude threads fail with an auth error:** `claude auth login`, then
  `t3 service restart`.
- **An agent decides a question that should reach you:** the thread isn't
  attended. Check `AGENT_ATTENDED` (see [Providers](#providers)), and start a
  new thread after fixing it.
- **poteto-mode starts dozens of threads:** stop the parent and keep
  poteto-mode for big tasks.

**Hermes and Telegram**

- **Bree doesn't answer:** `hermes gateway status`, then
  `hermes gateway restart`; check `TELEGRAM_BOT_TOKEN` in `~/.hermes/.env` and
  read `hermes logs --follow`.
- **Bree replies "unauthorized":** check your ID with @userinfobot against
  `TELEGRAM_ALLOWED_USERS`.
- **The gateway doesn't come back after a restart, or a new tool isn't
  found:** `hermes gateway install` again. launchd keeps the PATH a service
  was installed with.
- **An approval timed out:** the command was denied, not run. Ask again.
- **Gmail or Calendar errors** (`NOT_AUTHENTICATED`, `REFRESH_FAILED`): the
  token expired or was revoked. Redo the sign-in, after the scope edit. For
  `Access Not Configured`, the API isn't enabled in the Cloud project.
- **A Claude Code or Codex login on the mini keeps expiring:** something
  borrowed it. `hermes auth list` should say external logins aren't adopted.
- **A cron job didn't arrive:** `hermes cron list`, then
  `hermes cron runs <name>`.
- **Anything else:** `hermes doctor`.

**macOS, Git and the repos**

- **Bree says the mini's storage needs a look:** the message names what is
  over its limit and any step that failed. `du -hd 1` on that folder shows
  what filled it, and `~/Library/Logs/storage-watch/storage-watch.log` what
  Colima's upkeep did ([The storage job](#the-storage-job)).
- **Screen Sharing is "not permitted":** turn it off and on in System
  Settings ([Remote Login and Screen Sharing](#remote-login-and-screen-sharing)).
- **Screen Sharing shows a tiny or black screen:** plug in the dummy HDMI
  plug.
- **The mini restarted itself for an update:** "Install macOS updates" came
  back on.
- **A push from the mini asks for 1Password:** the remote uses SSH. Check
  `git config --global --get-regexp url` for the HTTPS rewrite and
  `gh auth status`.
- **Commits show as Unverified on GitHub:** the signing key isn't registered
  (see [Bootstrap](#1-bootstrap)).
- **The snapshot job says `Operation not permitted`:** `/bin/bash` needs Full
  Disk Access ([The snapshot job's access](#the-snapshot-jobs-access)).
- **The freeze job says `Operation not permitted`:** the same grant, and if
  that is not enough, `/usr/bin/python3` too ([The freeze job](#the-freeze-job)).
- **An apply stops because `~/src` is still a link:** it points into Dropbox,
  where the repos used to be. Remove just the link with `unlink ~/src`, never
  what it points to, and apply again; the clone step makes the folder.

## Still to bring into this repo

Done by hand on the mini first, then to be brought in here:

- T3 Code's, Codex's, Hermes's and t3-pstack's installers as `run_once_`
  scripts for the mini: Hermes's with `--skip-setup` and
  `auth.adopt_external_logins` off before anything else, and t3-pstack's from a
  checkout of its tag used as a local marketplace (`--source`), the way
  `sp-gated` holds superpowers, so nothing comes from main.
- What t3-pstack's installer wrote: `extraKnownMarketplaces.t3-pstack` and
  `enabledPlugins` in `~/.claude/settings.json`, which come from
  `modify_settings.json`, so port the keys into that template (`chezmoi add`
  on it would replace the template with a copy of the mini's file); and its
  marketplace, plugin and hook-trust entries in `~/.codex/config.toml`, which
  chezmoi doesn't manage, so `chezmoi diff` never shows them.
- A `modify_` template for `~/.hermes/config.yaml` that merges only the keys
  set here: `approvals`, `auth.adopt_external_logins`,
  `agent.disabled_toolsets`, `streaming`, `display.platforms.telegram`,
  `platforms.telegram.extra`, `terminal.cwd`, and the Todoist and Monarch
  entries under `mcp_servers`.
- The `SOUL.md` section and the three personal skills for Hermes, as managed
  files, and the Google setup script's scope edit, or Hermes fixing its
  `--services` option.
- A mini-only script that re-runs `hermes gateway install` when the PATH setup
  changes, since launchd keeps the PATH a service was installed with.
- Confirm that `gh auth setup-git` on the mini wrote `/opt/homebrew/bin/gh` in
  the credential helper lines; if it wrote another path, `chezmoi diff` shows
  it and `home/dot_gitconfig.tmpl` follows.
- no-mistakes' global config (`~/.no-mistakes/config.yaml`): draft PRs, merge
  rather than rebase, no published intent or uploaded media, and a permission
  mode for Claude instead of skipping permissions. The keys are confirmed
  against the current docs but not yet against v1.84.0, so the file is written
  once the installed version accepts it.
- t3-pstack's thread count and spend in the first week of unattended runs.

Fixes owed in the code, from #3: Screen Sharing turned on in System Settings
rather than by the apply; the apply making `~/worktrees` and the cleanup job's
message naming Settings → Worktrees → Cleanup; and an RSA stand-in for the
device keys in CI.
