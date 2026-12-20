#!/bin/bash
# Pull the latest natelevison.com and static.natelevison.com from GitHub, rebuild, restart.
#   sudo bash /opt/website-infra/deploy.sh
#
# The copies on the server always match GitHub's main branch exactly: any edits
# made on the server (such as the sitemap the build regenerates) are discarded.
set -euo pipefail

[ "$(id -u)" -eq 0 ] || { echo "Run as root: sudo bash $0"; exit 1; }

as_deploy() { sudo -H -u deploy "$@"; }

sync_repo() {
    as_deploy git -C "$1" fetch --quiet origin
    as_deploy git -C "$1" reset --quiet --hard '@{upstream}'
    echo "$1 is at $(as_deploy git -C "$1" log --oneline -1)"
}

sync_repo /www/static.natelevison.com
sync_repo /www/natelevison.com

cd /www/natelevison.com
as_deploy npm ci --ignore-scripts
as_deploy npx --no-install svelte-kit sync
as_deploy npm run build
as_deploy npm prune --omit=dev

systemctl restart website.service
systemctl is-active website.service
