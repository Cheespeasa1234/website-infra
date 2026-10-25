#!/bin/bash

# dont let steam delete user directory
set -euo pipefail

# check if in su
if [ "$(id -u)" -eq 0 ]; then S=""; else S="sudo"; fi
export S
# Ask for the sudo password once up front
[ -n "$S" ] && sudo -v

section() {
    printf '\n\n===== %s =====\n' "$1";
}

confirmation() {
    read -p "Press enter to proceed."
}

printf "In super user. "
confirmation

section "Update packages"
sudo apt update
sudo apt upgrade -y

section "Setup firewall"
sudo ufw allow OpenSSH

section "Clone all the things"
mkdir -p /www
git clone https://github.com/Cheespeasa1234/natelevison.com.git /www/natelevison.com
git clone https://github.com/Cheespeasa1234/static.natelevison.com.git /www/static.natelevison.com
mkdir /tmp/website-infra
git clone https://github.com/Cheespeasa1234/website-infra.git /tmp/website-infra

section "Setup Cloudflare certs and ips"
(for ip in $(curl -s https://www.cloudflare.com/ips-v4) $(curl -s https://www.cloudflare.com/ips-v6); do echo "set_real_ip_from $ip;"; done; echo "real_ip_header CF-Connecting-IP;") | sudo tee /etc/nginx/cloudflare-realip.conf
sudo mkdir -p /etc/ssl/cloudflare
printf "Opening Vim. Prepare your certificate (origin.pem). "
confirmation
sudo vim /etc/ssl/cloudflare/origin.pem
printf "Opening Vim. Prepare your certificate (origin.pem). "
confirmation
sudo vim /etc/ssl/cloudflare/origin.key
sudo chmod 600 /etc/ssl/cloudflare/origin.key

section "Setup NGINX"
sudo apt install nginx -y
sudo ufw allow 'Nginx Full'
sudo ufw --force enable

cp /tmp/website-infra/website-nginx/nginx.conf /etc/nginx/nginx.conf
cp /tmp/website-infra/website-nginx/sites-available/*.conf /etc/nginx/sites-available/
rm /etc/nginx/sites-available/default
cp /tmp/website-infra/website-nginx/sites-enabled/*.conf /etc/nginx/sites-enabled/
rm /etc/nginx/sites-enabled/default


section "Install Node.js"
NODE_MAJOR=24
NODE_KEY_ID="2F59B5F99B1BE0B4"

sudo install -d -m 755 /etc/apt/keyrings

# Download the key to a temporary file first, so a failed download can't overwrite a good key
KEY_TMP="$(mktemp)"
curl -fsSL -o "$KEY_TMP" https://deb.nodesource.com/gpgkey/nodesource-repo.gpg.key
[ -s "$KEY_TMP" ] || { echo "ERROR: the key download was empty"; exit 1; }

# Stop unless it really is NodeSource's key
KEY_FPRS="$(gpg --show-keys --with-colons "$KEY_TMP" | awk -F: '$1=="fpr"{print $10}')"
case "$KEY_FPRS" in *"$NODE_KEY_ID"*) ;; *) echo "ERROR: that is not NodeSource's key"; exit 1;; esac

# Convert it for apt, and make it readable by apt's download user
sudo gpg --batch --yes --dearmor -o /etc/apt/keyrings/nodesource.gpg "$KEY_TMP"
sudo chmod a+r /etc/apt/keyrings/nodesource.gpg
sudo rm -f /etc/apt/keyrings/nodesource.gpg~ "$KEY_TMP"

# Tell apt about the repository, trusting that key for that repository only
echo "deb [signed-by=/etc/apt/keyrings/nodesource.gpg] https://deb.nodesource.com/node_${NODE_MAJOR}.x nodistro main" | sudo tee /etc/apt/sources.list.d/nodesource.list
printf 'Package: nodejs\nPin: origin deb.nodesource.com\nPin-Priority: 600\n' | sudo tee /etc/apt/preferences.d/nodejs

sudo apt update
sudo apt install -y nodejs

# Stop the script if the wrong major version got installed
[ "$(node -p 'process.versions.node.split(".")[0]')" = "$NODE_MAJOR" ] || { echo "ERROR: wrong Node version: $(node -v)"; exit 1; }
node -v
npm -v

section "Setup Website"

sudo useradd --system --no-create-home --shell /usr/sbin/nologin website # for running the website
sudo useradd --system --create-home --home-dir /var/lib/deploy --shell /usr/sbin/nologin deploy # for update and building
sudo chown -R deploy:deploy /www/natelevison.com /www/static.natelevison.com
cd /www/natelevison.com
sudo -H -u deploy npm ci --ignore-scripts
sudo -H -u deploy npx --no-install svelte-kit sync
sudo -H -u deploy npm run build
sudo -H -u deploy npm prune --omit=dev

section "Start Services"
cp /tmp/website-infra/website-system/*.service /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable website.service
sudo systemctl restart website.service
sudo systemctl restart nginx
