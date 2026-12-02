# Stack Architecture

## Components

### Collection

**node_exporter** (`network_mode: host`, `pid: host`) reads the host's `/proc`, `/sys`
and root filesystem through `/hostfs`. It exposes CPU, memory, disk, filesystem,
network and load metrics on `:9100`.

**blackbox_exporter** answers Prometheus probes (`/probe?target=…&module=…`). Modules
in [`blackbox/blackbox.yml`](../blackbox/blackbox.yml) cover HTTP, TCP, ICMP, DNS and
an SSH-banner check. Modules are cheap to add; a probe costs one scrape.

**mysqld_exporter** (profile `db`) connects with `MYSQL_EXPORTER_DSN` and exposes
`mysql_*` metrics on `:9104`.

**Telegraf** (profile `metrics`) pushes host, container and UPS metrics into InfluxDB
every 10 seconds. It is the path for anything Prometheus cannot scrape.

### Storage

**Prometheus** keeps its own TSDB for `PROMETHEUS_RETENTION` (default 30d) in the
`prometheus_data` volume. It evaluates rules every 15s and fires to Alertmanager.

**InfluxDB v2** stores Telegraf's measurements in one bucket with a retention policy.
Measurements are cheap to add and do not require a restart of anything.

**Loki** stores logs as compressed chunks on the local filesystem with 30-day
retention enforced by its compactor.

### Presentation

**Grafana** is provisioned from `grafana/provisioning`: datasources (Prometheus
default, Loki, InfluxDB) and dashboards staged from
`grafana/provisioning/dashboards/json`. Provisioned dashboards can still be edited in
the UI; edits are not written back to disk.

**Uptime Kuma** (profile `status`) is a separate status page for humans. It duplicates
some blackbox coverage on purpose: one answers "is it up right now" for people, the
other drives alerting and history for machines.

### Alerting

**Alertmanager** receives alerts from Prometheus, groups them by `alertname` +
`instance`, inhibits related noise (a down node suppresses its own CPU/disk alerts),
and delivers to a webhook and optionally email.

### Logs

**Promtail** reads the systemd journal, `/var/log/*.log`, and container logs discovered
through the Docker socket, labels them, and pushes to Loki.

**rsyslog** (profile `syslog`) is a central collector for devices that only speak
syslog — routers, switches, appliances. It writes one file per sending hostname plus a
combined log.

## Data flow

```
scrape (pull)        node_exporter ─┐
                     blackbox      ─┼─► Prometheus ─► rules ─► Alertmanager ─► webhook/email
                     mysqld_exp    ─┘        │
                                              ▼
                                           Grafana
                                              ▲
push                 Telegraf ─► InfluxDB ─────┤
                     Promtail ─► Loki ─────────┘
```

## Ports and exposure

Every published port defaults to `${BIND_ADDRESS}` = `127.0.0.1`. The stack is meant to
sit behind a reverse proxy (with TLS and auth) or a VPN. Only the syslog listener
defaults to `0.0.0.0`, because routers must reach it — bind it to a LAN interface and
firewall it.

`node_exporter` uses host networking because it must see the host's interfaces and
mounts; it publishes nothing.

## Resource expectations

For a household-sized estate (tens of hosts, tens of containers):

| Service | Typical memory | Typical disk |
|---|---|---|
| Prometheus | 300–800 MB | ~1–2 GB / 30d per 50 series-heavy targets |
| Loki | 150–300 MB | depends on log volume; 30d retention |
| Grafana | 150–250 MB | < 100 MB |
| InfluxDB | 200–400 MB | ~1 GB / 30d at 10s resolution |
| Others | < 100 MB each | negligible |

Prometheus disk grows with **series count**, not sample rate alone. Keep label
cardinality low: never put a request ID, container ID or user value in a label.
