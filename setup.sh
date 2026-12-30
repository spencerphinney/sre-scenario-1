#!/usr/bin/env bash
#
# setup.sh - Provision and run the sre-hello containerized web service on Ubuntu.
# Designed to be idempotent: safe to re-run without duplicating firewall rules
# or failing on an already-existing container.

# Exit on any error (-e), treat unset variables as errors (-u),
# and fail pipelines if any command in the chain fails (-o pipefail).
set -euo pipefail

IMAGE_NAME="sre-hello:v1"
CONTAINER_NAME="sre-hello"
PORT="8080"

# Simple logging helper so output has consistent context without noisy symbols.
log() {
  echo "[$(date -u +'%Y-%m-%dT%H:%M:%SZ')] $*"
}

log "Installing Docker and iptables-persistent..."
sudo apt-get update -y
sudo apt-get install -y docker.io iptables-persistent

log "Enabling Docker daemon on boot..."
# 'enable --now' both starts Docker immediately and registers it with systemd
# so it comes back up automatically after a VM reboot.
sudo systemctl enable --now docker

# Allow the current user to run Docker without sudo on future login sessions.
# '|| true' prevents the script from exiting if the user is already in the group.
sudo usermod -aG docker "$USER" || true

log "Ensuring host firewall allows inbound TCP traffic on port ${PORT}..."
# Check with '-C' first so re-running this script doesn't create duplicate rules.
# Note: OCI also requires a matching ingress rule in the VCN Security List.
if ! sudo iptables -C INPUT -m state --state NEW -p tcp --dport "${PORT}" -j ACCEPT 2>/dev/null; then
  sudo iptables -I INPUT 6 -m state --state NEW -p tcp --dport "${PORT}" -j ACCEPT
  sudo netfilter-persistent save
else
  log "Firewall rule for TCP ${PORT} already exists; skipping."
fi

log "Building Docker image ${IMAGE_NAME}..."
sudo docker build -t "${IMAGE_NAME}" .

log "Replacing existing ${CONTAINER_NAME} container if present..."
sudo docker rm -f "${CONTAINER_NAME}" 2>/dev/null || true

log "Starting ${CONTAINER_NAME} with restart policy 'unless-stopped'..."
# 'unless-stopped' automatically restarts the app after crashes or VM reboots,
# while still respecting an explicit 'docker stop' / 'docker kill' from an operator.
sudo docker run -d \
  --name "${CONTAINER_NAME}" \
  --restart unless-stopped \
  -p "${PORT}:${PORT}" \
  "${IMAGE_NAME}"

log "Waiting for health check on localhost:${PORT}/health..."
sleep 2
if curl -sf "http://localhost:${PORT}/health" > /dev/null; then
  log "Health check passed. ${CONTAINER_NAME} is serving on port ${PORT}."
else
  log "ERROR: Health check failed. Check logs with: sudo docker logs ${CONTAINER_NAME}"
  exit 1
fi