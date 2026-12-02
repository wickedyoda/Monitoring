# Homelab Monitoring Stack

A self-hosted monitoring stack in Docker Compose: metrics, logs, synthetic probes,
dashboards and alerting — plus an optional InfluxDB/Telegraf path for host and UPS
telemetry.

Everything site-specific lives in `.env` and in two small target files. No hostnames,
addresses, domains or credentials are committed.

## What runs

| Layer | Component | Port | Profile |
|---|---|---|---|
| Metrics | Prometheus | 9090 | core |
| Alerting | Alertmanager | 9093 | core |
| Host metrics | node_exporter | 9100 | core |
| Synthetic probes | blackbox_exporter | 9115 | core |
| Logs | Loki | 3100 | core |
| Log shipping | Promtail | — | core |
| Dashboards | Grafana | 3000 | core |
| Time series (push) | InfluxDB v2 | 8086 | `metrics` |
| Metrics agent | Telegraf | — | `metrics` |
| Database metrics | mysqld_exporter | 9104 | `db` |
| Status page | Uptime Kuma | 3001 | `status` |
| Speed tests | Speedtest Tracker | 8288 | `speedtest` |
| Central syslog | rsyslog (built locally) | 514/udp+tcp | `syslog` |

## Architecture

```
                       ┌───────────────────────────────┐
   node_exporter  ◄────┤  Prometheus  ──►  Alertmanager │──► webhook / email
   blackbox       ◄────┤      │                        │
   mysqld_exporter◄────┘      ▼                        │
                        ┌──────────┐    ┌───────────────┴──┐
                        │ Grafana  │◄───┤ Loki  ◄── Promtail│
                        └────┬─────┘    └──────────────────┘
                             │
                        ┌────▼─────┐    ┌──────────┐
                        │ InfluxDB │◄───┤ Telegraf │
                        └──────────┘    └──────────┘
```

Prometheus pulls; InfluxDB/Telegraf is the push path used for anything that is not
scrapable (UPS telemetry, custom scripts, one-off measurements). Grafana reads all
three backends.

## Quick start

```bash
git clone https://github.com/<your-account>/Monitoring.git
cd Monitoring

cp .env.example .env            # fill in the values
cp prometheus/targets/nodes.yml.example    prometheus/targets/nodes.yml
cp prometheus/targets/blackbox.yml.example prometheus/targets/blackbox.yml
$EDITOR prometheus/targets/*.yml           # your hosts and URLs

docker compose up -d                       # core stack
docker compose --profile metrics up -d     # + InfluxDB/Telegraf
```

Grafana: <http://localhost:3000> — credentials from `.env`.

## Configuration

All values are environment variables; see [`.env.example`](.env.example).

| Variable | Purpose |
|---|---|
| `BIND_ADDRESS` | Interface for published ports. Default `127.0.0.1`; never expose directly to the internet |
| `TZ`, `PUID`, `PGID` | Timezone and file ownership |
| `GRAFANA_ADMIN_USER` / `GRAFANA_ADMIN_PASSWORD` | Grafana login |
| `INFLUXDB_*` | InfluxDB org/bucket/token; the token is used by Telegraf and custom writers |
| `MYSQL_EXPORTER_DSN` | `user:password@tcp(host:3306)/` for mysqld_exporter — use a read-only monitoring user |
| `ALERT_WEBHOOK_URL`, `ALERT_EMAIL_TO`, `SMTP_*` | Alertmanager receivers |
| `UPSD_*` | Optional NUT server for UPS metrics |
| `SPEEDTEST_APP_KEY` | Speedtest Tracker application key |

Prometheus scrape targets are **not** in `.env`: they live in
`prometheus/targets/nodes.yml` and `prometheus/targets/blackbox.yml`, which Prometheus
re-reads automatically (file-based service discovery). Reloading Prometheus is not
required to add a host.

## Keeping secrets out of the repo

- `.env` is ignored by `.gitignore`; only `.env.example` is committed.
- `prometheus/targets/*.yml` and `promtail/positions/` are ignored, so real addresses
  never land in a commit.
- No credential is written into a compose file or a config file — Alertmanager and
  Telegraf both receive theirs from the environment (`--config.expand-env=true` and
  `${VAR}` interpolation respectively).
- Grafana datasource provisioning reads the InfluxDB token from the environment via
  `${INFLUXDB_TOKEN}`.

## Documentation

- [docs/STACK.md](docs/STACK.md) — components, data flow, retention, sizing
- [docs/GETTING_STARTED.md](docs/GETTING_STARTED.md) — install, first targets, verification
- [docs/ALERTING.md](docs/ALERTING.md) — rules, routing, receivers, inhibition
- [docs/METRICS.md](docs/METRICS.md) — InfluxDB/Telegraf, custom metric writers

## Operations

```bash
docker compose ps
docker compose logs -f prometheus alertmanager
curl -s localhost:9090/-/ready
curl -s localhost:9093/-/ready
curl -s localhost:3100/ready
```

Prometheus hot-reload (config only):

```bash
curl -X POST http://localhost:9090/-/reload
```

## License

GPLv3 — see [LICENSE](LICENSE).
