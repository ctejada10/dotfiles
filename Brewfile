# One Brewfile for both Macs. brew bundle reads it as Ruby, so each role's
# block installs only on that role. Homebrew passes through only HOMEBREW_*
# variables, so the role arrives as HOMEBREW_TILDE_ROLE, which chezmoi's
# install script and the shell both set. With no role the file refuses to
# load rather than install everything.
#
# Nothing here is ever uninstalled automatically: leaving an entry out only
# stops new machines from getting it.

role = ENV.fetch("HOMEBREW_TILDE_ROLE")

# Both Macs ####################################################################

brew "age"
brew "bat"
brew "chezmoi"
brew "coreutils"
brew "eza"
brew "fzf"
brew "gh"
brew "git"
brew "git-lfs"
brew "jq"
brew "mas"
brew "node"
# This Mac's metrics for Prometheus, run by its LaunchAgent on loopback.
brew "node_exporter"
# rustc and cargo; `cargo install` puts its tools in ~/.cargo/bin, which
# path.zsh adds.
brew "rust"
brew "sops"
brew "tmux"
brew "uv"
brew "zoxide"

cask "1password"
cask "1password-cli"
cask "dropbox"
cask "ghostty"
cask "font-libron"
cask "obsidian"
cask "tailscale-app"

# The laptop ###################################################################

if role == "laptop"
  tap "carlocab/personal"
  tap "thedavidweng/tap"

  brew "btop"
  brew "bun"
  brew "ente-cli"
  brew "exiftool"
  brew "ffmpeg"
  brew "grep"
  brew "imagemagick"
  brew "mole"
  # The playbook's check of what each server answers on.
  brew "nmap"
  brew "p7zip"
  brew "pandoc"
  brew "poppler"
  # ai-job-search needs Python 3.10 or later, and macOS's own python3 is 3.9.
  # arnor's meeting signal runs on this one by path (run_after_67).
  brew "python@3.14"
  brew "rclone"
  brew "rmlint"
  brew "rsync"
  # RAR archives; Homebrew's own unrar is gone.
  brew "carlocab/personal/unrar", trusted: true

  cask "adguard"
  cask "adobe-creative-cloud"
  cask "airbuddy"
  cask "alt-tab"
  # Amethyst is the fork, ctejada10/Amethyst, which run_after_25-amethyst.sh
  # installs at the release pins.yaml names. The cask would replace it.
  cask "backblaze"
  cask "bambu-studio"
  cask "beeper"
  cask "claude"
  cask "cleanshot"
  cask "codex"
  cask "devonthink"
  cask "ente-auth"
  cask "fantastical"
  cask "freedom"
  cask "hazel"
  cask "iina"
  cask "latest"
  cask "mactex-no-gui"
  cask "mimestream"
  # Orion is tried in Zen's place in the Dock; Zen stays installed.
  cask "orion"
  cask "raycast"
  # Rectangle Pro is out while Amethyst is tried; both claim ⌥⌃.
  # cask "rectangle-pro"
  cask "replacicon"
  cask "slack"
  cask "soundsource"
  cask "t3-code"
  cask "thedavidweng/tap/monarchmoney-cli", trusted: true
  cask "todoist-app"
  cask "visual-studio-code"
  cask "zen"
  cask "zoom"

  cask "font-fira-code"
  cask "font-fira-code-nerd-font"
  cask "font-hack-nerd-font"
  cask "font-iosevka"
  cask "font-jetbrains-mono"
  cask "font-junction"
  cask "font-latin-modern"
  cask "font-open-sans"
  cask "font-raleway"
  cask "font-roboto"
  cask "font-source-code-pro"
  cask "font-source-code-pro-for-powerline"

  # Paid apps have to be bought in the App Store first; mas can't buy them.
  # Signed out of the App Store, mas opens the sign-in sheet and waits on it
  # for good, so the setup script leaves these out (HOMEBREW_TILDE_MAS=0)
  # until the App Store is signed in. `brew bundle` by hand includes them.
  unless ENV["HOMEBREW_TILDE_MAS"] == "0"
    mas "1Password for Safari", id: 1569813296
    mas "Actions", id: 1586435171
    mas "CardPointers", id: 1472875808
    mas "DaisyDisk", id: 411643860
    mas "Data Jar", id: 1453273600
    mas "Flighty", id: 1358823008
    mas "Foodnoms", id: 1479461686
    mas "GoodLinks", id: 1474335294
    mas "Infuse", id: 1136220934
    mas "MM-Tweaks for Monarch Money", id: 6753774259
    mas "No Youtube Shorts", id: 6502996298
    mas "Numbers", id: 361304891
    mas "OverPicture", id: 1188020834
    mas "Pages", id: 361309726
    mas "Parcel", id: 375589283
    mas "Play", id: 1596506190
    mas "Raycast Companion", id: 6738274497
    mas "Reeder", id: 6475002485
    mas "Refined GitHub", id: 1519867270
    mas "Shortery", id: 1594183810
    mas "Sink It", id: 6449873635
    mas "Sleeve", id: 1606145041
    mas "SponsorBlock", id: 1573461917
    mas "Timery", id: 1425368544
    mas "Userscripts", id: 1463298887
  end

  # iPhone and iPad apps the laptop runs, which mas can't install: get them
  # from the App Store's "iPhone & iPad Apps" by hand.
  #   CARROT Weather
  #   Sequel

  vscode "aaron-bond.better-comments"
  vscode "anthropic.claude-code"
  vscode "antyos.openscad"
  vscode "blinkshellinc.blink-fs"
  vscode "chouzz.vscode-better-align"
  vscode "eamodio.gitlens"
  vscode "esbenp.prettier-vscode"
  vscode "james-yu.latex-workshop"
  vscode "ms-python.debugpy"
  vscode "ms-python.isort"
  vscode "ms-python.python"
  vscode "ms-python.vscode-pylance"
  vscode "ms-python.vscode-python-envs"
  vscode "ms-toolsai.jupyter-renderers"
  vscode "ms-vscode-remote.remote-ssh"
  vscode "ms-vscode-remote.remote-ssh-edit"
  vscode "ms-vscode.remote-explorer"
  vscode "streetsidesoftware.code-spell-checker"
  vscode "supperchong.pretty-json"
  vscode "teabyii.ayu"
  vscode "vscodevim.vim"
  vscode "yzhang.markdown-all-in-one"
