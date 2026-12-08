# Lekis NAS 节点镜像（NOD-01）。支持多架构（amd64 / arm64），提供 OpenSubsonic API 与无 NAS 同步中枢。
# 构建：在 core/ 目录下执行  docker build -f bins/lekis-node/Dockerfile -t lekis-node .

FROM rust:1-alpine AS build
RUN apk add --no-cache musl-dev pkgconfig alsa-lib-dev openssl-dev
WORKDIR /src
COPY . .
# musl 目标默认 `-static-pie`，链接器只找 `libasound.a`。Alpine 的 alsa-lib-dev
# 只提供 `libasound.so`（没有静态库），cpal / alsa-sys 会报 `cannot find -lasound`。
# 关掉 crt-static，改链到运行时镜像里的 libasound.so.2。节点仍是 headless HTTP 服务，
# 不在这里拆掉播放后端：核心把 cpal 编进来，镜像继续带上 ALSA 运行库。
ENV RUSTFLAGS="-C target-feature=-crt-static"
RUN cargo build --release --locked -p lekis-node && strip /src/target/release/lekis-node

FROM alpine:3
# libgcc：动态链接后 panic unwind 需要 libgcc_s.so.1。alsa-lib：cpal 的 ALSA 后端。
RUN apk add --no-cache ca-certificates alsa-lib libgcc wget && \
    adduser -D -H -u 1000 lekis && \
    mkdir -p /data /cache && \
    chown lekis:lekis /data /cache
COPY --from=build /src/target/release/lekis-node /usr/local/bin/lekis-node
USER lekis
ENV LEKIS_DATA_DIR=/data LEKIS_CACHE_DIR=/cache LEKIS_BIND=0.0.0.0:4533
EXPOSE 4533
VOLUME ["/data", "/cache"]
HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
  CMD wget -qO- http://127.0.0.1:4533/health >/dev/null || exit 1
# 音乐目录以只读方式挂载，例如：-v /volume1/music:/music:ro
ENTRYPOINT ["/usr/local/bin/lekis-node"]
