# ---------- Stage 1: build ----------
FROM golang:1.24-alpine AS builder
WORKDIR /src
COPY go.mod .
COPY main.go .
RUN CGO_ENABLED=0 GOOS=linux go build -ldflags="-s -w" -o /out/go-server .

# ---------- Stage 2: runtime ----------
# scratch would be smallest, but we use alpine so wget is available
# for a real HEALTHCHECK without adding a second binary.
FROM alpine:3.21 AS runtime
RUN apk add --no-cache wget \
    && addgroup -S appuser && adduser -S appuser -G appuser
COPY --from=builder /out/go-server /usr/local/bin/go-server
USER appuser
EXPOSE 8090
HEALTHCHECK --interval=30s --timeout=3s --start-period=5s --retries=3 \
  CMD wget -qO- http://localhost:8090/healthz || exit 1
ENTRYPOINT ["/usr/local/bin/go-server"]
