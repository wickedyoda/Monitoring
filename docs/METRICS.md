# Metrics beyond Prometheus: InfluxDB + Telegraf

Prometheus scrapes what can be scraped. InfluxDB exists for everything else: values
pushed on a schedule, UPS telemetry, script output, and one-off measurements that gain
context over time.

## Turn it on

```bash
docker compose --profile metrics up -d
docker compose ps influxdb telegraf
```

Telegraf writes to the `telegraf` bucket every 10 seconds with the inputs in
[`influxdb/telegraf.conf`](../influxdb/telegraf.conf): cpu, mem, swap, disk, diskio,
net, netstat, system, processes, docker, and optionally `upsd` when `UPSD_HOST` is set.

## Add a measurement from a script

Anything that can speak HTTP can write:

```bash
curl -s -X POST "$INFLUX_URL/api/v2/write?org=$INFLUX_ORG&bucket=$INFLUX_BUCKET&precision=s" \
  -H "Authorization: Token $INFLUX_TOKEN" \
  --data-binary "temperature,room=office,unit=celsius value=21.4 $(date +%s)"
```

Line protocol is `measurement,tag=value field=value timestamp`. Tags are indexed and
must stay low-cardinality; fields are not indexed and can be anything.

Options for repeatable collection:

| Approach | When |
|---|---|
| Telegraf `exec` input | a command that prints line protocol or JSON; no extra code |
| Telegraf `inputs.http` | poll an JSON endpoint from any device |
| A script + cron + the curl above | anything the above cannot express |
| `mqtt_consumer` input | devices that publish to MQTT |

Example `exec` block:

```toml
[[inputs.exec]]
  commands = ["/usr/local/bin/read-sensors --format influx"]
  timeout = "10s"
  data_format = "influx"
  interval = "60s"
```

## UPS telemetry

`upsd` reads a NUT server. In `.env`:

```
UPSD_HOST=nut-server.example.internal
UPSD_PORT=3493
UPSD_USERNAME=telegraf
UPSD_PASSWORD=change_me
```

The password belongs in `.env`, never in `telegraf.conf`. When `UPSD_HOST` is empty the
plugin fails to connect and logs an error every interval — keep the block commented
out if you have no UPS.

## Querying from Grafana

The InfluxDB datasource is provisioned with Flux enabled. A minimal query:

```flux
from(bucket: "telegraf")
  |> range(start: v.timeRangeStart, stop: v.timeRangeStop)
  |> filter(fn: (r) => r._measurement == "cpu" and r._field == "usage_idle")
  |> aggregateWindow(every: v.windowPeriod, fn: mean, createEmpty: false)
  |> map(fn: (r) => ({ r with _value: 100.0 - r._value }))
```

## Retention

InfluxDB retention is set at bucket creation (`INFLUXDB_RETENTION`, default 30d). To
change it later:

```bash
docker exec influxdb influx bucket list
docker exec influxdb influx bucket update --id <bucket-id> --retention 90d
```

Downsampling is not configured here: if you need years of data, add a second bucket and
a Flux task that writes an hourly rollup into it. Do not simply raise the retention of
the raw bucket — 10-second resolution for a year is a lot of disk for very little value.

## Where Prometheus and InfluxDB overlap

Both the node_exporter and Telegraf collect CPU, memory and disk. That duplication is
intentional and cheap: Prometheus drives alerting (it has `for:` semantics and rule
evaluation), InfluxDB keeps the push-based history including everything that cannot be
scraped. Do not build alerts on the InfluxDB side — there is no equivalent rule engine
here, and a Grafana alert that depends on a browser tab staying open is not monitoring.
