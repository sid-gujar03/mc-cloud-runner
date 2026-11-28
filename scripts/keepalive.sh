#!/usr/bin/env bash
set -euo pipefail

HOURS="${1:-6}"
TOTAL_SECONDS=$(( HOURS * 3600 ))
CHECK_INTERVAL=60
BACKUP_INTERVAL=900
LAST_BACKUP=0

IDLE_MINUTES=0
MAX_IDLE_MINUTES=3
INITIAL_GRACE_MINUTES=3

cleanup() {
    echo "Keep-Alive terminating. Performing final world backup..."
    if [ -f "${GITHUB_WORKSPACE:-}/scripts/backup-world.sh" ]; then
        bash "${GITHUB_WORKSPACE:-}/scripts/backup-world.sh" || true
    fi
}
trap cleanup EXIT

ELAPSED=0
while [ "$ELAPSED" -lt "$TOTAL_SECONDS" ]; do
    sleep "$CHECK_INTERVAL"
    ELAPSED=$(( ELAPSED + CHECK_INTERVAL ))
    ELAPSED_MINUTES=$(( ELAPSED / 60 ))

    if command -v tmux >/dev/null 2>&1 && tmux has-session -t minecraft 2>/dev/null; then
        tmux send-keys -t minecraft "list" ENTER
        sleep 1
        OUTPUT=$(tmux capture-pane -pt minecraft | tail -n 10)

        if echo "$OUTPUT" | grep -q "There are 0 of a max"; then
            if [ "$ELAPSED_MINUTES" -ge "$INITIAL_GRACE_MINUTES" ]; then
                IDLE_MINUTES=$(( IDLE_MINUTES + 1 ))
                echo "[$(date '+%H:%M:%S')] 0 players online. Idle: ${IDLE_MINUTES}/${MAX_IDLE_MINUTES} min"
                if [ "$IDLE_MINUTES" -ge "$MAX_IDLE_MINUTES" ]; then
                    echo "No players for ${MAX_IDLE_MINUTES} min. Shutting down..."
                    break
                fi
            else
                echo "[$(date '+%H:%M:%S')] Startup grace period ($(( INITIAL_GRACE_MINUTES - ELAPSED_MINUTES ))m left)..."
            fi
        else
            IDLE_MINUTES=0
            echo "[$(date '+%H:%M:%S')] Players active."
        fi
    fi

    if [ $(( ELAPSED - LAST_BACKUP )) -ge "$BACKUP_INTERVAL" ]; then
        if [ -n "${GITHUB_WORKSPACE:-}" ] && [ -f "$GITHUB_WORKSPACE/scripts/backup-world.sh" ]; then
            bash "$GITHUB_WORKSPACE/scripts/backup-world.sh" || true
            LAST_BACKUP=$ELAPSED
        fi
    fi
done