end

# The agent mini ###############################################################
#
# Where all development happens. No Docker Desktop and no Claude desktop app:
# it holds as little as the agents need. Its Dropbox syncs only the backups
# folder, for the repos' snapshots (Selective Sync, set by hand).

if role == "agent-mini"
  tap "hudochenkov/sshpass"

  # Containers run in Colima's Linux VM; the docker CLI finds Compose and
  # Buildx through the links in ~/.docker/cli-plugins.
  brew "colima"
  brew "docker"
  brew "docker-buildx"
  brew "docker-compose"
  brew "git-flow"
  # This repo's pre-commit hook and tests. It is edited here, like every
  # other repo; the laptop only pulls.
  brew "gitleaks"
  brew "go"
  brew "herdr"
  brew "shellcheck"
  # Húrin's SSH helpers call it.
  brew "hudochenkov/sshpass/sshpass", trusted: true

  cask "openscad@snapshot"
end

# mac-freeze begin laptop: installed on this Mac and not listed above for this role; the job rewrites everything down to the end marker
# mac-freeze end laptop

# mac-freeze begin agent-mini: installed on this Mac and not listed above for this role; the job rewrites everything down to the end marker
if role == "agent-mini"
  tap "thedavidweng/tap", trusted: { casks: ["monarchmoney-cli"] }
  brew "ffmpeg"
  brew "p7zip"
  brew "rsync"
  cask "hazel"
  unless ENV["HOMEBREW_TILDE_MAS"] == "0"
    mas "CardPointers", id: 1472875808
    mas "DaisyDisk", id: 411643860
    mas "Foodnoms", id: 1479461686
    mas "GarageBand", id: 682658836
    mas "iMovie", id: 408981434
    mas "Keynote", id: 361285480
    mas "Numbers", id: 361304891
    mas "Pages", id: 361309726
  end
end
# mac-freeze end agent-mini
