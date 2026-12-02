#!/usr/bin/env bash
set -euo pipefail

MC_DIR="$HOME/minecraft-server"
WORLD_REPO_DIR="$HOME/private-world-repo"
BACKUP_DIR="$WORLD_REPO_DIR/world-backup"

if [ ! -d "$MC_DIR" ] || [ -z "${WORLD_REPO_PAT:-}" ]; then
    echo "Skipping backup (missing server dir or WORLD_REPO_PAT)."
    exit 0
fi

if command -v tmux >/dev/null 2>&1 && tmux has-session -t minecraft 2>/dev/null; then
    echo "Saving chunks..."
    tmux send-keys -t minecraft "save-all" ENTER
    sleep 5
fi

if [ ! -d "$WORLD_REPO_DIR/.git" ]; then
    rm -rf "$WORLD_REPO_DIR"
    git clone --depth=1 "https://x-access-token:${WORLD_REPO_PAT}@github.com/sid-gujar03/github-vm.git" "$WORLD_REPO_DIR"
fi

mkdir -p "$BACKUP_DIR"

cd "$MC_DIR"
tar -czf "/tmp/world-data.tar.gz" \
    world \
    world_nether \
    world_the_end \
    usercache.json \
    ops.json \
    whitelist.json \
    banned-players.json \
    banned-ips.json \
    server.properties 2>/dev/null || true

if [ -f "/tmp/world-data.tar.gz" ]; then
    cd "$WORLD_REPO_DIR"
    git config user.name "github-actions[bot]"
    git config user.email "github-actions[bot]@users.noreply.github.com"
    git fetch origin main && git reset --hard origin/main

    # Split into 45MB chunks so we NEVER hit GitHub's 100MB per-file limit
    rm -f "$BACKUP_DIR"/world-data.tar.gz "$BACKUP_DIR"/world-data.tar.gz.part.*
    split -b 45M "/tmp/world-data.tar.gz" "$BACKUP_DIR/world-data.tar.gz.part."
    rm -f "/tmp/world-data.tar.gz"

    git add -A world-backup/

    if git diff --staged --quiet; then
        echo "No changes to world data."
    else
        # Save previous commit to backup-prev branch for 1-step rollback, then amend to prevent 5GB repo bloat
        git push -f origin HEAD:refs/heads/backup-prev 2>/dev/null || true
        if git log -1 --pretty=%s | grep -q "auto-save Minecraft world"; then
            git commit --amend -m "chore(world): auto-save Minecraft world [skip ci]"
            git push -f origin main || echo "Failed to push world save. Will retry next cycle."
        else
            git commit -m "chore(world): auto-save Minecraft world [skip ci]"
            git push origin main || echo "Failed to push world save. Will retry next cycle."
        fi
        echo "World saved and pushed to private repository."
    fi
fi
