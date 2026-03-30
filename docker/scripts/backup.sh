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
BACKUP_BASE_DIR="${PROJECT_ROOT}/backups"
BACKUP_RETENTION_DAYS=7
BACKUP_RETENTION_COUNT=7
LOG_FILE="${BACKUP_BASE_DIR}/backup.log"

# Ensure backup directory exists
mkdir -p "${BACKUP_BASE_DIR}"

# Helper functions
log_info() {
    local timestamp=$(date '+%Y-%m-%d %H:%M:%S')
    echo -e "${BLUE}[${timestamp}]${NC} [INFO] $*" | tee -a "${LOG_FILE}"
}

log_success() {
    local timestamp=$(date '+%Y-%m-%d %H:%M:%S')
    echo -e "${GREEN}[${timestamp}]${NC} [SUCCESS] $*" | tee -a "${LOG_FILE}"
}

log_warning() {
    local timestamp=$(date '+%Y-%m-%d %H:%M:%S')
    echo -e "${YELLOW}[${timestamp}]${NC} [WARNING] $*" | tee -a "${LOG_FILE}"
}

log_error() {
    local timestamp=$(date '+%Y-%m-%d %H:%M:%S')
    echo -e "${RED}[${timestamp}]${NC} [ERROR] $*" | tee -a "${LOG_FILE}" >&2
}

# Check if Docker Compose is running
check_docker_running() {
    log_info "Checking if Docker Compose services are running..."
    if ! docker compose -f "${PROJECT_ROOT}/docker-compose.yml" ps --services --filter "status=running" &> /dev/null; then
        log_error "Docker Compose services are not running. Start services with: docker compose up -d"
        exit 1
    fi
    log_success "Docker Compose services are running"
}

# Create timestamped backup directory
create_backup_directory() {
    local timestamp=$(date '+%Y%m%d_%H%M%S')
    local backup_dir="${BACKUP_BASE_DIR}/backup_${timestamp}"

    mkdir -p "${backup_dir}"
    echo "${backup_dir}"
}

# Backup Prometheus data volume
backup_prometheus() {
    local backup_dir=$1
    local container_name="prometheus"

    log_info "Backing up Prometheus data volume..."

    if ! docker compose -f "${PROJECT_ROOT}/docker-compose.yml" ps ${container_name} --services 2>/dev/null | grep -q ${container_name}; then
        log_warning "Prometheus container not found. Skipping Prometheus backup."
        return
    fi

    local prometheus_backup_dir="${backup_dir}/prometheus"
    mkdir -p "${prometheus_backup_dir}"

    if docker cp ${container_name}:/prometheus "${prometheus_backup_dir}/" 2>/dev/null; then
        log_success "Prometheus data backed up to ${prometheus_backup_dir}"
    else
        log_warning "Could not backup Prometheus using docker cp. Attempting volume backup..."
        if [ -d "${PROJECT_ROOT}/data/prometheus" ]; then
            cp -r "${PROJECT_ROOT}/data/prometheus" "${prometheus_backup_dir}/" || log_warning "Failed to backup Prometheus data directory"
        fi
    fi
}

# Backup Grafana data volume
backup_grafana() {
    local backup_dir=$1
    local container_name="grafana"

    log_info "Backing up Grafana data volume..."

    if ! docker compose -f "${PROJECT_ROOT}/docker-compose.yml" ps ${container_name} --services 2>/dev/null | grep -q ${container_name}; then
        log_warning "Grafana container not found. Skipping Grafana backup."
        return
    fi

    local grafana_backup_dir="${backup_dir}/grafana"
    mkdir -p "${grafana_backup_dir}"

    if docker cp ${container_name}:/var/lib/grafana "${grafana_backup_dir}/" 2>/dev/null; then
        log_success "Grafana data backed up to ${grafana_backup_dir}"
    else
        log_warning "Could not backup Grafana using docker cp. Attempting volume backup..."
        if [ -d "${PROJECT_ROOT}/data/grafana" ]; then
            cp -r "${PROJECT_ROOT}/data/grafana" "${grafana_backup_dir}/" || log_warning "Failed to backup Grafana data directory"
        fi
    fi
}

# Backup Alertmanager data volume
backup_alertmanager() {
    local backup_dir=$1
    local container_name="alertmanager"

    log_info "Backing up Alertmanager data volume..."

    if ! docker compose -f "${PROJECT_ROOT}/docker-compose.yml" ps ${container_name} --services 2>/dev/null | grep -q ${container_name}; then
        log_warning "Alertmanager container not found. Skipping Alertmanager backup."
        return
    fi

    local alertmanager_backup_dir="${backup_dir}/alertmanager"
    mkdir -p "${alertmanager_backup_dir}"

    if docker cp ${container_name}:/alertmanager "${alertmanager_backup_dir}/" 2>/dev/null; then
        log_success "Alertmanager data backed up to ${alertmanager_backup_dir}"
    else
        log_warning "Could not backup Alertmanager using docker cp. Attempting volume backup..."
        if [ -d "${PROJECT_ROOT}/data/alertmanager" ]; then
            cp -r "${PROJECT_ROOT}/data/alertmanager" "${alertmanager_backup_dir}/" || log_warning "Failed to backup Alertmanager data directory"
        fi
    fi
}

