#!/bin/bash
set -euo pipefail
DOMAIN=${domain}
EMAIL=${email}
REPO_URL=${repo_url}

dnf install -y certbot openssl

# user the app will run as
useradd --system --create-home --home-dir /opt/doppelkopf doppelkopf || true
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
LIVE=/etc/letsencrypt/live/www.${domain}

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
  -m "$EMAIL" -d "www.$DOMAIN" \
  --deploy-hook /usr/local/bin/make-p12.sh

systemctl enable --now certbot-renew.timer

# Java, git, Clojure CLI
dnf install -y java-21-amazon-corretto-headless git
curl -L -o /tmp/linux-install.sh https://github.com/clojure/brew-install/releases/latest/download/linux-install.sh
bash /tmp/linux-install.sh


sysctl -w net.ipv4.ip_unprivileged_port_start=443
sudo -u doppelkopf git clone ${repo_url} /opt/doppelkopf/app
sudo -H -u doppelkopf bash -c '
  cd /opt/doppelkopf/app || exit 1
  set -a; source /etc/doppelkopf/keystore.env; set +a
  nohup /usr/local/bin/clojure -X TMMaximize8.core/run :production? true \
    > /opt/doppelkopf/app.log 2>&1 &
'
export HOME=/root
set -a; source /etc/doppelkopf/keystore.env; set +a