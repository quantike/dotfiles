# dotfiles

Ike's macOS dotfiles. fish + starship, managed with plain symlinks.

## New machine setup

1. Add your SSH key and the `github-quantike` host alias to `~/.ssh/config`:

```
Host github-quantike
    HostName github.com
    User git
    IdentityFile ~/.ssh/<your-key>
```

2. Clone:

```sh
git clone git@github-quantike:quantike/dotfiles.git ~/.dotfiles
```

3. Run the bootstrap:

```sh
bash ~/.dotfiles/bootstrap.sh
```

The script is idempotent; run it again any time. It:

- installs Homebrew if missing and appends its shellenv to `~/.zprofile` once
- symlinks `~/.gitconfig`, `~/.config/starship.toml`, and every config dir in
  `LINKS` in `bootstrap.sh` into place (backing up anything it replaces)
- installs everything in the Brewfile
- makes fish the default login shell (asks for your sudo password once)
- installs the Fisher plugins listed in `fish/fish_plugins`
- installs atuin and uv if they are missing

Two prompts: the sudo password, and the git identity (`work` or `personal`).
Preselect the identity for unattended runs:

```sh
DOTFILES_IDENTITY=work bash ~/.dotfiles/bootstrap.sh
```

Preview every action without changing anything:

```sh
DOTFILES_DRY_RUN=1 bash ~/.dotfiles/bootstrap.sh
```

macOS only: the script and configs assume Homebrew paths and macOS tooling.

## Manual installs (no brew cask)

- [Rex](https://www.superlogical.com/rex): terminal; config tracked in `rex/`
- atuin and uv are installed by the bootstrap script itself

## Neovim

`~/.config/nvim` is symlinked into this repo. The first `nvim` run bootstraps
lazy.nvim and installs plugins from `nvim/lua/plugins/`.

## Syncing changes back

After installing or removing tools, refresh the Brewfile and commit it:

```sh
sh scripts/brew-sync.sh
```

The pre-commit hook (see below) also re-dumps the Brewfile on every commit.

## Committing

Commits run through [prek](https://github.com/j178/prek), a fast
pre-commit reimplementation. Install it, then enable the hooks:

```sh
prek install
```
