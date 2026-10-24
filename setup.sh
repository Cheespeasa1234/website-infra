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

section "Setup Website"
useradd --system --no-create-home --shell /usr/sbin/nologin website
# curl -fsSL https://deb.nodesource.com/setup_20.x | bash -
sudo apt install nodejs npm
node -v
npm -v
cd /www/natelevison.com
npm ci
npm run build

section "Start Services"
cp /tmp/website-infra/website-system/*.service /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable website.service
sudo systemctl restart website.service
sudo systemctl restart nginx
