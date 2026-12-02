# Alerting

## Path

```
prometheus/rules/*.yml  ──►  Prometheus (evaluation_interval 15s)
                                  │  fires
                                  ▼
                            Alertmanager  ──►  webhook (all)
                                              └►  email (critical only)
```

Rules live in [`prometheus/rules/`](../prometheus/rules). Adding a file there is enough
— Prometheus loads `/etc/prometheus/rules/*.yml` at start. To pick up a change without a
restart:

```bash
curl -X POST http://localhost:9090/-/reload     # requires --web.enable-lifecycle
```

## Shipped rules

| Alert | Condition | For | Severity |
|---|---|---|---|
| `NodeDown` | `up{job="node"} == 0` | 3m | critical |
| `NodeHighCPU` | CPU busy > 85% | 15m | warning |
| `NodeHighMemory` | memory used > 90% | 10m | warning |
| `NodeDiskFillingUp` | filesystem < 15% free | 15m | warning |
| `NodeDiskWillFillIn4Hours` | `predict_linear(...6h, 4h) < 0` | 30m | critical |
| `NodeRebooted` | uptime < 10m | 1m | info |
| `NodeSwapInUse` | swap used > 0 | 30m | warning |
| `EndpointDown` | `probe_success == 0` | 5m | critical |
| `EndpointSlow` | `probe_duration_seconds > 2` | 15m | warning |
| `TargetDown` | any `up == 0` | 5m | warning |
| `SystemdUnitFailed` | `node_systemd_unit_state{state="failed"} == 1` | 5m | warning |

Every `for:` duration is deliberate. A rule without `for:` pages on a single scrape and
will wake you for a container restart; start every new rule at 5m unless there is a
reason not to.

## Routing

[`alertmanager/alertmanager.yml`](../alertmanager/alertmanager.yml) groups by
`alertname` and `instance`:

- `critical` — webhook + email, first group after 10s, repeat hourly
- `warning` / `default` — webhook, repeat every 4h
- `info` — webhook, repeat daily

`inhibit_rules` suppress the noise that follows a real failure: a down node silences its
own CPU/memory/disk alerts, and a failed probe silences the latency alert for the same
target.

## Receivers

Alertmanager runs with `--config.expand-env=true`, so every value in the config comes
from `.env`:

```yaml
receivers:
  - name: default
    webhook_configs:
      - url: "${ALERT_WEBHOOK_URL}"
        send_resolved: true
```

That URL can point at a chat relay (Slack, Discord, ntfy, Gotify) or at a small shim.
Alertmanager's payload is documented at
<https://prometheus.io/docs/alerting/latest/configuration/#webhook_config>; the useful
fields are `status`, `alerts[].labels`, `alerts[].annotations` and
`alerts[].startsAt`.

Email uses the SMTP block at the top of the same file.

## Writing a rule

```yaml
- alert: ContainerRestartLoop
  expr: increase(container_start_time_seconds[1h]) > 3
  for: 10m
  labels:
    severity: warning
  annotations:
    summary: "{{ $labels.name }} keeps restarting"
    description: "{{ $value | printf \"%.0f\" }} restarts in the last hour."
```

Check an expression before committing it: paste it into the Prometheus expression
browser (<http://localhost:9090/graph>) and confirm it returns what you expect **and**
what its `absent()` behaviour is. A rule that never fires because the series does not
exist is worse than no rule.

## Testing delivery

```bash
# fire a synthetic alert straight at Alertmanager
curl -X POST localhost:9093/api/v2/alerts -H 'Content-Type: application/json' -d '[{
  "labels": {"alertname": "TestAlert", "severity": "warning", "instance": "test"},
  "annotations": {"summary": "synthetic test"}
}]'
```

Then check <http://localhost:9093> — the alert should be grouped and delivered within
`group_wait`. Stop it with:

```bash
curl -X POST localhost:9093/api/v2/alerts -H 'Content-Type: application/json' -d '[{
  "labels": {"alertname": "TestAlert", "severity": "warning", "instance": "test"},
  "endsAt": "'"$(date -u -d '+1 minute' +%Y-%m-%dT%H:%M:%SZ)"'"
}]'
```

## Silencing

Silences are the right answer to "I know, I'm working on it" — not disabling a rule:

```bash
amtool silence add alertname=NodeDiskFillingUp --duration=2h --comment="replacing disk"
```

Keep the duration short. A silence with no end date is a rule deletion with extra steps.
