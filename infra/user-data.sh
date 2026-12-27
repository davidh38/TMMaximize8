#!/bin/bash
set -euo pipefail
DOMAIN=${domain}
EMAIL=${email}
REPO_URL=${repo_url}
KC_VERSION=26.8.3
KC_PORT=8443
KC_URL=https://$DOMAIN:$KC_PORT
REALM=doppelkopf
CLIENT_ID=doppelkopf-web
DB_PASS=$(openssl rand -hex 24)
ADMIN_PASS=$(openssl rand -hex 16)
KEYCLOAK_CLIENT_SECRET=$(openssl rand -hex 32)

# 1. Programs
dnf install -y certbot openssl git unzip java-21-amazon-corretto-headless postgresql18-server
curl -fL -o /tmp/linux-install.sh https://github.com/clojure/brew-install/releases/latest/download/linux-install.sh
bash /tmp/linux-install.sh

# 2. Users (both must exist before certbot runs)
useradd --system --create-home --home-dir /opt/doppelkopf doppelkopf || true
useradd --system --shell /sbin/nologin keycloak || true

# 3. Keystore password for Jetty
mkdir -p /etc/doppelkopf
if [ ! -f /etc/doppelkopf/keystore.env ]; then
  echo "KEYSTORE_PASSWORD=$(openssl rand -hex 24)" > /etc/doppelkopf/keystore.env
fi
chown root:doppelkopf /etc/doppelkopf/keystore.env
chmod 640 /etc/doppelkopf/keystore.env

# 4. Certbot runs this after every issue/renewal
cat > /usr/local/bin/make-p12.sh <<'EOF'
#!/bin/bash
set -euo pipefail
set -a; source /etc/doppelkopf/keystore.env; set +a
LIVE=/etc/letsencrypt/live/${domain}

# Keycloak reads the .pem files directly
chgrp -R keycloak /etc/letsencrypt/live /etc/letsencrypt/archive
chmod -R g+rX /etc/letsencrypt/live /etc/letsencrypt/archive

# Jetty needs a .p12 file
openssl pkcs12 -export \
  -in "$LIVE/fullchain.pem" -inkey "$LIVE/privkey.pem" \
  -name doppelkopf -passout env:KEYSTORE_PASSWORD \
  -out /etc/doppelkopf/keystore.p12.tmp
chown root:doppelkopf /etc/doppelkopf/keystore.p12.tmp
chmod 640 /etc/doppelkopf/keystore.p12.tmp
mv /etc/doppelkopf/keystore.p12.tmp /etc/doppelkopf/keystore.p12
EOF
chmod 755 /usr/local/bin/make-p12.sh

# 5. Certificate
certbot certonly --standalone --non-interactive --agree-tos \
  -m "$EMAIL" -d "$DOMAIN" \
  --deploy-hook /usr/local/bin/make-p12.sh
systemctl enable --now certbot-renew.timer

# 6. Download the app (started in step 12)
sysctl -w net.ipv4.ip_unprivileged_port_start=443
sudo -H -u doppelkopf git clone "$REPO_URL" /opt/doppelkopf/app

# 7. Postgres and the Keycloak database
cd /tmp
postgresql-setup --initdb
sed -i 's/ident$/scram-sha-256/' /var/lib/pgsql/data/pg_hba.conf
systemctl enable --now postgresql
sudo -u postgres psql -c "CREATE USER keycloak WITH PASSWORD '$DB_PASS'"
sudo -u postgres psql -c "CREATE DATABASE keycloak OWNER keycloak"

# 8. Keycloak
curl -fLO https://github.com/keycloak/keycloak/releases/download/$KC_VERSION/keycloak-$KC_VERSION.zip
unzip -q keycloak-$KC_VERSION.zip -d /opt
mv /opt/keycloak-$KC_VERSION /opt/keycloak
cat >> /opt/keycloak/conf/keycloak.conf <<EOF

db=postgres
db-url=jdbc:postgresql://localhost:5432/keycloak
db-username=keycloak
hostname=$KC_URL
https-port=$KC_PORT
https-certificate-file=/etc/letsencrypt/live/$DOMAIN/fullchain.pem
https-certificate-key-file=/etc/letsencrypt/live/$DOMAIN/privkey.pem
EOF
chown -R keycloak: /opt/keycloak

# 9. Keycloak passwords
install -o root -g keycloak -m 640 /dev/null /etc/keycloak.env
cat > /etc/keycloak.env <<EOF
KC_DB_PASSWORD=$DB_PASS
KC_BOOTSTRAP_ADMIN_USERNAME=admin
KC_BOOTSTRAP_ADMIN_PASSWORD=$ADMIN_PASS
EOF

# 10. Start Keycloak
sudo -H -u keycloak bash -c '
  cd /opt/keycloak || exit 1
  set -a; source /etc/keycloak.env; set +a
  nohup bin/kc.sh start --verbose > /opt/keycloak/keycloak.log 2>&1 &
'

# 11. Wait for Keycloak, then create the realm and client
KCADM=/opt/keycloak/bin/kcadm.sh
for i in {1..60}; do
  $KCADM config credentials --server "$KC_URL" --realm master \
    --user admin --password "$ADMIN_PASS" && break
  sleep 5
done

$KCADM create realms -s realm="$REALM" -s enabled=true \
  -s registrationAllowed=true -s resetPasswordAllowed=true \
  -s verifyEmail=true

get_param() {
  aws ssm get-parameter --region eu-central-1 --name "$1" \
    --with-decryption --query Parameter.Value --output text
}

SMTP_USER=$(get_param /doppelkopf/smtp-user)
SMTP_PASS=$(get_param /doppelkopf/smtp-password)

$KCADM update "realms/$REALM" -s "smtpServer={
  \"from\":\"noreply@doppelkopf.me\",
  \"host\":\"email-smtp.eu-central-1.amazonaws.com\",
  \"port\":\"587\", \"starttls\":\"true\", \"auth\":\"true\",
  \"user\":\"$SMTP_USER\", \"password\":\"$SMTP_PASS\"}"

$KCADM create clients -r "$REALM" \
  -s clientId="$CLIENT_ID" \
  -s publicClient=false \
  -s directAccessGrantsEnabled=false \
  -s secret="$KEYCLOAK_CLIENT_SECRET" \
  -s "redirectUris=[\"https://$DOMAIN/callback\"]" \
  -s "attributes={\"post.logout.redirect.uris\":\"https://$DOMAIN/\"}"

# 12. Start the app last
install -o root -g doppelkopf -m 640 /dev/null /etc/doppelkopf/app.env
cat > /etc/doppelkopf/app.env <<EOF
APP_URL=https://$DOMAIN
KEYCLOAK_ISSUER=$KC_URL/realms/$REALM
KEYCLOAK_CLIENT_ID=$CLIENT_ID
KEYCLOAK_CLIENT_SECRET=$KEYCLOAK_CLIENT_SECRET
EOF

sudo -H -u doppelkopf bash -c '
  cd /opt/doppelkopf/app || exit 1
  set -a
  source /etc/doppelkopf/keystore.env
  source /etc/doppelkopf/app.env
  set +a
  nohup /usr/local/bin/clojure -X TMMaximize8.core/run :production? true \
    > /opt/doppelkopf/app.log 2>&1 &
'