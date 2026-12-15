#!/bin/bash
set -euo pipefail
DOMAIN=${domain}
EMAIL=${email}

dnf install -y certbot openssl

# user the app will run as
useradd --system --no-create-home doppelkopf || true
mkdir -p /etc/doppelkopf

# random keystore password, generated on the server (never in Terraform)
if [ ! -f /etc/doppelkopf/keystore.env ]; then
  echo "KEYSTORE_PASSWORD=$(openssl rand -hex 24)" > /etc/doppelkopf/keystore.env
fi
chown root:doppelkopf /etc/doppelkopf/keystore.env
chmod 640 /etc/doppelkopf/keystore.env

# hook: turns the PEM files into a PKCS12 file; certbot runs it after every issue/renewal
cat > /usr/local/bin/make-p12.sh <<'EOF'
#!/bin/bash
set -euo pipefail
set -a; source /etc/doppelkopf/keystore.env; set +a
LIVE=/etc/letsencrypt/live/${domain}

openssl pkcs12 -export \
  -in "$LIVE/fullchain.pem" -inkey "$LIVE/privkey.pem" \
  -name doppelkopf -passout env:KEYSTORE_PASSWORD \
  -out /etc/doppelkopf/keystore.p12.tmp
chown root:doppelkopf /etc/doppelkopf/keystore.p12.tmp
chmod 640 /etc/doppelkopf/keystore.p12.tmp
mv /etc/doppelkopf/keystore.p12.tmp /etc/doppelkopf/keystore.p12
systemctl try-restart doppelkopf || true
EOF
chmod 755 /usr/local/bin/make-p12.sh

certbot certonly --standalone --non-interactive --agree-tos \
  --test-cert \
  -m "$EMAIL" -d "$DOMAIN" -d "www.$DOMAIN" \
  --deploy-hook /usr/local/bin/make-p12.sh

systemctl enable --now certbot-renew.timer
