#!/usr/bin/env bash

# Exit immediately if a command exits with a non-zero status
set -e

# Setup colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[0;33m'
BLUE='\033[0;34m'
MAGENTA='\033[0;35m'
CYAN='\033[0;36m'
RESET='\033[0m'

# Get directory where this script is located
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

DRY_RUN=false
CLEAN=false
FORCE=false

# Print usage
usage() {
    echo -e "Usage: $0 [options]"
    echo -e "Options:"
    echo -e "  -d, --dry-run   Preview the synchronization without copying files"
    echo -e "  -c, --clean     Delete files in the repo that no longer exist in local config (rsync --delete)"
    echo -e "  -f, --force     Overwrite repo files even when they are newer than the local copy"
    echo -e "  -h, --help      Show this help message"
    exit 0
}

# Parse options
while [[ "$#" -gt 0 ]]; do
    case $1 in
        -d|--dry-run) DRY_RUN=true ;;
        -c|--clean) CLEAN=true ;;
        -f|--force) FORCE=true ;;
        -h|--help) usage ;;
        *) echo -e "${RED}Unknown option: $1${RESET}"; usage ;;
    esac
    shift
done

echo -e "${BLUE}=== Dotfiles Sync Script ===${RESET}"
if [ "$DRY_RUN" = true ]; then
    echo -e "${YELLOW}Running in DRY RUN mode. No files will be modified.${RESET}"
fi
if [ "$CLEAN" = true ]; then
    echo -e "${RED}Clean mode enabled. Files deleted locally will be deleted in the repository.${RESET}\n"
fi

# Define base rsync options
RSYNC_OPTS=(-av)
if [ "$FORCE" = false ]; then
    RSYNC_OPTS+=(--update)
fi
RSYNC_OPTS+=(--exclude=".git/")
RSYNC_OPTS+=(--exclude="node_modules/")
RSYNC_OPTS+=(--exclude=".venv/")
RSYNC_OPTS+=(--exclude="*.log")
RSYNC_OPTS+=(--exclude=".cache/")
RSYNC_OPTS+=(--exclude="undo/")
RSYNC_OPTS+=(--exclude="swap/")
RSYNC_OPTS+=(--exclude=".DS_Store")
RSYNC_OPTS+=(--exclude="__pycache__/")
RSYNC_OPTS+=(--exclude="default.target.wants/")
RSYNC_OPTS+=(--exclude="notes.json")
RSYNC_OPTS+=(--exclude="face.jpg")
RSYNC_OPTS+=(--exclude="/README.md")
RSYNC_OPTS+=(--exclude="/LICENSE")
RSYNC_OPTS+=(--exclude="/.gitignore")
RSYNC_OPTS+=(--exclude="/.neoconf.json")
RSYNC_OPTS+=(--exclude="/lua/plugins/example.lua")
RSYNC_OPTS+=(--exclude="/screenshots/")
RSYNC_OPTS+=(--exclude="/user_preferences.json")
RSYNC_OPTS+=(--exclude="/scheme/current.lua")
RSYNC_OPTS+=(--exclude="/scheme/current.conf")
RSYNC_OPTS+=(--exclude="/themes/caelestia.json")

if [ "$CLEAN" = true ]; then
    RSYNC_OPTS+=(--delete)
fi

