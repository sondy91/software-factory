# Broker sidecar: holds the per-run GitHub token, validates push
# requests, and pushes. Never attached to the upstream network;
# reaches GitHub only through the egress proxy.
FROM elixir:1.20-slim

RUN apt-get update \
  && apt-get install -y --no-install-recommends git ca-certificates curl openssh-client netcat-openbsd \
  && curl -fsSL https://github.com/cli/cli/releases/download/v2.80.0/gh_2.80.0_linux_amd64.tar.gz \
  | tar -xz -C /tmp \
  && cp /tmp/gh_2.80.0_linux_amd64/bin/gh /usr/local/bin/gh \
  && apt-get purge -y curl \
  && apt-get autoremove -y \
  && rm -rf /var/lib/apt/lists/* /tmp/gh_2.80.0_linux_amd64

COPY scripts/push_broker.exs /opt/factory/push_broker.exs
WORKDIR /opt/factory
USER nobody:nogroup
EXPOSE 8787
ENTRYPOINT ["elixir", "/opt/factory/push_broker.exs"]
