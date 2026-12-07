#!/bin/bash
set -euo pipefail

echo "Setting up your Mac "

# Check for Oh My Zsh and install it if we don't have it
if [ ! -d "$HOME/.oh-my-zsh" ]; then
	echo "→ Installing Oh My Zsh…"
	/bin/sh -c "$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/HEAD/tools/install.sh)"
else
	echo "→ ~/.oh-my-zsh already exists, skipping Oh My Zsh install."
fi

# Check for Homebrew and install it if we don't have it
if ! command -v brew >/dev/null 2>&1; then
	echo "→ Installing Homebrew…"
	/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"

	# On Apple Silicon, brew typically ends up in /opt/homebrew/bin/brew
	# Make sure the shellenv is in ~/.zprofile so future shells load it.
	echo "eval \"\$($(brew --prefix)/bin/brew shellenv)\"" >>"$HOME/.zprofile"
	eval "$($(brew --prefix)/bin/brew shellenv)"
else
	echo "→ Homebrew already installed, skipping."
fi

# Determine where brew is installed, then export PATH so we can call brew
if [ -x "/opt/homebrew/bin/brew" ]; then
	BREW_BIN="/opt/homebrew/bin/brew"
elif [ -x "/usr/local/bin/brew" ]; then
	BREW_BIN="/usr/local/bin/brew"
else
	echo "‼️ Error: Homebrew binary not found after install."
	exit 1
fi

# Make sure future interactive shells load brew’s environment too
echo "→ Adding Homebrew to ~/.zprofile"
echo "eval \"\$($BREW_BIN shellenv)\"" >>"$HOME/.zprofile"

# Export into the current session so 'brew' works in the rest of this script
eval "$($BREW_BIN shellenv)"

echo "→ Homebrew is at: $BREW_BIN"
echo "→ Testing: $(which brew)"

# The repo remote uses an SSH host alias, so pushes need an ~/.ssh/config entry
if ! grep -q "Host github-quantike" "$HOME/.ssh/config" 2>/dev/null; then
	echo "⚠️  No 'github-quantike' host in ~/.ssh/config; git push will fail until you add:"
	echo '   Host github-quantike'
	echo '       HostName github.com'
	echo '       User git'
	echo '       IdentityFile ~/.ssh/<your-key>'
fi

# Symlink the git config into place and pick a per-machine identity.
# Preselect with DOTFILES_IDENTITY=work|personal for unattended runs.
DOTFILES_GIT="$HOME/.dotfiles/.gitconfig"
TARGET_GIT="$HOME/.gitconfig"

if [ -e "$TARGET_GIT" ] && [ ! -L "$TARGET_GIT" ]; then
	echo "→ Backing up existing ~/.gitconfig to ~/.gitconfig.backup"
	mv "$TARGET_GIT" "$HOME/.gitconfig.backup"
fi

echo "→ Creating symlink: $TARGET_GIT → $DOTFILES_GIT"
ln -fs "$DOTFILES_GIT" "$TARGET_GIT"

IDENTITY="${DOTFILES_IDENTITY:-}"
if [ -z "$IDENTITY" ]; then
	read -r -p "→ Which git identity for this machine? [work/personal] " IDENTITY
fi
case "$IDENTITY" in
work | personal) ;;
*)
	echo "‼️ Identity must be 'work' or 'personal' (got: $IDENTITY)."
	exit 1
	;;
esac

IDENTITY_TARGET="$HOME/.gitconfig.identity"
if [ -e "$IDENTITY_TARGET" ] && [ ! -L "$IDENTITY_TARGET" ]; then
	echo "→ Backing up existing ~/.gitconfig.identity to ~/.gitconfig.identity.backup"
	mv "$IDENTITY_TARGET" "$HOME/.gitconfig.identity.backup"
fi

echo "→ Creating symlink: $IDENTITY_TARGET → gitconfig-$IDENTITY"
ln -fs "$HOME/.dotfiles/gitconfig-$IDENTITY" "$IDENTITY_TARGET"

# Symlink the .zshrc to the .dotfiles
DOTFILES_ZSH="$HOME/.dotfiles/.zshrc"
TARGET_ZSH="$HOME/.zshrc"

if [ -e "$TARGET_ZSH" ] && [ ! -L "$TARGET_ZSH" ]; then
	echo "→ Backing up existing ~/.zshrc to ~/.zshrc.backup"
	mv "$TARGET_ZSH" "$HOME/.zshrc.backup"
fi

echo "→ Creating symlink: $TARGET_ZSH → $DOTFILES_ZSH"
ln -fs "$DOTFILES_ZSH" "$TARGET_ZSH"

# Symlink the tmux config to the .dotfiles
DOTFILES_TMUX="$HOME/.dotfiles/tmux.conf"
TARGET_TMUX="$HOME/.tmux.conf"

