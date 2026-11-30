typeset -U path PATH
path=($^path(:A))
# Load ZSH Auto Complete Plugin
#source /usr/share/zsh/plugins/zsh-autocomplete/zsh-autocomplete.plugin.zsh
#zstyle ':autocomplete:*' min-input 1
#zstyle ':autocomplete:*' delay 0.05
# Enable Powerlevel10k instant prompt. Should stay close to the top of ~/.zshrc.
# Initialization code that may require console input (password prompts, [y/n]
# confirmations, etc.) must go above this block; everything else may go below.
if [[ -r "${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-${(%):-%n}.zsh" ]]; then
  source "${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-${(%):-%n}.zsh"
fi

# If you come from bash you might have to change your $PATH.
# export PATH=$HOME/bin:$HOME/.local/bin:/usr/local/bin:$PATH

# Path to your Oh My Zsh installation.
export ZSH="$HOME/.oh-my-zsh"

# Set name of the theme to load --- if set to "random", it will
# load a random theme each time Oh My Zsh is loaded, in which case,
# to know which specific one was loaded, run: echo $RANDOM_THEME
# See https://github.com/ohmyzsh/ohmyzsh/wiki/Themes
# Check if the shell running inside an IDE terminal
if [[ "$TERM_PROGRAM" == "vscode" ]] || \
   [[ "$TERM_PROGRAM" == "zed" ]] || \
   [[ "$TERMINAL_EMULATOR" == "JetBrains-JediTerm" ]] || \
   [[ -n "$INTELLIJ_ENVIRONMENT_READER" ]] || \
   [[ "$TERM" == "xterm-256color-italic" ]] || \
   [[ -n "$ANTIGRAVITY" ]]; then
  
  # Load Robby Russell inside IDE terminals
  ZSH_THEME="robbyrussell"

else
  # Default to Powerlevel10k in normal standalone terminals
  #ZSH_THEME="powerlevel10k/powerlevel10k"
  ZSH_THEME="robbyrussell"
  #POWERLEVEL9K_INSTANT_PROMPT=off
fi

# Set list of themes to pick from when loading at random
# Setting this variable when ZSH_THEME=random will cause zsh to load
# a theme from this variable instead of looking in $ZSH/themes/
# If set to an empty array, this variable will have no effect.
# ZSH_THEME_RANDOM_CANDIDATES=( "robbyrussell" "agnoster" )

# Uncomment the following line to use case-sensitive completion.
# CASE_SENSITIVE="true"

# Uncomment the following line to use hyphen-insensitive completion.
# Case-sensitive completion must be off. _ and - will be interchangeable.
# HYPHEN_INSENSITIVE="true"

# Uncomment one of the following lines to change the auto-update behavior
# zstyle ':omz:update' mode disabled  # disable automatic updates
# zstyle ':omz:update' mode auto      # update automatically without asking
# zstyle ':omz:update' mode reminder  # just remind me to update when it's time

# Uncomment the following line to change how often to auto-update (in days).
# zstyle ':omz:update' frequency 13

# Uncomment the following line if pasting URLs and other text is messed up.
# DISABLE_MAGIC_FUNCTIONS="true"

# Uncomment the following line to disable colors in ls.
# DISABLE_LS_COLORS="true"

# Uncomment the following line to disable auto-setting terminal title.
# DISABLE_AUTO_TITLE="true"

# Uncomment the following line to enable command auto-correction.
# ENABLE_CORRECTION="true"

# Uncomment the following line to display red dots whilst waiting for completion.
# You can also set it to another string to have that shown instead of the default red dots.
# e.g. COMPLETION_WAITING_DOTS="%F{yellow}waiting...%f"
# Caution: this setting can cause issues with multiline prompts in zsh < 5.7.1 (see #5765)
# COMPLETION_WAITING_DOTS="true"

# Uncomment the following line if you want to disable marking untracked files
# under VCS as dirty. This makes repository status check for large repositories
# much, much faster.
# DISABLE_UNTRACKED_FILES_DIRTY="true"

# Uncomment the following line if you want to change the command execution time
# stamp shown in the history command output.
# You can set one of the optional three formats:
# "mm/dd/yyyy"|"dd.mm.yyyy"|"yyyy-mm-dd"
# or set a custom format using the strftime function format specifications,
# see 'man strftime' for details.
# HIST_STAMPS="mm/dd/yyyy"

# Would you like to use another custom folder than $ZSH/custom?
# ZSH_CUSTOM=/path/to/new-custom-folder

# Which plugins would you like to load?
# Standard plugins can be found in $ZSH/plugins/
# Custom plugins may be added to $ZSH_CUSTOM/plugins/
# Example format: plugins=(rails git textmate ruby lighthouse)
# Add wisely, as too many plugins slow down shell startup.
plugins=(
  sudo
  extract
  z
  copypath
  copyfile
  colored-man-pages
  command-not-found
  archlinux
  ssh
  themes
  golang

  # Frontend & JS/TS Ecosystem (React, Next.js, Express, NestJS)
  node
  npm
  nestjs
  nvm

  # Java & Spring Boot Ecosystem
  mvn
  gradle
  spring

  # PHP & Laravel Ecosystem
  laravel
  composer

  # Python & FastAPI Ecosystem
  pip
  python

  # Infrastructure, Containerization & Cloud (Docker, Compose, AWS)
  docker
  docker-compose
  aws

  # Database & Caching (Redis)
  redis-cli
  postgres

  # external plugins
  fzf-tab
  zsh-autosuggestions
  zsh-syntax-highlighting
)

