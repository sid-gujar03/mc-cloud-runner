#!/usr/bin/env bash
set -euo pipefail

echo "Setting up Minecraft Server..."
MC_DIR="$HOME/minecraft-server"
WORLD_REPO_DIR="$HOME/private-world-repo"
mkdir -p "$MC_DIR"

# Restore saved server & world from private repository if PAT is configured
if [ -n "${WORLD_REPO_PAT:-}" ]; then
    rm -rf "$WORLD_REPO_DIR"
    git clone --depth=1 "https://x-access-token:${WORLD_REPO_PAT}@github.com/sid-gujar03/github-vm.git" "$WORLD_REPO_DIR"
    shopt -s nullglob
    STATIC_ARCHIVES=("$WORLD_REPO_DIR"/world-backup/fabric-*.tar.gz)
    for archive in "${STATIC_ARCHIVES[@]}"; do
        echo "Extracting $(basename "$archive")..."
        tar -xzf "$archive" -C "$MC_DIR"
    done

    PART_FILES=("$WORLD_REPO_DIR"/world-backup/world-data.tar.gz.part.*)
    if [ ${#PART_FILES[@]} -gt 0 ]; then
        echo "Restoring split world archive (${#PART_FILES[@]} parts)..."
        cat "$WORLD_REPO_DIR"/world-backup/world-data.tar.gz.part.* | tar -xzf - -C "$MC_DIR"
        echo "World restored successfully."
    elif [ -f "$WORLD_REPO_DIR/world-backup/world-data.tar.gz" ]; then
        echo "Restoring world-data.tar.gz..."
        tar -xzf "$WORLD_REPO_DIR/world-backup/world-data.tar.gz" -C "$MC_DIR"
        echo "World restored successfully."
    else
        echo "No previous world backup found. Generating fresh world..."
    fi
fi

cd "$MC_DIR"

if ! command -v java >/dev/null 2>&1; then
    echo "Installing Java 21..."
    sudo apt-get update -y && sudo apt-get install -y openjdk-21-jre-headless
fi

SERVER_JAR="paper.jar"
if [ -f "server.jar" ]; then
    echo "Detected custom server.jar (Fabric 1.21.11). Using it instead of PaperMC."
    SERVER_JAR="server.jar"
elif [ ! -f "paper.jar" ] || [ "$(stat -c%s paper.jar 2>/dev/null || echo 0)" -lt 10000000 ]; then
    echo "Downloading PaperMC 1.21.11 server..."
    rm -f paper.jar
    DOWNLOAD_URL=$(curl -fsSL -H "User-Agent: github-vm/1.0" "https://fill.papermc.io/v3/projects/paper/versions/1.21.11/builds" \
      | jq -r '.[0].downloads["server:default"].url' 2>/dev/null || true)

    if [ -z "$DOWNLOAD_URL" ] || [ "$DOWNLOAD_URL" = "null" ]; then
        DOWNLOAD_URL="https://fill-data.papermc.io/v1/objects/5ffef465eeeb5f2a3c23a24419d97c51afd7dbb4923ff42df9a3f58bba1ccfba/paper-1.21.11-132.jar"
    fi

    curl -fSL -H "User-Agent: github-vm/1.0" -o paper.jar "$DOWNLOAD_URL"
fi

echo "eula=true" > eula.txt

if [ ! -f "server.properties" ]; then
cat << 'EOF' > server.properties
server-port=25565
online-mode=false
motd=Tailscale Cloud Minecraft Server
enable-command-block=true
view-distance=10
max-players=20
gamemode=survival
difficulty=normal
EOF
fi

echo "Starting Minecraft server ($SERVER_JAR)..."
tmux new-session -d -s minecraft "java -Xms3G -Xmx6G -jar $SERVER_JAR nogui"

echo "Waiting for Minecraft server to listen on port 25565..."
for i in $(seq 1 60); do
    if ss -tln 2>/dev/null | grep -q ':25565'; then
        echo "Minecraft Server is listening on Port 25565!"
        break
    fi
    sleep 2
done
