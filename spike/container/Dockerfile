FROM node:24-bookworm-slim
RUN apt-get update \
    && apt-get install -y --no-install-recommends git ca-certificates rsync \
    && rm -rf /var/lib/apt/lists/* \
    && npm install -g @openai/codex@0.179.0 \
    && npm cache clean --force \
    && useradd -m -u 10001 worker
USER worker
WORKDIR /work
CMD ["codex", "--version"]