# Load Oh My Zsh
source $ZSH/oh-my-zsh.sh

# User configuration

# export MANPATH="/usr/local/man:$MANPATH"

# You may need to manually set your language environment
# export LANG=en_US.UTF-8

# Preferred editor for local and remote sessions
# if [[ -n $SSH_CONNECTION ]]; then
#   export EDITOR='vim'
# else
#   export EDITOR='nvim'
# fi

# Compilation flags
# export ARCHFLAGS="-arch $(uname -m)"

# Set personal aliases, overriding those provided by Oh My Zsh libs,
# plugins, and themes. Aliases can be placed here, though Oh My Zsh
# users are encouraged to define aliases within a top-level file in
# the $ZSH_CUSTOM folder, with .zsh extension. Examples:
# - $ZSH_CUSTOM/aliases.zsh
# - $ZSH_CUSTOM/macos.zsh
# For a full list of active aliases, run `alias`.
#
# Example aliases
# alias zshconfig="mate ~/.zshrc"
# alias ohmyzsh="mate ~/.oh-my-zsh"

# ============================================================
# PATH
# ============================================================

export PATH="$HOME/.local/bin:$HOME/.config/composer/vendor/bin:$PATH"

# ============================================================
# HISTORY
# ============================================================

HISTFILE="$HOME/.zsh_history"
HISTSIZE=100000
SAVEHIST=100000

setopt APPEND_HISTORY
setopt INC_APPEND_HISTORY
setopt SHARE_HISTORY
setopt HIST_IGNORE_ALL_DUPS
setopt HIST_IGNORE_SPACE
setopt HIST_REDUCE_BLANKS

# ============================================================
# FZF
# ============================================================

source ~/.config/fzf/fzf.zsh

export FZF_DEFAULT_COMMAND='fd --type f --hidden --follow --exclude .git'

export FZF_CTRL_T_COMMAND="$FZF_DEFAULT_COMMAND"

export FZF_ALT_C_COMMAND='fd --type d --hidden --follow --exclude .git --exclude node_modules --exclude .nvm --exclude .npm --exclude .cargo --exclude .yarn --exclude .docker --exclude .agents --exclude .claude --exclude .antigravity --exclude .oh-my-zsh --exclude pnpm --exclude .zed --exclude .antigravity-ide --exclude JetBrains --exclude .copilot --exclude .gemini --exclude .java --exclude .bun --exclude go --exclude .local --exclude .cache --exclude .config --exclude .m2'

export FZF_DEFAULT_OPTS='
--height=70%
--layout=reverse
--border=rounded
--info=inline-right
--cycle
--preview-window=right:60%
--bind=ctrl-u:preview-page-up
--bind=ctrl-d:preview-page-down
'

export FZF_CTRL_T_OPTS='
--preview "
if [[ -f {} ]]; then
    bat --style=numbers --color=always {}
elif [[ -d {} ]]; then
    eza --icons --tree --level=2 {}
fi
"
'

export FZF_ALT_C_OPTS='
--preview "eza --icons --tree --level=2 {}"
'

export FZF_CTRL_R_OPTS='
--layout=reverse
--height=70%
--border
'

# ============================================================
# FZF TAB
# ============================================================

zstyle ':completion:*' menu no
zstyle ':fzf-tab:*' fzf-command fzf
zstyle ':fzf-tab:*' switch-group '<' '>'

zstyle ':fzf-tab:complete:cd:*' \
    fzf-preview 'eza --icons --tree --level=2 $realpath'

zstyle ':fzf-tab:complete:*:*' fzf-preview '
if [[ -f $realpath ]]; then
    bat --style=numbers --color=always $realpath
elif [[ -d $realpath ]]; then
    eza --icons --tree --level=2 $realpath
fi
'

# ============================================================
# ZOXIDE
# ============================================================

eval "$(zoxide init zsh)"

# ============================================================
# ATUIN
# ============================================================

eval "$(atuin init zsh)"

# ============================================================
# ALIASES
# ============================================================

alias c='clear'

alias ls='eza --icons'
alias ll='eza -lah --icons --git'
alias la='eza -a --icons'
alias lt='eza --tree --level=2 --icons'


alias ..='cd ..'
alias ...='cd ../..'
alias ....='cd ../../..'

alias mkdir='mkdir -pv'

alias v='nvim'

alias y='yazi'

alias gs='git status'
alias ga='git add'
alias gc='git commit'
alias gp='git push'
alias gl='git log --oneline --graph --decorate'

alias reload='source ~/.zshrc'

# Load Powerlevel10k configuration
[[ ! -f ~/.p10k.zsh ]] || source ~/.p10k.zsh

# NVM Configuration
export NVM_DIR="$HOME/.nvm"
[ -s "/usr/share/nvm/init-nvm.sh" ] && source "/usr/share/nvm/init-nvm.sh"
export EDITOR=nvim


# opencode
export PATH=/home/md-asharaf/.opencode/bin:$PATH
[ -f "$HOME/.zshenv-secrets" ] && source "$HOME/.zshenv-secrets"


alias portainer='docker compose -f ~/docker/portainer/docker-compose.yml'
alias portainer='docker compose -f ~/docker/portainer/docker-compose.yml'
export CLAUDE_CODE_SUBAGENT_MODEL=sonnet



# Added by Antigravity CLI installer
export PATH="/home/md-asharaf/.local/bin:$PATH"
