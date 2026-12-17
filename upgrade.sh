#!/bin/bash

# compose.yaml uses `include` and `depends_on.required`, both added in Compose v2.20.0.
compose_version=$(docker compose version --short 2>/dev/null | sed 's/^v//')
if [ -z "$compose_version" ]; then
    echo "❌ Docker Compose plugin not found. Install it following https://docs.docker.com/compose/install before rerunning ./upgrade.sh."
    exit 1
fi
if [ "$(printf '%s\n' 2.20.0 "$compose_version" | sort -V | head -n1)" != "2.20.0" ]; then
    echo "❌ Docker Compose v2.20.0 or newer is required (found v$compose_version). Upgrade the plugin before rerunning ./upgrade.sh."
    exit 1
fi

# Apply the agent sandbox's docker-default AppArmor profile if this host doesn't have it yet.
# Same check install.sh runs; see appArmor/README.md.
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APPARMOR_SCRIPT="${SCRIPT_DIR}/scripts/setup-docker-apparmor.sh"
if [ -x "$APPARMOR_SCRIPT" ] && ! "$APPARMOR_SCRIPT" --check; then
    echo "Agent-sandbox needs the bundled docker-default AppArmor profile installed. Requires sudo. See appArmor/README.md for details."
    read -p "Run it now? [Y/n]: " apparmor_confirm
    case "${apparmor_confirm:-y}" in
        [yY]|[yY][eE][sS])
            if ! "$APPARMOR_SCRIPT"; then
                echo "⚠️ docker-default AppArmor setup failed; agent-sandbox may not work. See appArmor/README.md for manual steps."
            fi
            ;;
        *)
            echo "⚠️ Skipped. Agent-sandbox will fail with apparmor=\"DENIED\" errors until you run '${APPARMOR_SCRIPT}'."
            ;;
    esac
fi

# Compose profiles decide which services build and run. Deployments set up before
# profiles existed have no .env, and without one only api, jobs-runner and https-portal
# would be upgraded. Default to every profile, which matches the pre-profile behaviour.
if [ -z "${COMPOSE_PROFILES:-}" ] && ! grep -q '^COMPOSE_PROFILES=' .env 2>/dev/null; then
    echo "COMPOSE_PROFILES is not set. Writing .env with every profile enabled so all"
    echo "bundled services upgrade as before. Trim the list in .env for services you've"
    echo "externalized (see README.md \"Profiles\")."
    echo "COMPOSE_PROFILES=all-local" >> .env
fi

echo "Downloading and building new images..."
if ! docker compose build; then
    echo "❌ docker compose build failed. Fix the error above and rerun ./upgrade.sh."
    exit 1
fi

echo "Bringing up new containers to replace existing ones..."
if ! docker compose up -d; then
    echo "❌ docker compose up -d failed. Fix the error above and rerun ./upgrade.sh."
    exit 1
fi

# Compose doesn't replace sandbox containers. Removing them first lets the prune delete their image.
echo "Removing old agent sandbox containers..."
docker ps -aq --filter label=com.retool.agent-executor.role=sandbox | xargs -r docker rm -f

# Compose labels the images it builds with the project name, so other images on the host stay.
echo "Removing old images built for this deployment..."
docker image prune -a -f --filter "label=com.docker.compose.project=$(docker compose config | sed -n 's/^name: //p')"