# Define mappings: Local Path | Repo Path | Type (dir/file)
MAPPINGS=(
    "~/.config/ghostty/config|ghostty/config|file"
    "~/.config/Antigravity IDE/User/settings.json|antigravity/settings.json|file"
    "~/.config/caelestia|caelestia|dir"
    "~/.config/fastfetch|fastfetch|dir"
    "~/.config/hypr|hypr|dir"
    "~/.config/nvim|nvim|dir"
    "~/.config/warp-terminal|warp-terminal|dir"
    "~/.config/zed|zed|dir"
    "~/.config/spotlight|spotlight|dir"
    "~/.config/systemd/user|systemd-user|dir"
    "~/.local/bin/desktop-focus-launch|local-bin/desktop-focus-launch|file"
    "~/.local/bin/sync-desktop-focus-wrappers|local-bin/sync-desktop-focus-wrappers|file"
    "~/.local/bin/caelestia-launch|local-bin/caelestia-launch|file"
    "~/.local/bin/check-windows|local-bin/check-windows|file"
    "~/.local/bin/mac-spotlight|local-bin/mac-spotlight|file"
    "~/.config/chrome-flags.conf|flags/chrome-flags.conf|file"
    "~/.config/antigravity-ide-flags.conf|flags/antigravity-ide-flags.conf|file"
    "~/.config/code-flags.conf|flags/code-flags.conf|file"
    "~/.config/spotify-flags.conf|flags/spotify-flags.conf|file"
    "~/.zshrc|zsh/.zshrc|file"
    "~/.p10k.zsh|zsh/.p10k.zsh|file"
)

# Helper function to sync a path
sync_path() {
    local src="$1"
    local dest="$2"
    local type="$3"

    # Expand the tilde manually to get absolute local path
    src="${src/#\~/$HOME}"
    local dest_abs="$REPO_DIR/$dest"

    if [ ! -e "$src" ]; then
        echo -e "${YELLOW}Warning: Source path '$src' does not exist. Skipping.${RESET}"
        return
    fi

    if [ "$DRY_RUN" = true ]; then
        echo -e "\n${CYAN}Dry-run: $src -> $dest_abs${RESET}"
        if [ "$type" = "dir" ]; then
            # Show what would be transferred
            rsync "${RSYNC_OPTS[@]}" --dry-run "$src/" "$dest_abs/"
        else
            if [ -f "$dest_abs" ] && cmp -s "$src" "$dest_abs"; then
                echo "  File is identical. No change."
            else
                echo "  File would be copied (modified or new)."
            fi
        fi
        return
    fi

    if [ "$type" = "dir" ]; then
        echo -e "Syncing directory: ${GREEN}$src${RESET} -> ${GREEN}$dest_abs${RESET}"
        mkdir -p "$dest_abs"
        rsync "${RSYNC_OPTS[@]}" "$src/" "$dest_abs/"
    else
        echo -e "Syncing file:      ${GREEN}$src${RESET} -> ${GREEN}$dest_abs${RESET}"
        mkdir -p "$(dirname "$dest_abs")"
        cp -f "$src" "$dest_abs"
    fi
}

# Run sync for each mapping
for entry in "${MAPPINGS[@]}"; do
    IFS="|" read -r src dest type <<< "$entry"
    sync_path "$src" "$dest" "$type"
done

UPSTREAM_DEFAULTS=(
    "hypr|~/.local/state/caelestia/dots/hypr"
    "nvim|~/.local/state/caelestia/dots/nvim"
    "zed|~/.local/state/caelestia/dots/zed"
    "fastfetch|~/.local/state/caelestia/dots/fastfetch"
)

STOCK_FILES=(
    "nvim/init.lua|3b2d6e9976a515b7c8df08ed7c7f61a5751e9c08a6ff5579d621b87312c9e2c6"
    "nvim/lua/config/autocmds.lua|ccb2b3a99fe03698bdacaf41b98a48126c70fa38eaa1970e14e7309c876a9635"
    "nvim/lua/config/lazy.lua|14653a615b10689aa91915f45c284d07d5e7cb6c5f21fdbbf82c7664b9db4eb0"
    "nvim/stylua.toml|59841fbcee7b707144c6a470e96e96e96062d7a59d2e45bac445984d863e1af2"
    "fastfetch/full.jsonc|71fa4277e8188a03be90cd5b4229f55a4002f08e3409e4cc5f491e616354677c"
    "fastfetch/lite.jsonc|fb6326f64533a133f51e48db9d49acce8e2ee08da6328fc28edb3759798d898f"
)

