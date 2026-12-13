FROM rust:1-slim@sha256:391b75c3f92c9be38199a8c5b93a4e05394f1b33e288aac99f327706f918a578 AS builder

ARG BUILD_PROFILE=release

RUN apt-get update && apt-get install -y --no-install-recommends cmake && rm -rf /var/lib/apt/lists/*

WORKDIR /build

COPY Cargo.toml Cargo.lock ./
RUN set -eu; \
    mkdir -p src; \
    printf 'fn main() {}\n' > src/main.rs; \
    case "$BUILD_PROFILE" in \
        dev) cargo build --locked ;; \
        release) cargo build --locked --release ;; \
        *) echo "Unsupported BUILD_PROFILE: $BUILD_PROFILE (expected 'dev' or 'release')" >&2; exit 2 ;; \
    esac; \
    rm -rf src

COPY src ./src
COPY LICENSE licenses.sh ./
RUN bash licenses.sh /out/licenses
RUN set -eu; \
    touch src/main.rs; \
    mkdir -p /out; \
    case "$BUILD_PROFILE" in \
        dev) \
            cargo build --locked; \
            cp target/debug/apollo-relay /out/apollo-relay \
            ;; \
        release) \
            cargo build --locked --release; \
            cp target/release/apollo-relay /out/apollo-relay \
            ;; \
    esac

FROM debian:trixie-slim@sha256:8aa5a7bf5a1955bddbe7d74fcdd0b91ab30e74362a8b73af672b0481b35b44a0 AS runtime

RUN apt-get update && \
    apt-get install -y --no-install-recommends ca-certificates curl && \
    rm -rf /var/lib/apt/lists/* && \
    useradd --system --no-create-home --uid 10001 apollo

COPY --from=builder /out/apollo-relay /usr/local/bin/apollo-relay
COPY --from=builder /out/licenses /usr/share/doc/apollo-relay/
LABEL org.opencontainers.image.licenses="MIT"

ENV RELAY_BIND_ADDR=0.0.0.0:8080
EXPOSE 8080

USER apollo

HEALTHCHECK --interval=2s --timeout=2s --start-period=2s --retries=15 \
    CMD curl -fsS http://127.0.0.1:8080/health || exit 1

ENTRYPOINT ["/usr/local/bin/apollo-relay"]
