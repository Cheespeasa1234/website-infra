#!/bin/bash
# Provision an Ubuntu 24.04 droplet for natelevison.com.
#
# Runs unattended (cloud-config calls it on first boot) and is safe to run again:
#   sudo bash /opt/website-infra/setup.sh
#
# The one manual step is the Cloudflare origin certificate. Until
# /etc/ssl/cloudflare/origin.pem and origin.key exist, everything else is set up
# but nginx stays stopped. Add them, then run this script again. See README.md.

# dont let steam delete user directory
set -euo pipefail

[ "$(id -u)" -eq 0 ] || { echo "Run as root: sudo bash $0"; exit 1; }
export DEBIAN_FRONTEND=noninteractive

INFRA_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SITE_REPO=https://github.com/Cheespeasa1234/natelevison.com.git
STATIC_REPO=https://github.com/Cheespeasa1234/static.natelevison.com.git
CERT_DIR=/etc/ssl/cloudflare
NODE_MAJOR=24
NODE_KEY_ID="2F59B5F99B1BE0B4"

section() {
    printf '\n\n===== %s =====\n' "$1"
}

section "Update packages"
apt-get update
apt-get upgrade -y
apt-get install -y nginx git curl gpg ufw unattended-upgrades

section "Kernel settings"
sysctl -w net.mptcp.enabled=0
echo 'net.mptcp.enabled = 0' > /etc/sysctl.d/90-no-mptcp.conf

section "SSH hardening"
install -m 644 "$INFRA_DIR/website-ssh/60-hardening.conf" /etc/ssh/sshd_config.d/60-hardening.conf
sshd -t
systemctl reload ssh

section "Firewall"
ufw allow OpenSSH
ufw allow 'Nginx Full'
ufw --force enable

section "Install Node.js"
install -d -m 755 /etc/apt/keyrings

# Download the key to a temporary file first, so a failed download can't overwrite a good key
KEY_TMP="$(mktemp)"
curl -fsSL -o "$KEY_TMP" https://deb.nodesource.com/gpgkey/nodesource-repo.gpg.key
[ -s "$KEY_TMP" ] || { echo "ERROR: the key download was empty"; exit 1; }

# Stop unless it really is NodeSource's key
KEY_FPRS="$(gpg --show-keys --with-colons "$KEY_TMP" | awk -F: '$1=="fpr"{print $10}')"
case "$KEY_FPRS" in *"$NODE_KEY_ID"*) ;; *) echo "ERROR: that is not NodeSource's key"; exit 1;; esac

# Convert it for apt, and make it readable by apt's download user
gpg --batch --yes --dearmor -o /etc/apt/keyrings/nodesource.gpg "$KEY_TMP"
chmod a+r /etc/apt/keyrings/nodesource.gpg
rm -f /etc/apt/keyrings/nodesource.gpg~ "$KEY_TMP"

# Tell apt about the repository, trusting that key for that repository only
echo "deb [signed-by=/etc/apt/keyrings/nodesource.gpg] https://deb.nodesource.com/node_${NODE_MAJOR}.x nodistro main" > /etc/apt/sources.list.d/nodesource.list
printf 'Package: nodejs\nPin: origin deb.nodesource.com\nPin-Priority: 600\n' > /etc/apt/preferences.d/nodejs

apt-get update
apt-get install -y nodejs

# Stop the script if the wrong major version got installed
[ "$(node -p 'process.versions.node.split(".")[0]')" = "$NODE_MAJOR" ] || { echo "ERROR: wrong Node version: $(node -v)"; exit 1; }
node -v
npm -v

section "Users"
# website runs the site; deploy owns the code and builds it
id -u website >/dev/null 2>&1 || useradd --system --no-create-home --shell /usr/sbin/nologin website
id -u deploy  >/dev/null 2>&1 || useradd --system --create-home --home-dir /var/lib/deploy --shell /usr/sbin/nologin deploy

section "Clone the sites"
install -d -m 755 /www
[ -d /www/natelevison.com/.git ]        || git clone "$SITE_REPO"   /www/natelevison.com
[ -d /www/static.natelevison.com/.git ] || git clone "$STATIC_REPO" /www/static.natelevison.com
chown -R deploy:deploy /www/natelevison.com /www/static.natelevison.com

section "Service"
install -m 644 "$INFRA_DIR/website-system/website.service" /etc/systemd/system/website.service
systemctl daemon-reload
systemctl enable website.service

section "Build and start the site"
bash "$INFRA_DIR/deploy.sh"

section "NGINX"
# Trust Cloudflare's forwarded client IP, only from Cloudflare's own ranges
CF_TMP="$(mktemp)"
{
    for ip in $(curl -fsS https://www.cloudflare.com/ips-v4) $(curl -fsS https://www.cloudflare.com/ips-v6); do
        echo "set_real_ip_from $ip;"
    done
    echo "real_ip_header CF-Connecting-IP;"
} > "$CF_TMP"
[ "$(wc -l < "$CF_TMP")" -gt 5 ] || { echo "ERROR: could not fetch Cloudflare's IP ranges"; exit 1; }
install -m 644 "$CF_TMP" /etc/nginx/cloudflare-realip.conf
rm -f "$CF_TMP"

install -m 644 "$INFRA_DIR/website-nginx/nginx.conf" /etc/nginx/nginx.conf
install -m 644 "$INFRA_DIR"/website-nginx/sites-available/*.conf /etc/nginx/sites-available/
install -m 644 "$INFRA_DIR"/website-nginx/sites-enabled/*.conf /etc/nginx/sites-enabled/
rm -f /etc/nginx/sites-available/default /etc/nginx/sites-enabled/default

section "Cloudflare origin certificate"
install -d -m 755 "$CERT_DIR"
MOTD=/etc/update-motd.d/95-website-certs
if [ -s "$CERT_DIR/origin.pem" ] && [ -s "$CERT_DIR/origin.key" ]; then
    chmod 644 "$CERT_DIR/origin.pem"
    chmod 600 "$CERT_DIR/origin.key"
    rm -f "$MOTD"
    nginx -t
    systemctl enable nginx
    systemctl restart nginx
    echo "Done. The site is up."
else
    systemctl stop nginx || true
    cat > "$MOTD" <<'EOF'
#!/bin/sh
echo
echo "*** natelevison.com is NOT serving yet: no Cloudflare origin certificate."
echo "*** Put it in /etc/ssl/cloudflare/origin.pem and origin.key, then run:"
echo "***   sudo bash /opt/website-infra/setup.sh"
echo
EOF
    chmod 755 "$MOTD"
    echo "Almost done. nginx is stopped until the Cloudflare origin certificate is in $CERT_DIR."
    echo "Add origin.pem and origin.key there, then run this script again."
fi
