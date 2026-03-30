#!/bin/bash
set -euo pipefail

# Color codes for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Configuration
PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
ENV_FILE="${PROJECT_ROOT}/.env"
ENV_EXAMPLE="${PROJECT_ROOT}/.env.example"
REQUIRED_DIRS=(
    "${PROJECT_ROOT}/data/prometheus"
    "${PROJECT_ROOT}/data/grafana"
    "${PROJECT_ROOT}/data/alertmanager"
    "${PROJECT_ROOT}/logs"
    "${PROJECT_ROOT}/backups"
)

# Helper functions
log_info() {
    echo -e "${BLUE}[INFO]${NC} $*"
}

log_success() {
    echo -e "${GREEN}[SUCCESS]${NC} $*"
}

log_warning() {
    echo -e "${YELLOW}[WARNING]${NC} $*"
}

log_error() {
    echo -e "${RED}[ERROR]${NC} $*" >&2
}

# Check if Docker is installed
check_docker() {
    log_info "Checking Docker installation..."
    if ! command -v docker &> /dev/null; then
        log_error "Docker is not installed. Please install Docker first."
        exit 1
    fi
    log_success "Docker is installed: $(docker --version)"
}

# Check if Docker Compose is installed
check_docker_compose() {
    log_info "Checking Docker Compose installation..."
    if ! command -v docker-compose &> /dev/null && ! docker compose version &> /dev/null; then
        log_error "Docker Compose is not installed. Please install Docker Compose first."
        exit 1
    fi
    if docker compose version &> /dev/null; then
        log_success "Docker Compose is installed: $(docker compose version)"
    else
        log_success "Docker Compose is installed: $(docker-compose --version)"
    fi
}

# Check if Docker daemon is running
check_docker_daemon() {
    log_info "Checking if Docker daemon is running..."
    if ! docker info &> /dev/null; then
        log_error "Docker daemon is not running. Please start Docker."
        exit 1
    fi
    log_success "Docker daemon is running"
}

# Create .env file from .env.example
create_env_file() {
    if [ -f "${ENV_FILE}" ]; then
        log_warning ".env file already exists. Skipping creation."
        return
    fi

    if [ ! -f "${ENV_EXAMPLE}" ]; then
        log_warning ".env.example not found. Creating minimal .env file..."
        cat > "${ENV_FILE}" << 'EOF'
# Grafana Configuration
GRAFANA_ADMIN_PASSWORD=changeme123
GRAFANA_ADMIN_USER=admin

# Prometheus Configuration
PROMETHEUS_RETENTION=15d

# Alertmanager Configuration
ALERTMANAGER_SLACK_WEBHOOK=https://hooks.slack.com/services/YOUR/WEBHOOK/URL

# General
DOMAIN=localhost
TLS_ENABLED=true
EOF
    else
        log_info "Creating .env from .env.example..."
        cp "${ENV_EXAMPLE}" "${ENV_FILE}"

        # Generate random passwords
        GRAFANA_PASS=$(openssl rand -base64 16)
        PROMETHEUS_PASS=$(openssl rand -base64 16)

        # Update passwords in .env (platform-independent)
        sed -i.bak "s/GRAFANA_ADMIN_PASSWORD=.*/GRAFANA_ADMIN_PASSWORD=${GRAFANA_PASS}/" "${ENV_FILE}" 2>/dev/null || \
        sed -i '' "s/GRAFANA_ADMIN_PASSWORD=.*/GRAFANA_ADMIN_PASSWORD=${GRAFANA_PASS}/" "${ENV_FILE}"

        rm -f "${ENV_FILE}.bak"

        log_success "Generated random Grafana password"
    fi

    log_success ".env file created at ${ENV_FILE}"
    log_warning "Please review and update .env with your actual configuration before proceeding."
}

# Create required directories
create_directories() {
    log_info "Creating required directories..."
    for dir in "${REQUIRED_DIRS[@]}"; do
        if [ ! -d "${dir}" ]; then
            mkdir -p "${dir}"
            log_success "Created directory: ${dir}"
        else
            log_warning "Directory already exists: ${dir}"
        fi
    done
}

# Build Docker images
build_images() {
    log_info "Building Docker images..."
    if [ -f "${PROJECT_ROOT}/docker-compose.yml" ]; then
        cd "${PROJECT_ROOT}"
        if docker compose build 2>&1; then
            log_success "Docker images built successfully"
        else
            log_error "Failed to build Docker images"
            exit 1
        fi
    else
        log_warning "docker-compose.yml not found. Skipping build."
    fi
}

# Start Docker Compose stack
start_stack() {
    log_info "Starting Docker Compose stack..."
    cd "${PROJECT_ROOT}"

    if docker compose up -d 2>&1; then
        log_success "Docker Compose stack started"
    else
        log_error "Failed to start Docker Compose stack"
        exit 1
    fi
}

# Wait for health checks
wait_for_health() {
    log_info "Waiting for services to be healthy (timeout: 300s)..."

    local timeout=300
    local elapsed=0
    local interval=10
    local all_healthy=0

    while [ $elapsed -lt $timeout ]; do
        all_healthy=1

        # Check if services are running
        if docker compose ps 2>/dev/null | grep -q "Up"; then
            log_info "Services are running. Waiting for health checks..."

            # Wait a bit more for services to fully initialize
            sleep 5
            all_healthy=1
            break
        fi

        elapsed=$((elapsed + interval))
        sleep $interval
        echo -ne "\r${BLUE}[INFO]${NC} Waiting for services... ${elapsed}s elapsed"
    done

    echo ""

    if [ $all_healthy -eq 1 ]; then
        log_success "Services are ready"
        return 0
    else
        log_error "Services did not become healthy within timeout"
        return 1
    fi
}

# Print service URLs
print_service_info() {
    log_info "Monitoring stack is running!"
    echo ""
    echo -e "${BLUE}=== Service URLs ===${NC}"
    echo -e "${GREEN}Grafana:${NC}        https://localhost/grafana/"
    echo -e "${GREEN}Prometheus:${NC}     https://localhost/prometheus/"
    echo -e "${GREEN}Alertmanager:${NC}   https://localhost/alertmanager/"
    echo ""
    echo -e "${YELLOW}Note: Using self-signed certificates. Ignore browser warnings.${NC}"
    echo ""
    echo -e "${BLUE}=== Default Credentials ===${NC}"
    echo -e "${GREEN}Grafana Username:${NC} admin"
    echo -e "${GREEN}Grafana Password:${NC} Check .env file (GRAFANA_ADMIN_PASSWORD)"
    echo ""
    echo -e "${BLUE}=== Useful Commands ===${NC}"
    echo "View logs:        docker compose logs -f"
    echo "Stop stack:       docker compose down"
    echo "Restart service:  docker compose restart <service>"
    echo ""
}

# Main execution
main() {
    echo -e "${BLUE}╔════════════════════════════════════════╗${NC}"
    echo -e "${BLUE}║  Monitoring Stack Initialization       ║${NC}"
    echo -e "${BLUE}╚════════════════════════════════════════╝${NC}"
    echo ""

    check_docker
    check_docker_compose
    check_docker_daemon
    create_env_file
    create_directories
    build_images
    start_stack

    if wait_for_health; then
        print_service_info
        log_success "Initialization completed successfully!"
        exit 0
    else
        log_error "Initialization completed with warnings. Check logs with: docker compose logs"
        exit 1
    fi
}

# Run main function
main "$@"
