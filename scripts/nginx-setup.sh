# Blockdium backend — nginx reverse proxy with TLS
#
# Purpose: expose the loopback-only API (127.0.0.1:8080) on a TLS subdomain so a
# hosted frontend can reach it.
#
#   Usage (on the VPS):
#     sudo bash nginx-setup.sh
#
#   The script prompts for the domain and email. To skip the prompts:
#     sudo DOMAIN=api.blockdium.io CERT_EMAIL=ops@example.com bash nginx-setup.sh
#
#   Requirements: the domain already resolves to this server, and ports 80/443
#   are open (sudo ufw allow 80,443/tcp).
#
# What it does, in order:
#   1. installs and enables nginx + certbot if missing
#   2. writes the reverse-proxy vhost and disables the stock default site
#   3. validates the config, then reloads nginx
#   4. obtains a Let's Encrypt certificate (--redirect adds HTTP→HTTPS)
#
set -euo pipefail

# ---- configuration ----------------------------------------------------------
# Both values are prompted for when the script runs. Supplying them as
# environment variables skips the prompts, for unattended provisioning:
#
#   sudo DOMAIN=api.blockdium.io CERT_EMAIL=ops@example.com bash nginx-setup.sh
#
DOMAIN="${DOMAIN:-}"
CERT_EMAIL="${CERT_EMAIL:-}"
# -----------------------------------------------------------------------------

UPSTREAM="http://127.0.0.1:8080"      # blockdiumd serve --addr

if [[ $EUID -ne 0 ]]; then
  echo "error: run with sudo" >&2
  exit 1
fi

if [[ -z "${DOMAIN}" ]]; then
  read -r -p "Domain (e.g. api.blockdium.io): " DOMAIN
fi
if [[ -z "${CERT_EMAIL}" ]]; then
  read -r -p "Email for Let's Encrypt: " CERT_EMAIL
fi

if [[ -z "${DOMAIN}" || -z "${CERT_EMAIL}" ]]; then
  echo "error: both a domain and an email are required" >&2
  exit 1
fi

SITE="/etc/nginx/sites-available/${DOMAIN}"

if ! getent hosts "${DOMAIN}" >/dev/null; then
  echo "error: ${DOMAIN} does not resolve. Add the DNS record and wait for it" >&2
  echo "       to propagate, then run this script again." >&2
  exit 1
fi

echo "==> installing nginx and certbot if missing"
if ! command -v nginx >/dev/null; then
  apt update
  apt install -y nginx
fi
# The apt package enables nginx on boot; assert it, because a manually stopped
# nginx stays stopped across reboot otherwise.
systemctl enable nginx
systemctl start nginx

if ! command -v certbot >/dev/null; then
  apt install -y certbot python3-certbot-nginx
fi

echo "==> writing ${SITE}"
cat > "${SITE}" <<CONF
server {
    listen 80;
    listen [::]:80;
    server_name ${DOMAIN};

    # Everything except the API is refused, so this host exposes nothing else.
    location /api/ {
        proxy_pass ${UPSTREAM}/api/;
        proxy_http_version 1.1;
        proxy_set_header Host              \$host;
        proxy_set_header X-Real-IP         \$remote_addr;
        proxy_set_header X-Forwarded-For   \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;

        # The API is read-only JSON; long cache TTLs belong to the frontend, not here.
        proxy_buffering on;
        proxy_read_timeout 30s;
    }

    location / {
        return 404;
    }
}
CONF

echo "==> enabling site"
ln -sf "${SITE}" "/etc/nginx/sites-enabled/${DOMAIN}"

# The stock default site also listens on 80 and would win for unmatched Host headers.
if [[ -L /etc/nginx/sites-enabled/default ]]; then
  echo "    disabling /etc/nginx/sites-enabled/default"
  rm -f /etc/nginx/sites-enabled/default
fi

echo "==> testing nginx config"
nginx -t

echo "==> reloading nginx"
systemctl reload nginx

echo "==> requesting certificate for ${DOMAIN}"
certbot --nginx -d "${DOMAIN}" --non-interactive --agree-tos -m "${CERT_EMAIL}" --redirect

cat <<DONE

Done.

  API through TLS:  https://${DOMAIN}/api/v1/capabilities
  Anything else:    https://${DOMAIN}/  ->  404

Check the proxy is serving:

  systemctl status nginx
  curl -i https://${DOMAIN}/api/v1/capabilities

If that returns 502, the API is not running:

  systemctl status blockdium-api
  journalctl -u blockdium-api -n 30
DONE
