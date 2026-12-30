# Main fish configuration
# Symlinked into ~/.config/fish by bootstrap.sh

# Homebrew (login shells; terminals start login shells by default)
# Absolute paths: a fresh login tty starts with the bare system PATH, so the
# brew command itself is not resolvable yet.
if status is-login
    if test -x /opt/homebrew/bin/brew
        /opt/homebrew/bin/brew shellenv | source
    else if test -x /usr/local/bin/brew
        /usr/local/bin/brew shellenv | source
    end
end

# Environment
set -gx EDITOR nvim
set -gx BUN_INSTALL "$HOME/.bun"
set -gx OPENCODE_ENABLE_EXA 1
set -gx OPENCODE_EXPERIMENTAL_LSP_TOOL true

function __aws_personal_refresh --on-variable PWD
    if test "$PWD" = "$HOME/Developer/Personal"; or string match -q -- "$HOME/Developer/Personal/*" "$PWD"
        if test "$AWS_CONFIG_FILE" != "$HOME/.aws/config.personal"
            set -gx AWS_PROFILE personal
            set -gx AWS_CONFIG_FILE "$HOME/.aws/config.personal"
        end
    else if test "$AWS_CONFIG_FILE" = "$HOME/.aws/config.personal"
        set -gx AWS_PROFILE dev
        set -gx ENV_NAME dev
        set -e AWS_CONFIG_FILE
    else if test -z "$AWS_PROFILE"
        set -gx AWS_PROFILE dev
        set -gx ENV_NAME dev
    end
end

__aws_personal_refresh

# fzf colors (Gruvbox, matching Ghostty)
set -gx FZF_DEFAULT_OPTS '
  --color fg:#ebdbb2,bg:#282828,hl:#fabd2f,fg+:#ebdbb2,bg+:#3c3836,hl+:#fabd2f
  --color info:#83a598,prompt:#bdae93,spinner:#fabd2f,pointer:#83a598,marker:#fe8019,header:#665c54
'

# PATH entries
fish_add_path "$HOME/.local/bin" "$HOME/.cargo/bin" "$BUN_INSTALL/bin"
fish_add_path "/opt/homebrew/opt/postgresql@16/bin"
fish_add_path "$HOME/.duckdb/cli/latest"
fish_add_path "$HOME/.perfect/bin"
fish_add_path "$HOME/.blood/bin"

if status is-interactive
    # fzf key bindings: Ctrl-R history, Ctrl-T files, Alt-C directories
    fzf --fish | source

    # direnv
    direnv hook fish | source

    # zoxide
    zoxide init fish | source

    # atuin shell history
    atuin init fish | source

    # thefuck (TF_SHELL avoids the slow process-tree detection)
    set -gx TF_SHELL fish
    thefuck --alias | source

    # uv completions
    uv generate-shell-completion fish | source
    uvx --generate-shell-completion fish | source

    # Starship prompt
    starship init fish | source

    # Aliases carried over from zsh
    alias hgrep 'history | grep'
    alias reload 'source ~/.config/fish/config.fish'
    alias dot 'cd ~/.dotfiles'
    alias dev 'cd ~/Developer'
    alias oc 'opencode'
    alias tf 'terraform'
    alias vim 'nvim'
    alias activate 'source .venv/bin/activate.fish'
end

# Added by OrbStack: command-line tools and integration
# This won't be added again if you remove it.
source ~/.orbstack/shell/init2.fish 2>/dev/null || :
