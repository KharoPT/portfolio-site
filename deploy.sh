#!/usr/bin/env bash
# Automated portfolio deployment for Ubuntu + Apache.
# Usage: sudo ./deploy.sh        (re-run any time to deploy repo updates)
set -euo pipefail

# ---- EDIT THIS ----
REPO_URL="https://github.com/YOUR-USERNAME/portfolio-site.git"
BRANCH="main"
# -------------------
SITE_NAME="portfolio"
CLONE_DIR="/opt/${SITE_NAME}-repo"
WEB_ROOT="/var/www/${SITE_NAME}"
VHOST="/etc/apache2/sites-available/${SITE_NAME}.conf"

log(){ echo -e "\n==> $*"; }

[[ $EUID -eq 0 ]] || { echo "Run with sudo: sudo $0"; exit 1; }

log "Checking required packages"
NEED=()
for pkg in apache2 git rsync; do
  dpkg -s "$pkg" &>/dev/null || NEED+=("$pkg")
done
if ((${#NEED[@]})); then
  apt-get update -y
  DEBIAN_FRONTEND=noninteractive apt-get install -y "${NEED[@]}"
else
  echo "apache2, git, rsync already installed."
fi

log "Fetching website from GitHub"
if [[ -d "$CLONE_DIR/.git" ]]; then
  git -C "$CLONE_DIR" fetch origin "$BRANCH"
  git -C "$CLONE_DIR" reset --hard "origin/$BRANCH"
else
  rm -rf "$CLONE_DIR"
  git clone --branch "$BRANCH" "$REPO_URL" "$CLONE_DIR"
fi

log "Copying files to $WEB_ROOT"
mkdir -p "$WEB_ROOT"
rsync -a --delete --exclude '.git' --exclude 'deploy.sh' --exclude 'README.md' "$CLONE_DIR"/ "$WEB_ROOT"/
chown -R www-data:www-data "$WEB_ROOT"
find "$WEB_ROOT" -type d -exec chmod 755 {} \;
find "$WEB_ROOT" -type f -exec chmod 644 {} \;

log "Configuring Apache virtual host"
cat > "$VHOST" <<CONF
<VirtualHost *:80>
    ServerAdmin webmaster@localhost
    DocumentRoot ${WEB_ROOT}
    <Directory ${WEB_ROOT}>
        Options -Indexes +FollowSymLinks
        AllowOverride None
        Require all granted
    </Directory>
    ErrorLog \${APACHE_LOG_DIR}/${SITE_NAME}_error.log
    CustomLog \${APACHE_LOG_DIR}/${SITE_NAME}_access.log combined
</VirtualHost>
CONF
a2dissite 000-default.conf >/dev/null 2>&1 || true
a2ensite "${SITE_NAME}.conf" >/dev/null

log "Testing and restarting Apache"
apache2ctl configtest
systemctl enable apache2 >/dev/null 2>&1
systemctl restart apache2

if command -v ufw &>/dev/null && ufw status | grep -q "Status: active"; then
  ufw allow 'Apache' >/dev/null
fi

IP=$(hostname -I | awk '{print $1}')
log "Done. Open http://${IP}/ from another device."
systemctl is-active --quiet apache2 && echo "Apache is running."
