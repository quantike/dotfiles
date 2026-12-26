#!/bin/bash
# Bootstrap a new macOS machine from this dotfiles repo.
# Idempotent: safe to run any number of times. macOS only.
#
#   bash bootstrap.sh
#   DOTFILES_IDENTITY=work bash bootstrap.sh   # preselect git identity
#   DOTFILES_DRY_RUN=1 bash bootstrap.sh       # print actions, change nothing
set -euo pipefail

DOTFILES_DIR="$(cd "$(dirname "$0")" && pwd)"
DRY_RUN="${DOTFILES_DRY_RUN:-}"

echo "Setting up your Mac from $DOTFILES_DIR"

step() { echo; echo "==> $1"; }

# Run a command, or just print it during a dry run.
run() {
	if [ -n "$DRY_RUN" ]; then
		echo "    [dry-run] $*"
	else
		"$@"
	fi
}

# Symlink target -> source, backing up anything real that is in the way.
link() {
	local source="$1" target="$2"
	if [ ! -e "$source" ]; then
		echo "    [WARN] missing $source, skipping"
		return
	fi
	if [ "$(readlink "$target" 2>/dev/null)" = "$source" ]; then
		echo "    ok: $target"
		return
	fi
	mkdir -p "$(dirname "$target")"
	if [ -e "$target" ] && [ ! -L "$target" ]; then
		echo "    backing up: $target -> $target.backup"
		run mv "$target" "$target.backup"
	fi
	echo "    link: $target -> $source"
	run ln -fsn "$source" "$target"
}

# Homebrew
step "Homebrew"
if ! command -v brew >/dev/null 2>&1; then
	if [ -n "$DRY_RUN" ]; then
		echo "    [dry-run] Homebrew is not installed; the real run installs it, then"
		echo "    [dry-run] continues with Brewfile, fish, Fisher, atuin, and uv setup"
		echo "Dry run complete; no changes were made."
		exit 0
	fi
	echo "    installing Homebrew…"
	/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
fi

BREW_BIN="$(command -v brew || true)"
if [ -z "$BREW_BIN" ]; then
	for candidate in /opt/homebrew/bin/brew /usr/local/bin/brew; do
		if [ -x "$candidate" ]; then
			BREW_BIN="$candidate"
			break
		fi
	done
fi
if [ -z "$BREW_BIN" ]; then
	echo "[ERROR] Homebrew not found after install." >&2
	exit 1
fi
eval "$("$BREW_BIN" shellenv)"

# fish sources brew shellenv in config.fish; this line covers other shells.
ZPROFILE="$HOME/.zprofile"
if ! grep -q "brew shellenv" "$ZPROFILE" 2>/dev/null; then
	echo "    adding brew shellenv to $ZPROFILE"
	echo "eval \"\$(\"$BREW_BIN\" shellenv)\"" | run tee -a "$ZPROFILE" >/dev/null
fi

# Symlinks: everything this repo manages, in one list of target:source pairs.
step "Linking configs"
LINKS=(
	"$HOME/.gitconfig:.gitconfig"
	"$HOME/.cargo/config.toml:cargo/config.toml"
	"$HOME/.config/starship.toml:starship.toml"
	"$HOME/.config/atuin:atuin"
	"$HOME/.config/bottom:bottom"
	"$HOME/.config/direnv:direnv"
	"$HOME/.config/fastfetch:fastfetch"
	"$HOME/.config/fish:fish"
	"$HOME/.config/ghostty:ghostty"
	"$HOME/.config/htop:htop"
	"$HOME/.config/k9s:k9s"
	"$HOME/.config/nvim:nvim"
	"$HOME/.config/rex:rex"
	"$HOME/.config/opencode:opencode"
)
for entry in "${LINKS[@]}"; do
	link "$DOTFILES_DIR/${entry##*:}" "${entry%%:*}"
done

if ! grep -q "Host github-quantike" "$HOME/.ssh/config" 2>/dev/null; then
	echo "[WARN] No 'github-quantike' host in ~/.ssh/config; git push will fail until you add it (see README)."
fi

# Git identity
step "Git identity"
case "${DOTFILES_IDENTITY:-}" in
	work | personal) IDENTITY="$DOTFILES_IDENTITY" ;;
	*)
		if ! read -r -p "    Which git identity for this machine? [work/personal] " IDENTITY; then
			echo "[ERROR] No identity entered; rerun with DOTFILES_IDENTITY=work or personal." >&2
			exit 1
		fi
		;;
esac
case "$IDENTITY" in
	work | personal) ;;
	*)
		echo "[ERROR] Identity must be 'work' or 'personal' (got: ${IDENTITY:-empty})." >&2
		exit 1
		;;
esac
IDENTITY_TARGET="$HOME/.gitconfig.identity"
link "$DOTFILES_DIR/gitconfig-$IDENTITY" "$IDENTITY_TARGET"

# Dependencies
step "Brewfile"
run "$BREW_BIN" bundle --file "$DOTFILES_DIR/Brewfile"

# fish as the default login shell
step "fish shell"
FISH_BIN="$("$BREW_BIN" --prefix)/bin/fish"
if [ ! -x "$FISH_BIN" ]; then
	if [ -n "$DRY_RUN" ]; then
		echo "    [dry-run] fish is not installed yet; the Brewfile step would install"
		echo "    [dry-run] it, then /etc/shells, chsh, and Fisher setup would run"
	else
		echo "[ERROR] fish not found at $FISH_BIN; did the Brewfile install run?" >&2
		exit 1
	fi
fi

if [ -x "$FISH_BIN" ]; then
	if ! grep -qxF "$FISH_BIN" /etc/shells; then
		echo "    adding $FISH_BIN to /etc/shells (sudo may ask for your password)"
		echo "$FISH_BIN" | run sudo tee -a /etc/shells >/dev/null
	fi

	if [ "${SHELL:-}" != "$FISH_BIN" ]; then
		echo "    setting fish as the default login shell (asks for your password)"
		run chsh -s "$FISH_BIN"
	fi

	# Fisher plugins
	step "Fisher plugins"
	if ! "$FISH_BIN" -c "functions -q fisher" 2>/dev/null; then
		echo "    installing Fisher…"
		curl -sfL https://raw.githubusercontent.com/jorgebucaran/fisher/main/functions/fisher.fish | run "$FISH_BIN"
	fi
	run "$FISH_BIN" -c "fisher install jorgebucaran/fisher jhillyerd/plugin-git"
fi

# Manual installers that do not come from brew
step "Atuin (shell history)"
if ! command -v atuin >/dev/null 2>&1; then
	run sh -c 'curl --proto "=https" --tlsv1.2 -LsSf https://setup.atuin.sh | sh'
else
	echo "    already installed"
fi

step "uv (python tooling)"
if ! command -v uv >/dev/null 2>&1; then
	run sh -c 'curl -LsSf https://astral.sh/uv/install.sh | sh'
else
	echo "    already installed"
fi

# Hand the session over to fish
step "Done"
if [ -n "$DRY_RUN" ]; then
	echo "Dry run complete; no changes were made."
	exit 0
fi
echo "Launching fish…"
exec "$FISH_BIN"
