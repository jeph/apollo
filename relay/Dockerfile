FROM rust:1-slim@sha256:80ef3a39857119e38e07dec5b547e64e0834a0454a94786fd3b4addf82d18f97 AS builder

ARG BUILD_PROFILE=release

RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends cmake && rm -rf /var/lib/apt/lists/*

WORKDIR /build

COPY Cargo.toml Cargo.lock build.sh ./
RUN mkdir -p src && printf 'fn main() {}\n' > src/main.rs && CARGO_BUILD_WARNINGS=allow bash build.sh && rm -rf src

COPY src ./src
COPY LICENSE licenses.sh ./
RUN bash licenses.sh /out/licenses
RUN touch src/main.rs && bash build.sh /out/apollo-relay

FROM debian:trixie-slim@sha256:faa19aad47c2bab02ff384beff2e98af8a452d6a089015a639b502e123d48979 AS runtime

RUN apt-get update && \
    DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends ca-certificates curl && \
    rm -rf /var/lib/apt/lists/* && \
    useradd --no-create-home --uid 10001 apollo

COPY --from=builder /out/apollo-relay /usr/local/bin/apollo-relay
COPY --from=builder /out/licenses /usr/share/doc/apollo-relay/
LABEL org.opencontainers.image.licenses="MIT"

ENV RELAY_BIND_ADDR=0.0.0.0:8080
EXPOSE 8080

USER apollo

HEALTHCHECK --interval=2s --timeout=2s --start-period=2s --retries=15 \
    CMD curl -fsS http://127.0.0.1:8080/health || exit 1

ENTRYPOINT ["/usr/local/bin/apollo-relay"]
