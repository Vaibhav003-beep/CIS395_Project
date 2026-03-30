# Monitoring Stack Deployment Guide

## Table of Contents

1. [Prerequisites and System Requirements](#prerequisites-and-system-requirements)
2. [Level 1: Docker Compose Deployment](#level-1-docker-compose-deployment)
3. [Network Topology](#network-topology)
4. [Storage Strategy](#storage-strategy)
5. [Level 2: Production Hardening with Nginx](#level-2-production-hardening-with-nginx)
6. [Level 3: Kubernetes Migration](#level-3-kubernetes-migration)
7. [Troubleshooting Guide](#troubleshooting-guide)
8. [Verification Checklist](#verification-checklist)

---

## Prerequisites and System Requirements

### Minimum Hardware Requirements

| Component | Requirement | Notes |
|-----------|-------------|-------|
| CPU | 2 cores minimum | 4+ cores recommended for production |
| RAM | 4GB minimum | 8GB+ recommended for high volume metrics |
| Disk Space | 20GB minimum | SSD recommended for Prometheus I/O performance |
| Network | 1Gbps connection | For large distributed deployments |

### Software Requirements

#### For Level 1 (Docker Compose)
```bash
# Docker (20.10+)
docker --version
# Expected: Docker version 20.10.x or higher

# Docker Compose (2.x+)
docker compose version
# Expected: Docker Compose version 2.x.x or higher
```

**Installation:**

For Ubuntu/Debian:
```bash
sudo apt-get update
sudo apt-get install docker.io docker-compose-plugin
sudo usermod -aG docker $USER
```

For macOS:
```bash
brew install docker docker-compose
# Or install Docker Desktop from https://www.docker.com/products/docker-desktop
```

#### For Level 2 (Production Hardening)
All Level 1 requirements plus:
- OpenSSL (for certificate generation): `openssl version`
- curl (for validation): `curl --version`

#### For Level 3 (Kubernetes)
All previous requirements plus:
- **kubectl** (1.20+):
  ```bash
  kubectl version --client
  # Expected: v1.20+
  ```
- **Kubernetes Cluster** (1.20+):
  - Managed service (AWS EKS, GCP GKE, Azure AKS)
  - Self-hosted (kubeadm, kops, Rancher)
  - Local testing (minikube, kind, Docker Desktop)
- **Persistent Volume provisioner** (local storage, network storage, or cloud provider)
- **2GB+ available cluster resources**

### Network Requirements

Ensure the following ports are available:

| Port | Service | Level | Protocol |
|------|---------|-------|----------|
| 80 | HTTP (Nginx redirect) | L2+ | TCP |
| 443 | HTTPS (Nginx/Ingress) | L2+ | TCP |
| 3000 | Grafana | L1+ | TCP |
| 9090 | Prometheus | L1+ | TCP |
| 9093 | Alertmanager | L1+ | TCP |
| 9100 | Node Exporter | L1 (internal only) | TCP |

Check availability:
```bash
netstat -tuln | grep LISTEN
# or on newer systems
ss -tuln | grep LISTEN
```

---

## Level 1: Docker Compose Deployment

### Step 1: Clone the Repository

```bash
# Clone the project repository
git clone <repository-url>
cd Project_janzen/project
```

Verify directory structure:
```bash
ls -la
# Expected output:
# docker/          - Docker Compose configurations
# docs/            - Documentation files
# k8s/             - Kubernetes manifests (for Level 3)
# scripts/         - Utility scripts
# README.md        - Project README
```

### Step 2: Navigate to Docker Directory

```bash
cd docker
ls -la
# Expected files:
# docker-compose.yml    - Main compose configuration
# .env.example          - Example environment variables
# nginx/                - Nginx configuration (for Level 2)
# scripts/              - Docker utility scripts
```

### Step 3: Configure Environment Variables

**Option A: Manual Configuration**

```bash
# Copy the example environment file
cp .env.example .env

# Edit with your preferred editor
nano .env
# or
vim .env
```

**Recommended environment variables (.env):**

```env
# Grafana Configuration
GRAFANA_ADMIN_USER=admin
GRAFANA_ADMIN_PASSWORD=YourVerySecurePassword123!
GRAFANA_PROVISIONING_DASHBOARDS=/etc/grafana/provisioning/dashboards
GRAFANA_PROVISIONING_DATASOURCES=/etc/grafana/provisioning/datasources

# Prometheus Configuration
PROMETHEUS_RETENTION=15d
PROMETHEUS_SCRAPE_INTERVAL=15s
PROMETHEUS_EVALUATION_INTERVAL=15s
PROMETHEUS_STORAGE_PATH=/prometheus

# Alertmanager Configuration
ALERTMANAGER_STORAGE_PATH=/alertmanager
ALERTMANAGER_WEBHOOK_URL=http://localhost:5001/webhook

# Docker Configuration
DOCKER_TIMEZONE=UTC
DOCKER_COMPOSE_PROJECT_NAME=monitoring-stack
```

**Option B: Automated Configuration**

```bash
# Run initialization script
bash scripts/init.sh

# Script will prompt for:
# - Grafana admin password
# - Prometheus retention period
# - Alertmanager webhook URL
# - Timezone preference
```

### Step 4: Deploy Services

```bash
# Start all services in background
docker compose up -d

# Monitor startup process
docker compose logs -f

# Wait for all health checks to pass (1-2 minutes)
```

### Step 5: Verify Deployment

**Check container status:**
```bash
docker compose ps

# Expected output:
# NAME              STATUS              PORTS
# prometheus        Up 1 minute         0.0.0.0:9090->9090/tcp
# grafana           Up 1 minute         0.0.0.0:3000->3000/tcp
# alertmanager      Up 1 minute         0.0.0.0:9093->9093/tcp
# node-exporter     Up 1 minute         9100/tcp
```

**Check container health:**
```bash
# View detailed health status
docker compose ps --format "table {{.Service}}\t{{.Status}}"

# For more details
docker inspect $(docker compose ps -q) | grep -A 5 Health
```

**Test service connectivity:**
```bash
# Prometheus
curl -s http://localhost:9090/api/v1/status/runtimeinfo | jq .

# Grafana
curl -s http://localhost:3000/api/health | jq .

# Alertmanager
curl -s http://localhost:9093/api/v1/status | jq .
```

### Step 6: Access Services

Open your browser and navigate to:

```
Grafana:      http://localhost:3000
Prometheus:   http://localhost:9090
Alertmanager: http://localhost:9093
```

**Grafana Login:**
- Username: `admin`
- Password: (value from `.env` file, default: `password` from .env.example)

### Step 7: Configure Initial Dashboards (Optional)

```bash
# Grafana provisioning - dashboards auto-loaded from directory
# Verify provisioning
curl -s http://localhost:3000/api/datasources | jq .

# Add Prometheus datasource (if not auto-provisioned)
curl -X POST http://localhost:3000/api/datasources \
  -H "Content-Type: application/json" \
  -d '{
    "name": "Prometheus",
    "type": "prometheus",
    "url": "http://prometheus:9090",
    "access": "proxy"
  }'
```

### Startup Troubleshooting

**If containers don't start:**
```bash
# Check Docker daemon
docker ps

# View detailed error logs
docker compose logs

# Check specific service
docker compose logs grafana
docker compose logs prometheus

# Verify port conflicts
sudo netstat -tuln | grep LISTEN
```

**If health checks fail:**
```bash
# Increase health check timeout in docker-compose.yml:
healthcheck:
  test: ["CMD", "curl", "-f", "http://localhost:3000/api/health"]
  interval: 10s
  timeout: 5s
  retries: 5  # Increase from 3 to 5

# Restart with updated config
docker compose up -d
```

---

## Network Topology

### Docker Network Architecture

```
┌─────────────────────────────────────────────────────────────┐
│                    Host Machine                              │
├─────────────────────────────────────────────────────────────┤
│                                                               │
│  ┌─── Frontend Network (bridge) ──────────┐                 │
│  │                                         │                 │
│  │  ┌─────────────────┐                   │                 │
│  │  │     Grafana     │ :3000 ──┐         │                 │
│  │  │  (Dashboard UI) │         │         │                 │
│  │  └─────────────────┘         │         │                 │
│  │                              │         │                 │
│  │                    ┌──────────┤         │                 │
│  │                    │          │         │                 │
│  └────────────────────┼──────────┤─────────┘                 │
│                       │          │                           │
│                   Host Ports:    │                           │
│                   :3000, :9090   │                           │
│                       │          │                           │
│  ┌─── Backend Network (bridge) ──┤──────┐                   │
│  │                              │       │                   │
│  │  ┌──────────────────┐        │       │                   │
│  │  │   Prometheus     │ :9090  │       │                   │
│  │  │  (Time-Series)   │        │       │                   │
│  │  └──────────────────┘        │       │                   │
│  │                              │       │                   │
│  │  ┌──────────────────┐        │       │                   │
│  │  │  Alertmanager    │ :9093  │       │                   │
│  │  │   (Alerts)       │        │       │                   │
│  │  └──────────────────┘        │       │                   │
│  │                              │       │                   │
│  │  ┌──────────────────┐        │       │                   │
│  │  │  Node Exporter   │ :9100  │       │                   │
│  │  │  (Metrics)       │        │       │                   │
│  │  └──────────────────┘        │       │                   │
│  │                              │       │                   │
│  └──────────────────────────────┴───────┘                   │
│                                                               │
└─────────────────────────────────────────────────────────────┘
```

### Network Configuration

**docker-compose.yml snippet:**
```yaml
networks:
  frontend:
    driver: bridge
    ipam:
      config:
        - subnet: 172.20.0.0/16

  backend:
    driver: bridge
    ipam:
      config:
        - subnet: 172.21.0.0/16

services:
  grafana:
    networks:
      frontend:
        ipv4_address: 172.20.0.2
    ports:
      - "3000:3000"

  prometheus:
    networks:
      - backend
      - frontend  # Can scrape from frontend services
    ports:
      - "9090:9090"
    # Scrapes backend services via internal network

  alertmanager:
    networks:
      - backend
    ports:
      - "9093:9093"

  node-exporter:
    networks:
      - backend
    # No port exposure - scraped internally only
```

### Communication Paths

| Source | Destination | Protocol | Purpose |
|--------|-------------|----------|---------|
| Prometheus | Node Exporter | HTTP (localhost:9100) | Metrics scraping |
| Prometheus | Alertmanager | HTTP (alertmanager:9093) | Alert forwarding |
| Grafana | Prometheus | HTTP (prometheus:9090) | Data queries |
| Host | Grafana | HTTP (:3000) | Web UI access |
| Host | Prometheus | HTTP (:9090) | Direct API access |
| Host | Alertmanager | HTTP (:9093) | Alert management UI |

### Benefits of Network Segmentation

- **Security**: Backend services not directly exposed to host network
- **Isolation**: Database and internal services isolated from frontend
- **Scalability**: Easy to add backend services without exposing ports
- **Monitoring**: Clear communication paths for troubleshooting

---

## Storage Strategy

### Persistent Volumes Configuration

**docker-compose.yml volumes:**
```yaml
volumes:
  prometheus_data:
    driver: local
    driver_opts:
      type: none
      o: bind
      device: ./data/prometheus

  grafana_data:
    driver: local
    driver_opts:
      type: none
      o: bind
      device: ./data/grafana

  alertmanager_data:
    driver: local
    driver_opts:
      type: none
      o: bind
      device: ./data/alertmanager

services:
  prometheus:
    volumes:
      - prometheus_data:/prometheus
      - ./prometheus.yml:/etc/prometheus/prometheus.yml

  grafana:
    volumes:
      - grafana_data:/var/lib/grafana
      - ./grafana/provisioning:/etc/grafana/provisioning

  alertmanager:
    volumes:
      - alertmanager_data:/alertmanager
      - ./alertmanager.yml:/etc/alertmanager/alertmanager.yml
```

### Storage Locations

```
project/docker/
├── data/                           # Persistent data directory
│   ├── prometheus/                 # Prometheus time-series data
│   │   └── *.db                   # Time-series blocks
│   ├── grafana/                    # Grafana dashboards and settings
│   │   ├── dashboards/             # Provisioned dashboards
│   │   ├── datasources/            # Datasource configs
│   │   └── plugins/                # Installed plugins
│   └── alertmanager/               # Alertmanager data
│       └── alertmanager.db        # Alert state
├── prometheus.yml                  # Prometheus config
├── alertmanager.yml                # Alertmanager config
└── docker-compose.yml              # Docker Compose definition
```

### Disk Space Management

**Prometheus Data Retention:**
```bash
# Current retention setting (from .env)
PROMETHEUS_RETENTION=15d

# Estimate disk usage
du -sh ./data/prometheus/

# Example calculation:
# - 100 metrics
# - 15-second scrape interval
# - 2-week retention
# = ~50MB per day
# = ~700MB total (at 15d retention)
```

**Cleanup Procedures:**

```bash
# View storage statistics
curl -s http://localhost:9090/api/v1/status/rtsStatus | jq .

# Clean up old data (with downtime)
docker compose stop prometheus
rm -rf ./data/prometheus/wal
docker compose start prometheus

# Monitor disk space growth
watch -n 10 'du -sh ./data/prometheus/'
```

### Backup Strategy

**Daily backup:**
```bash
# Create backup script (backup.sh)
#!/bin/bash
BACKUP_DIR="./backups/$(date +%Y%m%d_%H%M%S)"
mkdir -p "$BACKUP_DIR"

# Backup Prometheus data
cp -r ./data/prometheus "$BACKUP_DIR/"

# Backup configs
cp prometheus.yml alertmanager.yml "$BACKUP_DIR/"

# Backup Grafana
docker compose exec grafana grafana-cli admin export-dashboard > "$BACKUP_DIR/grafana_dashboards.json"

echo "Backup completed: $BACKUP_DIR"
```

**Restore from backup:**
```bash
# Stop services
docker compose down

# Restore data
cp -r backups/<timestamp>/prometheus ./data/

# Restart
docker compose up -d
```

---

## Level 2: Production Hardening with Nginx

### Prerequisites

- Level 1 deployment running
- OpenSSL installed: `openssl version`
- curl installed: `curl --version`

### Step 1: Generate Self-Signed TLS Certificate

```bash
# Navigate to nginx directory
cd docker/nginx

# Generate certificate (valid for 365 days)
openssl req -x509 -newkey rsa:4096 -keyout private.key -out certificate.crt -days 365 -nodes \
  -subj "/C=US/ST=State/L=City/O=Organization/CN=localhost"

# Verify certificate
openssl x509 -in certificate.crt -text -noout

# Check files created
ls -la *.key *.crt
```

### Step 2: Configure Nginx Reverse Proxy

**Create nginx/nginx.conf:**
```nginx
user nginx;
worker_processes auto;
error_log /var/log/nginx/error.log warn;
pid /var/run/nginx.pid;

events {
    worker_connections 1024;
}

http {
    include /etc/nginx/mime.types;
    default_type application/octet-stream;

    log_format main '$remote_addr - $remote_user [$time_local] "$request" '
                    '$status $body_bytes_sent "$http_referer" '
                    '"$http_user_agent" "$http_x_forwarded_for"';

    access_log /var/log/nginx/access.log main;

    sendfile on;
    tcp_nopush on;
    tcp_nodelay on;
    keepalive_timeout 65;
    types_hash_max_size 2048;
    client_max_body_size 50M;

    # Rate limiting
    limit_req_zone $binary_remote_addr zone=api:10m rate=10r/s;
    limit_req_zone $binary_remote_addr zone=web:10m rate=30r/s;

    # Redirect HTTP to HTTPS
    server {
        listen 80;
        server_name _;
        return 301 https://$host$request_uri;
    }

    # HTTPS server with path-based routing
    server {
        listen 443 ssl http2;
        server_name localhost;

        # TLS Configuration
        ssl_certificate /etc/nginx/certs/certificate.crt;
        ssl_certificate_key /etc/nginx/certs/private.key;
        ssl_protocols TLSv1.2 TLSv1.3;
        ssl_ciphers HIGH:!aNULL:!MD5;
        ssl_prefer_server_ciphers on;
        ssl_session_cache shared:SSL:10m;
        ssl_session_timeout 10m;

        # Security Headers
        add_header Strict-Transport-Security "max-age=31536000; includeSubDomains" always;
        add_header X-Frame-Options "DENY" always;
        add_header X-Content-Type-Options "nosniff" always;
        add_header X-XSS-Protection "1; mode=block" always;
        add_header Referrer-Policy "strict-origin-when-cross-origin" always;
        add_header Content-Security-Policy "default-src 'self'; script-src 'self' 'unsafe-inline'; style-src 'self' 'unsafe-inline'; img-src 'self' data: https:;" always;

        # Root location (redirect to Grafana)
        location / {
            return 301 https://$host/grafana/;
        }

        # Grafana
        location /grafana/ {
            limit_req zone=web burst=20 nodelay;
            proxy_pass http://grafana:3000/;
            proxy_http_version 1.1;
            proxy_set_header Upgrade $http_upgrade;
            proxy_set_header Connection "upgrade";
            proxy_set_header Host $host;
            proxy_set_header X-Real-IP $remote_addr;
            proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
            proxy_set_header X-Forwarded-Proto $scheme;
            proxy_cache_bypass $http_upgrade;
        }

        # Prometheus
        location /prometheus/ {
            limit_req zone=api burst=10 nodelay;
            proxy_pass http://prometheus:9090/;
            proxy_http_version 1.1;
            proxy_set_header Host $host;
            proxy_set_header X-Real-IP $remote_addr;
            proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
            proxy_set_header X-Forwarded-Proto $scheme;
        }

        # Alertmanager
        location /alertmanager/ {
            limit_req zone=api burst=10 nodelay;
            proxy_pass http://alertmanager:9093/;
            proxy_http_version 1.1;
            proxy_set_header Host $host;
            proxy_set_header X-Real-IP $remote_addr;
            proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
            proxy_set_header X-Forwarded-Proto $scheme;
        }

        # Deny access to sensitive files
        location ~ /\.hidden {
            deny all;
        }
    }
}
```

### Step 3: Update Docker Compose for Nginx

**Update docker-compose.yml:**
```yaml
services:
  nginx:
    build: ./nginx
    container_name: monitoring-nginx
    restart: always
    networks:
      - frontend
    ports:
      - "80:80"
      - "443:443"
    volumes:
      - ./nginx/nginx.conf:/etc/nginx/nginx.conf:ro
      - ./nginx/certs/certificate.crt:/etc/nginx/certs/certificate.crt:ro
      - ./nginx/certs/private.key:/etc/nginx/certs/private.key:ro
    depends_on:
      - grafana
      - prometheus
      - alertmanager
    healthcheck:
      test: ["CMD", "curl", "-f", "-k", "https://localhost/"]
      interval: 10s
      timeout: 5s
      retries: 3
```

### Step 4: Deploy with Nginx

```bash
# Navigate to docker directory
cd docker

# Rebuild with Nginx
docker compose up --build -d

# Wait for services to start
sleep 10

# Verify Nginx is running
docker compose ps | grep nginx

# Check Nginx logs
docker compose logs nginx
```

### Step 5: Verify TLS Termination

**Test HTTPS endpoints:**
```bash
# Test Grafana endpoint
curl -k https://localhost/grafana/ | head -20

# Expected: HTML response from Grafana login page

# Check HTTP to HTTPS redirect
curl -v http://localhost/ 2>&1 | grep -A 5 "Location"

# Expected: 301 redirect to https://localhost/
```

**Verify TLS certificate:**
```bash
# Check certificate details
openssl s_client -connect localhost:443 -showcerts < /dev/null

# Check certificate validity
curl -k -v https://localhost/ 2>&1 | grep -A 3 "certificate"

# Expected: subject=CN=localhost, issuer=CN=localhost
```

### Step 6: Test Security Headers

```bash
# Check security headers
curl -k -I https://localhost/grafana/

# Expected headers:
# Strict-Transport-Security: max-age=31536000
# X-Frame-Options: DENY
# X-Content-Type-Options: nosniff
# X-XSS-Protection: 1; mode=block
# Content-Security-Policy: ...
```

### Step 7: Access Services via HTTPS

Open browser to:
```
https://localhost/grafana/    (Grafana)
https://localhost/prometheus/ (Prometheus)
https://localhost/alertmanager/ (Alertmanager)
```

**Note:** Browser will show security warning for self-signed certificate. Click "Advanced" and proceed (safe for testing).

### Production TLS Considerations

For production deployment:

1. **Obtain CA-signed certificate:**
   ```bash
   # Using Let's Encrypt with Certbot
   sudo certbot certonly --standalone -d yourdomain.com

   # Certificate location: /etc/letsencrypt/live/yourdomain.com/
   ```

2. **Update nginx.conf with production certificate:**
   ```nginx
   ssl_certificate /etc/letsencrypt/live/yourdomain.com/fullchain.pem;
   ssl_certificate_key /etc/letsencrypt/live/yourdomain.com/privkey.pem;
   ```

3. **Auto-renew certificates:**
   ```bash
   # Add to crontab
   0 0 * * * certbot renew --quiet
   ```

---

## Level 3: Kubernetes Migration

### Prerequisites

- Kubernetes cluster (1.20+) running and accessible
- kubectl configured: `kubectl cluster-info`
- Persistent volume provisioner available
- 2GB+ available cluster resources

### Step 1: Create Monitoring Namespace

```bash
# Apply namespace manifest
kubectl apply -f k8s/base/namespace.yaml

# Verify namespace created
kubectl get namespace monitoring

# Expected output:
# NAME          STATUS   AGE
# monitoring    Active   2s

# Set default namespace (optional)
kubectl config set-context --current --namespace=monitoring
```

**k8s/base/namespace.yaml content:**
```yaml
apiVersion: v1
kind: Namespace
metadata:
  name: monitoring
  labels:
    name: monitoring
```

### Step 2: Create Secrets for Sensitive Data

```bash
# Encode Grafana password in base64
echo -n 'YourSecurePassword123!' | base64
# Output: WW91clNlY3VyZVBhc3N3b3JkMTIzIQ==

# Create k8s/secrets.yaml
cat > k8s/secrets.yaml << 'EOF'
apiVersion: v1
kind: Secret
metadata:
  name: monitoring-secrets
  namespace: monitoring
type: Opaque
data:
  # base64 encoded: admin
  grafana-admin-user: YWRtaW4=
  # base64 encoded: (your password)
  grafana-admin-password: WW91clNlY3VyZVBhc3N3b3JkMTIzIQ==
  # base64 encoded: monitoring-stack
  alertmanager-webhook-url: bW9uaXRvcmluZy1zdGFjaw==
EOF

# Apply secrets
kubectl apply -f k8s/secrets.yaml

# Verify secrets created
kubectl get secrets -n monitoring

# Expected output:
# NAME                   TYPE     DATA   AGE
# monitoring-secrets     Opaque   3      5s
```

### Step 3: Create ConfigMaps

**k8s/base/configmap-prometheus.yaml:**
```yaml
apiVersion: v1
kind: ConfigMap
metadata:
  name: prometheus-config
  namespace: monitoring
data:
  prometheus.yml: |
    global:
      scrape_interval: 15s
      evaluation_interval: 15s
      external_labels:
        cluster: 'kubernetes'

    scrape_configs:
      - job_name: 'prometheus'
        static_configs:
          - targets: ['localhost:9090']

      - job_name: 'kubernetes-nodes'
        kubernetes_sd_configs:
          - role: node

      - job_name: 'node-exporter'
        kubernetes_sd_configs:
          - role: endpoints
        relabel_configs:
          - source_labels: [__meta_kubernetes_endpoints_name]
            regex: 'node-exporter'
            action: keep
```

**k8s/base/configmap-alertmanager.yaml:**
```yaml
apiVersion: v1
kind: ConfigMap
metadata:
  name: alertmanager-config
  namespace: monitoring
data:
  alertmanager.yml: |
    global:
      resolve_timeout: 5m

    route:
      group_by: ['alertname', 'cluster']
      group_wait: 10s
      group_interval: 10s
      repeat_interval: 12h
      receiver: 'default'

    receivers:
      - name: 'default'
        webhook_configs:
          - url: 'http://alertmanager-webhook:5001/webhook'
```

Apply ConfigMaps:
```bash
kubectl apply -f k8s/base/configmap-prometheus.yaml
kubectl apply -f k8s/base/configmap-alertmanager.yaml

# Verify
kubectl get configmaps -n monitoring
```

### Step 4: Create Deployments

**k8s/base/deployment-prometheus.yaml:**
```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: prometheus
  namespace: monitoring
spec:
  replicas: 1
  selector:
    matchLabels:
      app: prometheus
  template:
    metadata:
      labels:
        app: prometheus
    spec:
      serviceAccountName: prometheus
      containers:
      - name: prometheus
        image: prom/prometheus:latest
        ports:
        - containerPort: 9090
        volumeMounts:
        - name: prometheus-config
          mountPath: /etc/prometheus
        - name: prometheus-data
          mountPath: /prometheus
        resources:
          requests:
            cpu: 100m
            memory: 256Mi
          limits:
            cpu: 500m
            memory: 1Gi
        livenessProbe:
          httpGet:
            path: /-/healthy
            port: 9090
          initialDelaySeconds: 30
          periodSeconds: 10
        readinessProbe:
          httpGet:
            path: /-/ready
            port: 9090
          initialDelaySeconds: 10
          periodSeconds: 5
      volumes:
      - name: prometheus-config
        configMap:
          name: prometheus-config
      - name: prometheus-data
        persistentVolumeClaim:
          claimName: prometheus-pvc
```

**k8s/base/deployment-grafana.yaml:**
```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: grafana
  namespace: monitoring
spec:
  replicas: 1
  selector:
    matchLabels:
      app: grafana
  template:
    metadata:
      labels:
        app: grafana
    spec:
      containers:
      - name: grafana
        image: grafana/grafana:latest
        ports:
        - containerPort: 3000
        env:
        - name: GF_SECURITY_ADMIN_USER
          valueFrom:
            secretKeyRef:
              name: monitoring-secrets
              key: grafana-admin-user
        - name: GF_SECURITY_ADMIN_PASSWORD
          valueFrom:
            secretKeyRef:
              name: monitoring-secrets
              key: grafana-admin-password
        - name: GF_INSTALL_PLUGINS
          value: "grafana-piechart-panel"
        volumeMounts:
        - name: grafana-data
          mountPath: /var/lib/grafana
        - name: grafana-provisioning
          mountPath: /etc/grafana/provisioning
        resources:
          requests:
            cpu: 100m
            memory: 128Mi
          limits:
            cpu: 500m
            memory: 512Mi
        livenessProbe:
          httpGet:
            path: /api/health
            port: 3000
          initialDelaySeconds: 30
          periodSeconds: 10
        readinessProbe:
          httpGet:
            path: /api/health
            port: 3000
          initialDelaySeconds: 10
          periodSeconds: 5
      volumes:
      - name: grafana-data
        persistentVolumeClaim:
          claimName: grafana-pvc
      - name: grafana-provisioning
        configMap:
          name: grafana-provisioning
```

**k8s/base/deployment-alertmanager.yaml:**
```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: alertmanager
  namespace: monitoring
spec:
  replicas: 1
  selector:
    matchLabels:
      app: alertmanager
  template:
    metadata:
      labels:
        app: alertmanager
    spec:
      containers:
      - name: alertmanager
        image: prom/alertmanager:latest
        ports:
        - containerPort: 9093
        volumeMounts:
        - name: alertmanager-config
          mountPath: /etc/alertmanager
        - name: alertmanager-data
          mountPath: /alertmanager
        resources:
          requests:
            cpu: 50m
            memory: 64Mi
          limits:
            cpu: 200m
            memory: 256Mi
        livenessProbe:
          httpGet:
            path: /-/healthy
            port: 9093
          initialDelaySeconds: 30
          periodSeconds: 10
        readinessProbe:
          httpGet:
            path: /-/ready
            port: 9093
          initialDelaySeconds: 10
          periodSeconds: 5
      volumes:
      - name: alertmanager-config
        configMap:
          name: alertmanager-config
      - name: alertmanager-data
        persistentVolumeClaim:
          claimName: alertmanager-pvc
```

Apply deployments:
```bash
kubectl apply -f k8s/base/deployment-prometheus.yaml
kubectl apply -f k8s/base/deployment-grafana.yaml
kubectl apply -f k8s/base/deployment-alertmanager.yaml

# Monitor rollout
kubectl rollout status deployment/prometheus -n monitoring
kubectl rollout status deployment/grafana -n monitoring
kubectl rollout status deployment/alertmanager -n monitoring
```

### Step 5: Create Services

**k8s/base/service-prometheus.yaml:**
```yaml
apiVersion: v1
kind: Service
metadata:
  name: prometheus
  namespace: monitoring
  labels:
    app: prometheus
spec:
  type: NodePort
  ports:
  - port: 9090
    targetPort: 9090
    nodePort: 30090
  selector:
    app: prometheus
```

**k8s/base/service-grafana.yaml:**
```yaml
apiVersion: v1
kind: Service
metadata:
  name: grafana
  namespace: monitoring
  labels:
    app: grafana
spec:
  type: NodePort
  ports:
  - port: 3000
    targetPort: 3000
    nodePort: 30030
  selector:
    app: grafana
```

**k8s/base/service-alertmanager.yaml:**
```yaml
apiVersion: v1
kind: Service
metadata:
  name: alertmanager
  namespace: monitoring
  labels:
    app: alertmanager
spec:
  type: NodePort
  ports:
  - port: 9093
    targetPort: 9093
    nodePort: 30093
  selector:
    app: alertmanager
```

Apply services:
```bash
kubectl apply -f k8s/base/service-prometheus.yaml
kubectl apply -f k8s/base/service-grafana.yaml
kubectl apply -f k8s/base/service-alertmanager.yaml

# List services
kubectl get svc -n monitoring

# Expected output:
# NAME              TYPE       CLUSTER-IP      EXTERNAL-IP   PORT(S)           AGE
# prometheus        NodePort   10.0.100.50     <none>        9090:30090/TCP    10s
# grafana           NodePort   10.0.100.51     <none>        3000:30030/TCP    10s
# alertmanager      NodePort   10.0.100.52     <none>        9093:30093/TCP    10s
```

### Step 6: Create Persistent Volume Claims

**k8s/base/pvc-prometheus.yaml:**
```yaml
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: prometheus-pvc
  namespace: monitoring
spec:
  accessModes:
    - ReadWriteOnce
  resources:
    requests:
      storage: 10Gi
```

**k8s/base/pvc-grafana.yaml:**
```yaml
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: grafana-pvc
  namespace: monitoring
spec:
  accessModes:
    - ReadWriteOnce
  resources:
    requests:
      storage: 2Gi
```

**k8s/base/pvc-alertmanager.yaml:**
```yaml
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: alertmanager-pvc
  namespace: monitoring
spec:
  accessModes:
    - ReadWriteOnce
  resources:
    requests:
      storage: 1Gi
```

Apply PVCs:
```bash
kubectl apply -f k8s/base/pvc-prometheus.yaml
kubectl apply -f k8s/base/pvc-grafana.yaml
kubectl apply -f k8s/base/pvc-alertmanager.yaml

# Verify PVCs bound
kubectl get pvc -n monitoring

# Expected output:
# NAME                  STATUS   VOLUME                                     CAPACITY   ACCESS MODES   STORAGECLASS
# prometheus-pvc        Bound    pvc-xxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx      10Gi       RWO            standard
# grafana-pvc           Bound    pvc-xxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx      2Gi        RWO            standard
# alertmanager-pvc      Bound    pvc-xxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx      1Gi        RWO            standard
```

### Step 7: Create DaemonSet for Node Exporter

**k8s/base/daemonset-node-exporter.yaml:**
```yaml
apiVersion: apps/v1
kind: DaemonSet
metadata:
  name: node-exporter
  namespace: monitoring
spec:
  selector:
    matchLabels:
      app: node-exporter
  template:
    metadata:
      labels:
        app: node-exporter
    spec:
      hostNetwork: true
      hostPID: true
      containers:
      - name: node-exporter
        image: prom/node-exporter:latest
        ports:
        - containerPort: 9100
        args:
          - --path.procfs=/host/proc
          - --path.rootfs=/rootfs
          - --path.sysfs=/host/sys
          - --collector.filesystem.mount-points-exclude=^/(sys|proc|dev|host|etc)($$|/)
        volumeMounts:
        - name: proc
          mountPath: /host/proc
          readOnly: true
        - name: sys
          mountPath: /host/sys
          readOnly: true
        - name: rootfs
          mountPath: /rootfs
          readOnly: true
        resources:
          requests:
            cpu: 50m
            memory: 32Mi
          limits:
            cpu: 100m
            memory: 64Mi
      volumes:
      - name: proc
        hostPath:
          path: /proc
      - name: sys
        hostPath:
          path: /sys
      - name: rootfs
        hostPath:
          path: /
```

Apply DaemonSet:
```bash
kubectl apply -f k8s/base/daemonset-node-exporter.yaml

# Verify DaemonSet
kubectl get daemonset -n monitoring

# Expected: node-exporter running on all nodes
kubectl get pods -n monitoring -l app=node-exporter
```

### Step 8: Verify Full Deployment

```bash
# Check all pods
kubectl get pods -n monitoring

# Expected output:
# NAME                            READY   STATUS    RESTARTS   AGE
# prometheus-xxxx-xxxx            1/1     Running   0          2m
# grafana-xxxx-xxxx               1/1     Running   0          2m
# alertmanager-xxxx-xxxx          1/1     Running   0          2m
# node-exporter-xxxx              1/1     Running   0          2m
# node-exporter-yyyy              1/1     Running   0          2m
# (one node-exporter per node)

# Check services
kubectl get svc -n monitoring

# Check persistent volumes
kubectl get pvc -n monitoring
```

### Step 9: Access Services

```bash
# Get node IP
NODE_IP=$(kubectl get nodes -o jsonpath='{.items[0].status.addresses[?(@.type=="ExternalIP")].address}')
# Or for local clusters without ExternalIP:
NODE_IP=$(kubectl get nodes -o jsonpath='{.items[0].status.addresses[?(@.type=="InternalIP")].address}')

# Access services
echo "Grafana:      http://$NODE_IP:30030"
echo "Prometheus:   http://$NODE_IP:30090"
echo "Alertmanager: http://$NODE_IP:30093"
```

---

## Troubleshooting Guide

### Docker Compose Issues

#### Containers Not Starting

**Symptom:** `docker compose ps` shows containers exited

**Solutions:**
```bash
# Check logs
docker compose logs <service-name>

# Common causes and fixes:
# 1. Port already in use
sudo lsof -i :3000
# Kill conflicting process or change port in docker-compose.yml

# 2. Missing .env file
ls -la .env
cp .env.example .env

# 3. Permission issues on volumes
ls -la data/
sudo chown -R $USER:$USER data/

# 4. Out of disk space
df -h
# Free up space if < 1GB available
```

#### Health Checks Failing

**Symptom:** `docker compose ps` shows "unhealthy"

**Solutions:**
```bash
# Increase health check timeout
# Edit docker-compose.yml:
healthcheck:
  test: ["CMD", "curl", "-f", "http://localhost:3000/api/health"]
  interval: 10s
  timeout: 10s  # Increase from 5s
  retries: 5

# Restart service
docker compose up -d grafana

# Check service logs
docker compose logs grafana
```

#### Prometheus Not Scraping Metrics

**Symptom:** Prometheus targets show "DOWN"

**Solutions:**
```bash
# Check Prometheus config
curl -s http://localhost:9090/api/v1/targets | jq '.data.activeTargets'

# Verify network connectivity
docker compose exec prometheus ping node-exporter
docker compose exec prometheus curl http://node-exporter:9100/metrics | head

# Check scrape configuration
curl -s http://localhost:9090/api/v1/label/job/values | jq '.'
```

### Kubernetes Issues

#### Pods Not Starting

**Symptom:** `kubectl get pods -n monitoring` shows "Pending" or "ImagePullBackOff"

**Solutions:**
```bash
# Describe pod for details
kubectl describe pod <pod-name> -n monitoring

# Check PVC status
kubectl get pvc -n monitoring

# If PVC pending, check persistent volumes
kubectl get pv
# May need to create PVs manually or enable dynamic provisioning

# Check image availability
kubectl get pods -n monitoring -o wide
# Verify image pull errors in Events
```

#### Service Not Accessible

**Symptom:** Cannot connect to NodePort service

**Solutions:**
```bash
# Check service endpoints
kubectl get endpoints -n monitoring

# Verify pod is running
kubectl get pods -n monitoring -l app=grafana

# Test internal connectivity
kubectl exec -it <prometheus-pod> -n monitoring -- curl http://grafana:3000/api/health

# Check node port
kubectl get svc grafana -n monitoring
netstat -tuln | grep 30030

# Verify firewall
sudo ufw status
sudo ufw allow 30030/tcp
```

#### Persistent Volume Not Binding

**Symptom:** PVC shows "Pending"

**Solutions:**
```bash
# Check available storage classes
kubectl get storageclass

# For local testing, create local PV manually
cat > local-pv.yaml << EOF
apiVersion: v1
kind: PersistentVolume
metadata:
  name: prometheus-pv
spec:
  capacity:
    storage: 10Gi
  accessModes:
    - ReadWriteOnce
  hostPath:
    path: "/mnt/data/prometheus"
EOF

kubectl apply -f local-pv.yaml

# Verify PVC now binds
kubectl get pvc -n monitoring
```

### Network Connectivity Issues

#### Docker Compose Services Can't Communicate

**Symptom:** "Connection refused" errors in logs

**Solutions:**
```bash
# Verify networks exist
docker network ls | grep monitoring

# Check network connectivity
docker compose exec prometheus ping grafana

# Inspect network
docker network inspect monitoring_backend
docker network inspect monitoring_frontend

# Rebuild networks if corrupted
docker compose down
docker network prune
docker compose up -d
```

#### Kubernetes Service Discovery Not Working

**Symptom:** Prometheus shows targets as "DOWN"

**Solutions:**
```bash
# Test DNS resolution within cluster
kubectl exec -it <prometheus-pod> -n monitoring -- nslookup grafana
kubectl exec -it <prometheus-pod> -n monitoring -- nslookup grafana.monitoring.svc.cluster.local

# Check DNS service
kubectl get svc -n kube-system | grep dns

# Verify service selector matches pod labels
kubectl get pods -n monitoring --show-labels
kubectl get svc -n monitoring -o yaml
```

### TLS/HTTPS Issues (Level 2)

#### Browser Shows Security Warning

**Expected behavior** for self-signed certificates. For testing:
1. Click "Advanced"
2. Click "Proceed to localhost (unsafe)"

**For production:** Use CA-signed certificates from Let's Encrypt.

#### Certificate Expiration

**Solutions:**
```bash
# Check certificate expiry
openssl x509 -in nginx/certs/certificate.crt -noout -enddate

# Regenerate if expired
openssl req -x509 -newkey rsa:4096 -keyout nginx/certs/private.key \
  -out nginx/certs/certificate.crt -days 365 -nodes \
  -subj "/C=US/ST=State/L=City/O=Organization/CN=localhost"

# Restart Nginx
docker compose restart nginx
```

### Performance Issues

#### High CPU Usage

**Solutions:**
```bash
# Check which container consuming CPU
docker stats

# For Prometheus:
# - Reduce scrape frequency: PROMETHEUS_SCRAPE_INTERVAL=30s
# - Reduce retention: PROMETHEUS_RETENTION=7d

# For Grafana:
# - Disable unused plugins
# - Optimize dashboard queries

# Restart affected service
docker compose restart prometheus
```

#### Disk Space Full

**Solutions:**
```bash
# Check disk usage
df -h

# Prometheus cleanup
docker compose exec prometheus promtool query instant 'up' --no-headers | wc -l
# If high, reduce retention or increase disk

# Clean docker cache
docker system prune -a

# Clear old backups
rm -rf backups/*_old
```

---

## Verification Checklist

### Level 1 Deployment Verification

- [ ] All containers running: `docker compose ps` shows all services "Up"
- [ ] Health checks passing: No "unhealthy" services
- [ ] Grafana accessible: `curl http://localhost:3000` returns 200
- [ ] Prometheus accessible: `curl http://localhost:9090` returns 200
- [ ] Alertmanager accessible: `curl http://localhost:9093` returns 200
- [ ] Prometheus targets up: Visit http://localhost:9090/targets
- [ ] Grafana dashboard loads: Login and view default dashboards
- [ ] Persistent volumes created: `ls -la data/` shows prometheus/, grafana/, alertmanager/
- [ ] Network isolation verified: `docker network ls` shows frontend and backend
- [ ] Resource limits applied: `docker inspect` shows memory/cpu limits

### Level 2 Production Hardening Verification

- [ ] HTTP redirects to HTTPS: `curl -v http://localhost/` shows 301
- [ ] TLS certificate valid: `openssl s_client -connect localhost:443` shows cert details
- [ ] Security headers present: `curl -I https://localhost/grafana/` shows security headers
- [ ] Path-based routing works:
  - [ ] `curl -k https://localhost/grafana/` returns Grafana UI
  - [ ] `curl -k https://localhost/prometheus/` returns Prometheus UI
  - [ ] `curl -k https://localhost/alertmanager/` returns Alertmanager UI
- [ ] Secrets in .env: `.env` file exists and contains passwords
- [ ] docker-compose.yml uses secret variables
- [ ] Backup script functional: `bash scripts/backup.sh` creates backup directory
- [ ] Nginx logs accessible: `docker compose logs nginx` shows access logs

### Level 3 Kubernetes Verification

- [ ] Namespace created: `kubectl get ns monitoring` shows "Active"
- [ ] Secrets configured: `kubectl get secrets -n monitoring` shows monitoring-secrets
- [ ] ConfigMaps created: `kubectl get configmaps -n monitoring` shows prometheus-config, etc.
- [ ] All pods running: `kubectl get pods -n monitoring` shows all Running/Ready
- [ ] Services available: `kubectl get svc -n monitoring` shows all services
- [ ] PVCs bound: `kubectl get pvc -n monitoring` shows all Bound
- [ ] DaemonSet running: `kubectl get ds -n monitoring` shows node-exporter on all nodes
- [ ] NodePort accessible:
  - [ ] `curl http://$NODE_IP:30030` returns Grafana (may need login redirect)
  - [ ] `curl http://$NODE_IP:30090` returns Prometheus API response
  - [ ] `curl http://$NODE_IP:30093` returns Alertmanager API response
- [ ] Prometheus targets up: Visit http://$NODE_IP:30090/targets
- [ ] Pod logs clean: `kubectl logs -n monitoring <pod>` shows no error lines
- [ ] Resource requests/limits set: `kubectl describe pod -n monitoring <pod>` shows resources
- [ ] Probes configured: `kubectl describe pod -n monitoring <pod>` shows liveness/readiness probes

### Cross-Level Verification

- [ ] Data persistence across restarts:
  - [ ] Docker: `docker compose down && docker compose up -d` preserves Grafana dashboards
  - [ ] Kubernetes: `kubectl delete pod <pod> -n monitoring` recreates pod with persistent data
- [ ] Metrics collection working: Prometheus scrape targets show "UP"
- [ ] Alerts configured: Alertmanager shows alert routes
- [ ] No error logs: No ERROR or CRITICAL lines in service logs
- [ ] Memory usage stable: `docker stats` or `kubectl top pod` shows stable memory
- [ ] Network connectivity verified between all services
- [ ] Documentation accessible: `README.md` and `docs/` directory present

---

**Document Version:** 1.0
**Last Updated:** 2024
**Deployment Scenarios:** Docker Compose (L1), Production Hardening (L2), Kubernetes (L3)
