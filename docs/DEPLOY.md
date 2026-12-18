# Deploying to an Oracle Cloud Always Free VM

You'll have one always-on server at `https://<name>.duckdns.org`. It serves the web app and the sync API, with free HTTPS from Caddy. Budget about an hour the first time.

## 1. Create the VM

1. Sign up at cloud.oracle.com. A card is needed to verify identity, and Always Free resources are never charged.
2. **Compute → Instances → Create instance**
   - Image: **Ubuntu 24.04**.
   - Shape: **Ampere (VM.Standard.A1.Flex)**, 1 OCPU, 6 GB RAM (inside the free allowance).
   - Add your SSH public key (`ssh-keygen -t ed25519` on the laptop if you don't have one).
3. Note the **public IP address**.
4. Open the web ports. Under **Networking → Virtual cloud networks → your VCN → Security lists → Default**, add ingress rules for TCP **80** and **443** from `0.0.0.0/0`.

## 2. Free domain name

1. Sign in at duckdns.org, create a subdomain (e.g. `mypdfs`) and point it at the VM's public IP.

## 3. Prepare the server

```sh
ssh ubuntu@<public-ip>

# Oracle's Ubuntu image also blocks ports in iptables. Open 80/443 there too:
sudo iptables -I INPUT 6 -p tcp --dport 80 -j ACCEPT
sudo iptables -I INPUT 6 -p tcp --dport 443 -j ACCEPT
sudo apt-get install -y iptables-persistent && sudo netfilter-persistent save

# Node 26 (needed for built-in SQLite and running TypeScript directly)
curl -fsSL https://deb.nodesource.com/setup_26.x | sudo -E bash -
sudo apt-get install -y nodejs git
sudo corepack enable pnpm || sudo npm install -g pnpm

# Caddy (HTTPS web server)
sudo apt-get install -y caddy
```

## 4. Install the app

```sh
sudo useradd --system --home /opt/pdf-sync pdfsync
sudo git clone <your repo URL> /opt/pdf-sync     # or copy it up with scp/rsync
cd /opt/pdf-sync
sudo pnpm install --frozen-lockfile
sudo pnpm --filter web build

cd apps/server
sudo cp .env.example .env
sudo sed -i "s/^TOKEN=.*/TOKEN=$(openssl rand -hex 32)/" .env
sudo mkdir -p data && sudo chown -R pdfsync: data .env && sudo chmod 600 .env
sudo grep TOKEN .env          # copy this token: each device needs it once
```

## 5. Run it

```sh
sudo cp /opt/pdf-sync/deploy/pdf-sync.service /etc/systemd/system/
sudo systemctl enable --now pdf-sync
curl -s localhost:3000/api/health          # {"ok":true}

echo 'DOMAIN=mypdfs.duckdns.org' | sudo tee -a /etc/default/caddy
sudo cp /opt/pdf-sync/deploy/Caddyfile /etc/caddy/Caddyfile
sudo systemctl restart caddy
```

Open `https://mypdfs.duckdns.org`, go to **Settings**, leave the server address empty, paste the token, and save. The Android app will use the full address and the same token.

## 6. Daily backups

```sh
sudo crontab -e
# add:
30 3 * * * DATA_DIR=/opt/pdf-sync/apps/server/data /opt/pdf-sync/deploy/backup.sh >> /var/log/pdf-sync-backup.log 2>&1
```

Snapshots stay on the same VM, which protects against mistakes but not against losing the VM. Now and then, copy one to the laptop:
`rsync -a ubuntu@<public-ip>:/var/backups/pdf-sync/ ./pdf-sync-backups/`

## Updating

```sh
cd /opt/pdf-sync && sudo git pull && sudo pnpm install --frozen-lockfile && sudo pnpm --filter web build
sudo systemctl restart pdf-sync
```
