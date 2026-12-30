# OCI SRE Demo: Self-Healing Containerized Web Service

A minimal Python HTTP service running in Docker on an Oracle Cloud Infrastructure (OCI) Ubuntu 24.04 VM. The setup focuses on repeatable provisioning, layered firewall rules, and automatic recovery from both process crashes and VM reboots.

## Stack and Environment

- **Cloud:** Oracle Cloud Infrastructure (OCI)
- **VM:** `sre-demo-vm` (Ubuntu 24.04 Minimal)
- **Container:** `sre-hello` built from `sre-hello:v1` (`python:3.12-slim`)
- **Restart Policy:** `--restart unless-stopped`
- **Networking:** TCP port `8080` open in both the OCI VCN Security List and host `iptables` (persisted with `netfilter-persistent`)

## Repository Layout

- `app.py` — Lightweight HTTP server exposing `/` and `/health`
- `Dockerfile` — Builds the `python:3.12-slim` image
- `setup.sh` — Idempotent script to install Docker, configure host `iptables`, build the image, and start the container
- `.dockerignore` / `.gitignore` — Excludes local artifacts, Git metadata, and key files

## Setup on a Fresh VM

1. In the OCI Console, ensure the subnet's Security List allows ingress **TCP `8080`** from `0.0.0.0/0`.
2. Clone the repo and run the setup script:

```bash
git clone <YOUR_REPO_URL>
cd sre-demo
./setup.sh
```

`setup.sh` checks for an existing `iptables` rule before adding one and replaces any previous `sre-hello` container, so it is safe to re-run.

## Verification

### Endpoints

- `GET /` returns `200 OK` with `Hello World from OCI SRE Demo!`
- `GET /health` returns `200 OK` with `{"status": "ok"}`

### Process Crash Recovery

Using `docker kill` with `--restart unless-stopped` is treated by Docker as an operator-initiated stop, so the container stays down. To simulate an unexpected application crash instead, `SIGKILL` was sent directly to the container's host PID:

```bash
PID=$(docker inspect -f '{{.State.Pid}}' sre-hello)
sudo kill -9 $PID
sleep 2
docker ps
docker inspect -f '{{.RestartCount}}' sre-hello
curl -i http://localhost:8080/health
```

**Recorded output (Dec 29, 2026 UTC):**

- **Run 1 (`02:49:10 GMT`):** Killed PID `4174` — container returned to `Up 1 second`, `RestartCount: 1`, `HTTP/1.0 200 OK` (`{"status": "ok"}`)
- **Run 2 (`02:49:20 GMT`):** Killed PID `4305` — container returned to `Up 1 second`, `RestartCount: 2`, `HTTP/1.0 200 OK` (`{"status": "ok"}`)

### VM Reboot Recovery

Ran `sudo reboot` on `sre-demo-vm`. After reconnecting, confirmed the Docker daemon (enabled via `systemd`) and the `sre-hello` container started automatically, with `http://localhost:8080/health` returning `200 OK`.

## Operational Notes

- **SSH key hygiene:** Private (`.key`) and public (`.pub`) keys are stored outside the repository with `chmod 400` permissions and excluded via `.gitignore` and `.dockerignore`.
- **Two-layer firewall:** Traffic on port `8080` requires both the OCI Security List rule and the host `iptables` rule; forgetting either one blocks external requests.
- **Instance lifecycle:** Use **Stop** in the OCI Console to pause compute billing while preserving disk state between sessions. Use **Terminate** for full teardown.