prune_defaults() {
    local entry repo_sub upstream rel file hash
    for entry in "${UPSTREAM_DEFAULTS[@]}"; do
        IFS="|" read -r repo_sub upstream <<< "$entry"
        upstream="${upstream/#\~/$HOME}"
        if [ ! -d "$upstream" ] || [ ! -d "$REPO_DIR/$repo_sub" ]; then
            continue
        fi
        while IFS= read -r -d '' file; do
            rel="${file#"$REPO_DIR/$repo_sub/"}"
            if [ -f "$upstream/$rel" ] && cmp -s "$file" "$upstream/$rel"; then
                rm -f "$file"
            fi
        done < <(find "$REPO_DIR/$repo_sub" -type f -print0)
    done
    for entry in "${STOCK_FILES[@]}"; do
        IFS="|" read -r rel hash <<< "$entry"
        file="$REPO_DIR/$rel"
        if [ -f "$file" ] && [ "$(sha256sum "$file" | cut -d' ' -f1)" = "$hash" ]; then
            rm -f "$file"
        fi
    done
    find "$REPO_DIR" -mindepth 1 -type d -empty -not -path "$REPO_DIR/.git/*" -not -path "$REPO_DIR/.git" -delete
}

SECRET_PATTERN='(API_KEY|MASTER_KEY|SECRET|TOKEN|PASSWORD)[A-Z_]*=["'\''][^"'\'']{8,}|sk-[A-Za-z0-9_-]{32,}|nvapi-[A-Za-z0-9_-]{20,}|github_pat_[A-Za-z0-9_]{20,}|ghp_[A-Za-z0-9]{30,}|AIza[0-9A-Za-z_-]{30,}|-----BEGIN [A-Z ]*PRIVATE KEY-----'

scrub_secrets() {
    if [ -d "$REPO_DIR/zed" ]; then
        find "$REPO_DIR/zed" -type f -name '*.json' -exec sed -i -E 's/github_pat_[A-Za-z0-9_]+/REDACTED_GITHUB_TOKEN/g' {} +
    fi
    local leaks
    leaks="$(grep -rIlE "$SECRET_PATTERN" "$REPO_DIR" --exclude-dir=.git --exclude=sync.sh || true)"
    if [ -n "$leaks" ]; then
        echo -e "${RED}Secrets found in the repository copy. Nothing was staged:${RESET}"
        echo "$leaks"
        echo -e "${YELLOW}Move them to ~/.zshenv-secrets or another untracked file, then run again.${RESET}"
        exit 1
    fi
}

if [ "$DRY_RUN" = false ]; then
    prune_defaults
    scrub_secrets
fi

# Git operations
if [ "$DRY_RUN" = false ]; then
    echo -e "\n${BLUE}=== Git Status Summary ===${RESET}"
    git -C "$REPO_DIR" status -s

    # Check if there are changes in git status
    if ! git -C "$REPO_DIR" diff --quiet || ! git -C "$REPO_DIR" status --porcelain | grep -q '^??'; then
        echo -ne "\n${YELLOW}Would you like to stage all changes (git add .)? (y/N): ${RESET}"
        read -r response
        if [[ "$response" =~ ^[Yy]$ ]]; then
            git -C "$REPO_DIR" add .
            echo -e "${GREEN}Staged all changes.${RESET}"

            echo -ne "\n${YELLOW}Enter commit message (leave empty to skip commit): ${RESET}"
            read -r commit_msg
            if [ -n "$commit_msg" ]; then
                git -C "$REPO_DIR" commit -m "$commit_msg"
                echo -e "${GREEN}Committed changes.${RESET}"

                echo -ne "\n${YELLOW}Would you like to push to remote? (y/N): ${RESET}"
                read -r push_response
                if [[ "$push_response" =~ ^[Yy]$ ]]; then
                    git -C "$REPO_DIR" push
                    echo -e "${GREEN}Successfully pushed to remote!${RESET}"
                fi
            else
                echo -e "${BLUE}Commit skipped.${RESET}"
            fi
        fi
    else
        echo -e "${GREEN}No changes detected in repository.${RESET}"
    fi
fi

echo -e "\n${GREEN}Done!${RESET}"
