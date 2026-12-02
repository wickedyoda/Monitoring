FROM alpine:3.24

RUN apk add --no-cache rsyslog tzdata

COPY rsyslog.conf /etc/rsyslog.conf

EXPOSE 514/udp 514/tcp

HEALTHCHECK --interval=30s --timeout=5s --start-period=10s \
  CMD pgrep rsyslogd > /dev/null || exit 1

CMD ["rsyslogd", "-n", "-f", "/etc/rsyslog.conf"]
