# blockdiumd-nginx-setup
Nginx reverse proxy setup script for Blockdiumd backend service

### Run the script

The script prompts for the domain and email, so nothing needs editing beforehand:

```bash
git clone https://github.com/hoodium-io/blockdiumd-nginx-setup
cd blockdiumd-nginx-setup
sudo bash scripts/nginx-setup.sh
```

```
Domain (e.g. api.blockdium.io): api-dev.blockdium.io
Email for Let's Encrypt: you@example.com
```

It installs nginx and certbot, enables nginx, writes the vhost, disables the stock `default`
site, runs `nginx -t`, reloads, then obtains a Let's Encrypt certificate with an HTTP→HTTPS
redirect.

You can also pass the values non-interactively, which is what unattended provisioning needs:

```bash
sudo DOMAIN=api.blockdium.io CERT_EMAIL=you@example.com bash scripts/nginx-setup.sh
```

### What it configures

```nginx
# /etc/nginx/sites-available/api.blockdium.io  (symlinked into sites-enabled)
location /api/ {
    proxy_pass http://127.0.0.1:8080/api/;
    proxy_set_header Host $host;
    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
}
location / { return 404; }
```
