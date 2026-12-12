FROM rust:1-slim AS builder

ARG BUILD_PROFILE=release

RUN apt-get update && apt-get install -y --no-install-recommends cmake && rm -rf /var/lib/apt/lists/*

WORKDIR /build

COPY Cargo.toml Cargo.lock ./
RUN set -eu; \
    mkdir -p src; \
    printf 'fn main() {}\n' > src/main.rs; \
    case "$BUILD_PROFILE" in \
        dev) cargo build ;; \
        release) cargo build --release ;; \
        *) echo "Unsupported BUILD_PROFILE: $BUILD_PROFILE (expected 'dev' or 'release')" >&2; exit 2 ;; \
    esac; \
    rm -rf src

COPY src ./src
RUN set -eu; \
    touch src/main.rs; \
    mkdir -p /out; \
    case "$BUILD_PROFILE" in \
        dev) \
            cargo build; \
            cp target/debug/apollo-relay /out/apollo-relay \
            ;; \
        release) \
            cargo build --release; \
            cp target/release/apollo-relay /out/apollo-relay \
            ;; \
    esac

FROM debian:trixie-slim AS runtime

RUN apt-get update && \
    apt-get install -y --no-install-recommends ca-certificates curl && \
    rm -rf /var/lib/apt/lists/* && \
    useradd --system --no-create-home --uid 10001 apollo

COPY --from=builder /out/apollo-relay /usr/local/bin/apollo-relay

ENV RELAY_BIND_ADDR=0.0.0.0:8080
EXPOSE 8080

USER apollo

HEALTHCHECK --interval=2s --timeout=2s --start-period=2s --retries=15 \
    CMD curl -fsS http://127.0.0.1:8080/health || exit 1

ENTRYPOINT ["/usr/local/bin/apollo-relay"]
