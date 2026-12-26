ARG BASE_IMAGE=ubuntu:24.04
FROM ${BASE_IMAGE}

LABEL org.opencontainers.image.title="iDRAC Fan Speed Control" \
      org.opencontainers.image.description="Automatic Dell iDRAC fan control with pluggable disk, iDRAC, and NVIDIA GPU temperature sources" \
      org.opencontainers.image.source="https://github.com/DF-wu/iDRACFanSpeedControl" \
      org.opencontainers.image.licenses="LicenseRef-MITNC-1.1"

ENV DEBIAN_FRONTEND=noninteractive \
    FAN_CONTROL_CONFIG=/config/.env \
    NVIDIA_DRIVER_CAPABILITIES=utility

RUN apt-get update && apt-get install -y --no-install-recommends \
    bash \
    ca-certificates \
    coreutils \
    ipmitool \
    jq \
    openssh-client \
    procps \
    smartmontools \
    sshpass \
    tini \
    && rm -rf /var/lib/apt/lists/*

COPY src/FanControlWithEsxiSmart.sh src/fan-control-config.sh src/fan-control-monitor.sh src/fan-control-tui.sh /usr/local/bin/
COPY .env.example /usr/local/.env.example
COPY LICENSE /usr/share/licenses/idrac-fan-control/LICENSE

RUN ln -s FanControlWithEsxiSmart.sh /usr/local/bin/fan-control.sh \
    && chmod +x /usr/local/bin/FanControlWithEsxiSmart.sh \
    && bash -n /usr/local/bin/fan-control.sh \
    && /usr/local/bin/fan-control.sh setup --help >/dev/null \
    && /usr/local/bin/fan-control.sh monitor --help >/dev/null \
    && mkdir -p /config /var/log/fan-control

WORKDIR /var/log/fan-control

HEALTHCHECK --interval=60s --timeout=10s --start-period=30s --retries=3 \
    CMD /usr/local/bin/fan-control.sh healthcheck || exit 1

ENTRYPOINT ["/usr/bin/tini", "--", "/usr/local/bin/fan-control.sh"]