# Backup configuration files
backup_configs() {
    local backup_dir=$1

    log_info "Backing up configuration files..."

    local config_backup_dir="${backup_dir}/configs"
    mkdir -p "${config_backup_dir}"

    # List of configuration files/directories to backup
    local config_paths=(
        ".env"
        "docker-compose.yml"
        "nginx/nginx.conf"
        "config/prometheus.yml"
        "config/alertmanager.yml"
        "config/grafana/"
    )

    for config_path in "${config_paths[@]}"; do
        local full_path="${PROJECT_ROOT}/${config_path}"

        if [ -f "${full_path}" ]; then
            cp "${full_path}" "${config_backup_dir}/" 2>/dev/null && \
                log_success "Backed up config: ${config_path}" || \
                log_warning "Failed to backup config: ${config_path}"
        elif [ -d "${full_path}" ]; then
            cp -r "${full_path}" "${config_backup_dir}/" 2>/dev/null && \
                log_success "Backed up config directory: ${config_path}" || \
                log_warning "Failed to backup config directory: ${config_path}"
        fi
    done

    log_success "Configuration files backed up to ${config_backup_dir}"
}

# Calculate backup size
get_backup_size() {
    local backup_dir=$1
    if [ -d "${backup_dir}" ]; then
        du -sh "${backup_dir}" | awk '{print $1}'
    else
        echo "0B"
    fi
}

# Create backup metadata file
create_metadata() {
    local backup_dir=$1
    local metadata_file="${backup_dir}/backup.metadata"

    cat > "${metadata_file}" << EOF
Backup Timestamp: $(date '+%Y-%m-%d %H:%M:%S')
Backup Date (ISO): $(date -u '+%Y-%m-%dT%H:%M:%SZ')
Project Root: ${PROJECT_ROOT}
Backup Size: $(get_backup_size "${backup_dir}")
Docker Compose Version: $(docker compose version 2>/dev/null || echo "N/A")
Docker Version: $(docker --version 2>/dev/null || echo "N/A")
Hostname: $(hostname)
EOF

    log_success "Backup metadata created"
}

# Rotate old backups (keep last N backups)
rotate_backups() {
    log_info "Rotating backups (keeping last ${BACKUP_RETENTION_COUNT})..."

    local backup_count=$(find "${BACKUP_BASE_DIR}" -maxdepth 1 -type d -name "backup_*" | wc -l)

    if [ ${backup_count} -gt ${BACKUP_RETENTION_COUNT} ]; then
        local excess=$((backup_count - BACKUP_RETENTION_COUNT))
        log_info "Found ${backup_count} backups, removing ${excess} oldest backups..."

        find "${BACKUP_BASE_DIR}" -maxdepth 1 -type d -name "backup_*" -printf '%T+ %p\n' | \
            sort | head -n ${excess} | awk '{print $2}' | \
            while read old_backup; do
                if rm -rf "${old_backup}"; then
                    log_success "Removed old backup: $(basename "${old_backup}")"
                else
                    log_warning "Failed to remove backup: ${old_backup}"
                fi
            done
    else
        log_info "Backup count (${backup_count}) is within retention limit (${BACKUP_RETENTION_COUNT})"
    fi
}

# Print backup summary
print_summary() {
    local backup_dir=$1
    local backup_size=$(get_backup_size "${backup_dir}")

    echo ""
    echo -e "${BLUE}╔════════════════════════════════════════╗${NC}"
    echo -e "${BLUE}║     Backup Completed Successfully       ║${NC}"
    echo -e "${BLUE}╚════════════════════════════════════════╝${NC}"
    echo ""
    echo -e "${GREEN}Backup Location:${NC} ${backup_dir}"
    echo -e "${GREEN}Backup Size:${NC} ${backup_size}"
    echo -e "${GREEN}Backup Date:${NC} $(date '+%Y-%m-%d %H:%M:%S')"
    echo ""
}

# Main execution
main() {
    log_info "Starting backup process..."
    log_info "Backup destination: ${BACKUP_BASE_DIR}"
    echo ""

    check_docker_running

    local backup_dir=$(create_backup_directory)
    log_success "Created backup directory: ${backup_dir}"

    backup_prometheus "${backup_dir}"
    backup_grafana "${backup_dir}"
    backup_alertmanager "${backup_dir}"
    backup_configs "${backup_dir}"
    create_metadata "${backup_dir}"

    rotate_backups

    print_summary "${backup_dir}"
    log_success "Backup process completed successfully!"
}

# Run main function
main "$@"