if [ -e "$TARGET_TMUX" ] && [ ! -L "$TARGET_TMUX" ]; then
	echo "→ Backing up existing ~/.tmux.conf to ~/.tmux.conf.backup"
	mv "$TARGET_TMUX" "$HOME/.tmux.conf.backup"
fi

echo "→ Creating symlink: $TARGET_TMUX → $DOTFILES_TMUX"
ln -fs "$DOTFILES_TMUX" "$TARGET_TMUX"

# Symlink the starship prompt config
DOTFILES_STARSHIP="$HOME/.dotfiles/starship.toml"
TARGET_STARSHIP="$HOME/.config/starship.toml"

mkdir -p "$HOME/.config"

if [ -e "$TARGET_STARSHIP" ] && [ ! -L "$TARGET_STARSHIP" ]; then
	echo "→ Backing up existing ~/.config/starship.toml to ~/.config/starship.toml.backup"
	mv "$TARGET_STARSHIP" "$TARGET_STARSHIP.backup"
fi

echo "→ Creating symlink: $TARGET_STARSHIP → $DOTFILES_STARSHIP"
ln -fs "$DOTFILES_STARSHIP" "$TARGET_STARSHIP"

# Symlink ZSH custom files into $ZSH_CUSTOM
ZSH_CUSTOM="${ZSH_CUSTOM:-$HOME/.oh-my-zsh/custom}"
for f in "$HOME/.dotfiles/zsh/"*.zsh; do
	target="$ZSH_CUSTOM/$(basename "$f")"
	echo "→ Creating symlink: $target → $f"
	ln -fs "$f" "$target"
done

# Symlink every tracked app config dir into ~/.config
CONFIG_DIRS=(atuin bottom direnv fish ghostty htop k9s neofetch nvim thefuck opencode)
mkdir -p "$HOME/.config"
for dir in "${CONFIG_DIRS[@]}"; do
	source="$HOME/.dotfiles/$dir"
	target="$HOME/.config/$dir"
	if [ ! -d "$source" ]; then
		echo "⚠️  Missing $source, skipping."
		continue
	fi
	if [ -e "$target" ] && [ ! -L "$target" ]; then
		echo "→ Backing up existing ~/.config/$dir to ~/.config/$dir.backup"
		mv "$target" "$target.backup"
	fi
	echo "→ Creating symlink: $target → $source"
	ln -fsn "$source" "$target"
done

# Update Homebrew recipes
echo "→ Updating Homebrew…"
brew update

# Install all our dependencies with bundle (See Brewfile)
BREWFILE="$(cd "$(dirname "$0")" && pwd)/Brewfile"
if [ -f "$BREWFILE" ]; then
	echo "→ Running Brewfile: $BREWFILE"
	brew bundle --file "$BREWFILE"
else
	echo "⚠️  Warning: No Brewfile found at $BREWFILE. Skipping brew bundle."
fi

# Make fish the default login shell
FISH_BIN="$("$BREW_BIN" --prefix)/bin/fish"
if [ ! -x "$FISH_BIN" ]; then
	echo "‼️ Error: fish not found at $FISH_BIN."
	exit 1
fi

if ! grep -qxF "$FISH_BIN" /etc/shells; then
	echo "→ Adding $FISH_BIN to /etc/shells (may ask for your password)"
	echo "$FISH_BIN" | sudo tee -a /etc/shells >/dev/null
fi

if [ "$SHELL" != "$FISH_BIN" ]; then
	echo "→ Setting fish as the default login shell"
	chsh -s "$FISH_BIN"
fi

# Fisher (fish plugin manager) and omz-style git aliases
if ! "$FISH_BIN" -c "functions -q fisher" 2>/dev/null; then
	echo "→ Installing Fisher (fish plugin manager)…"
	curl -sL https://raw.githubusercontent.com/jorgebucaran/fisher/main/functions/fisher.fish | "$FISH_BIN"
fi
"$FISH_BIN" -c "fisher install jorgebucaran/fisher jhillyerd/plugin-git"

# Create a projects directories
echo "→ Ensuring ~/Developer exists…"
mkdir -p "$HOME/Developer"

# Install some of the manual things here
#
# Atuin
if ! command -v atuin >/dev/null 2>&1; then
	echo "→ Installing Atuin (ZSH history replacement)…"
	curl --proto '=https' --tlsv1.2 -LsSf https://setup.atuin.sh | sh
else
	echo "→ Atuin already installed, skipping."
fi

# uv
if ! command -v uv >/dev/null 2>&1; then
	echo "→ Installing uv (https://astral.sh/uv)…"
	curl -LsSf https://astral.sh/uv/install.sh | sh
else
	echo "→ uv already installed, skipping."
fi

# Run this last: hand the session over to fish so the new prompt loads
echo "→ Launching fish"
exec "$FISH_BIN"

echo "✅  Bootstrap complete!"
