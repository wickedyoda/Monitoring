# Getting Started

## 1. Prerequisites

- Docker Engine 24+ with the Compose plugin (`docker compose version`)
- A host with ~2 GB RAM free for the core stack
- Reachability from this host to every machine whose `node_exporter` you will scrape
  (TCP 9100), and from Prometheus to the probe targets

## 2. Configure

```bash
cp .env.example .env
```

Set at minimum:

- `GRAFANA_ADMIN_PASSWORD`
- `INFLUXDB_ADMIN_PASSWORD` and `INFLUXDB_TOKEN` (only with the `metrics` profile)
- `ALERT_WEBHOOK_URL` (anything that accepts a JSON POST)

Generate a strong InfluxDB token instead of inventing one:

```bash
docker compose --profile metrics up -d influxdb
docker exec influxdb influx auth create \
  --org "$INFLUXDB_ORG" --write-bucket "$INFLUXDB_BUCKET" \
  --description "telegraf + custom writers"
# copy the token into .env as INFLUXDB_TOKEN, then recreate telegraf
```

## 3. Declare targets

```bash
cp prometheus/targets/nodes.yml.example prometheus/targets/nodes.yml
cp prometheus/targets/blackbox.yml.example prometheus/targets/blackbox.yml
```

`nodes.yml` is a list of `host:9100` entries with optional labels. `blackbox.yml` is a
list of URLs or `host:port` strings. Both are re-read automatically; no reload needed.

## 4. Start

```bash
docker compose up -d
docker compose ps
```

Expected: `prometheus`, `alertmanager`, `node_exporter`, `blackbox_exporter`, `loki`,
`promtail`, `grafana` all `running` / `healthy`.

## 5. Verify

```bash
curl -s localhost:9090/-/ready                  # Prometheus is ready
curl -s localhost:9090/api/v1/targets | jq '.data.activeTargets[] | {job: .labels.job, health}'
curl -s localhost:9093/-/ready                  # Alertmanager is ready
curl -s localhost:3100/ready                    # Loki is ready
curl -s localhost:9115/probe?target=https://example.com\&module=http_2xx | head
```

In Grafana, open **Nodes — overview**: the panels should populate within one or two
scrape intervals (15s). If a panel is empty, check the target's health on
<http://localhost:9090/targets> first — an empty panel is almost always a failed scrape.

## 6. Add a monitored host

1. Install `node_exporter` on the host (package, container, or binary).
2. Verify it answers: `curl -s http://<host>:9100/metrics | head`.
3. Add `<host>:9100` to `prometheus/targets/nodes.yml`.
4. Within 15s the host appears in Prometheus and in the dashboard's *Node* selector.

## Common first-run problems

| Symptom | Cause |
|---|---|
| Target `DOWN` with "connection refused" | exporter not running, or bound to `127.0.0.1` only |
| Target `DOWN` with "context deadline exceeded" | firewall between Prometheus and the exporter |
| Grafana shows "datasource not found" | Grafana started before provisioning was mounted; `docker compose restart grafana` |
| Loki has no entries | Promtail cannot read `/var/log` (permissions) or the journal socket is missing |
| Alertmanager sends nothing | `ALERT_WEBHOOK_URL` unset, or no rule has fired — check `/alerts` in the Alertmanager UI |

## Upgrading

Versions are pinned in `.env`. Change a version, then:

```bash
docker compose pull
docker compose up -d
```

Read the upstream release notes for Prometheus and Loki major versions: both have
migrated storage formats across majors (Prometheus v3, Loki schema v13).
