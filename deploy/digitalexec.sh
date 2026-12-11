#!/usr/bin/env bash
# Prepares host config and the self-signed TLS certificate, then runs docker compose.
# Usage: ./digitalexec.sh <docker compose args...>   e.g. build | up -d | logs -f | down
#        ./digitalexec.sh regen-cert                 replace cert and key with the configured names
set -euo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
CONFIG_DIR=$SCRIPT_DIR/config
CONFIG_FILE=$CONFIG_DIR/config.env
TLS_DIR=$CONFIG_DIR/tls
BUILD_CA_FILE=$CONFIG_DIR/build-ca.pem
APP_PORT=
APP_HOSTNAME=
CERT_DAYS=
BUILD_HTTP_PROXY=
BUILD_HTTPS_PROXY=
PUBLIC_URL=
CERT_SAN=

read_setting() {
  local value
  value=$(sed -n "s/^$1=//p" "$CONFIG_FILE" | tail -n 1 | tr -d '\r')
  [[ -n $value ]] || { echo "$CONFIG_FILE: $1 is not set." >&2; exit 1; }
  printf '%s' "$value"
}

load_config() {
  if [[ ! -f $CONFIG_FILE ]]; then
    mkdir -p "$CONFIG_DIR"
    cp "$SCRIPT_DIR/config.env.example" "$CONFIG_FILE"
    echo "Created $CONFIG_FILE. Review hostname and APP_PORT, then rerun." >&2
    exit 1
  fi

  APP_PORT=$(read_setting APP_PORT)
  APP_HOSTNAME=$(read_setting hostname)
  CERT_DAYS=$(read_setting CERT_DAYS)
  BUILD_HTTP_PROXY=$(sed -n 's/^BUILD_HTTP_PROXY=//p' "$CONFIG_FILE" | tail -n 1 | tr -d '\r')
  BUILD_HTTPS_PROXY=$(sed -n 's/^BUILD_HTTPS_PROXY=//p' "$CONFIG_FILE" | tail -n 1 | tr -d '\r')
  [[ $APP_PORT =~ ^[0-9]+$ ]] || { echo "APP_PORT must be a number." >&2; exit 1; }
  [[ $APP_HOSTNAME =~ ^([a-zA-Z0-9]([a-zA-Z0-9-]*[a-zA-Z0-9])?\.)*[a-zA-Z0-9]([a-zA-Z0-9-]*[a-zA-Z0-9])?$ ]] || { echo "hostname must be a DNS name." >&2; exit 1; }
  PUBLIC_URL="https://$APP_HOSTNAME:$APP_PORT"
  CERT_SAN="DNS:$APP_HOSTNAME"
  export APP_PORT PUBLIC_URL BUILD_HTTP_PROXY BUILD_HTTPS_PROXY
}

generate_cert() {
  local first_name=${CERT_SAN%%,*}
  mkdir -p "$TLS_DIR"
  (umask 077 && openssl req -x509 -newkey rsa:3072 -nodes -sha256 -days "$CERT_DAYS" \
    -subj "/CN=${first_name#*:}" -addext "subjectAltName=$CERT_SAN" \
    -keyout "$TLS_DIR/key.pem" -out "$TLS_DIR/cert.pem")
  chmod 644 "$TLS_DIR/cert.pem"
  # The container user node (uid/gid 1000) reads the key through the mounted secret.
  if [[ $(id -u) != 1000 ]] && ! { chgrp 1000 "$TLS_DIR/key.pem" && chmod 640 "$TLS_DIR/key.pem"; } 2>/dev/null; then
    echo "Warning: $TLS_DIR/key.pem may be unreadable for container uid 1000; give group 1000 read access." >&2
  fi
  printf '%s\n' "$CERT_SAN" > "$TLS_DIR/cert.san"
  echo "Generated $TLS_DIR/cert.pem for $CERT_SAN. Rebuild the image to include it."
}

ensure_certificate() {
  if [[ ${1:-} == build ]] && { [[ ! -f $TLS_DIR/key.pem || ! -f $TLS_DIR/cert.pem ]] || [[ $(cat "$TLS_DIR/cert.san" 2>/dev/null) != "$CERT_SAN" ]]; }; then
    echo "Generating a certificate for $APP_HOSTNAME before building."
    generate_cert
  elif [[ ! -f $TLS_DIR/key.pem && ! -f $TLS_DIR/cert.pem ]]; then
    generate_cert
  elif [[ ! -f $TLS_DIR/key.pem || ! -f $TLS_DIR/cert.pem ]]; then
    echo "Only one of $TLS_DIR/cert.pem and key.pem exists. Restore it or run: $0 regen-cert" >&2
    exit 1
  elif [[ $(cat "$TLS_DIR/cert.san" 2>/dev/null) != "$CERT_SAN" ]]; then
    echo "Certificate names ($(cat "$TLS_DIR/cert.san" 2>/dev/null || echo unknown)) do not match hostname ($APP_HOSTNAME)." >&2
    echo "Run: $0 regen-cert, then rebuild the image." >&2
    exit 1
  fi
}

validate_build_ca() {
  [[ -f $BUILD_CA_FILE ]] || : > "$BUILD_CA_FILE"
  if [[ -s $BUILD_CA_FILE ]] && ! openssl x509 -in "$BUILD_CA_FILE" -noout; then
    echo "$BUILD_CA_FILE must contain a PEM-encoded CA certificate." >&2
    exit 1
  fi
}

legacy_build() {
  if [[ $# != 1 ]]; then
    echo "Buildx is unavailable; the fallback only supports '$0 build' without additional options." >&2
    exit 1
  fi
  echo "Buildx is unavailable; using the legacy Docker builder." >&2
  local -a context_paths=()
  local path
  for path in ../*; do
    [[ ${path##*/} == deploy ]] || context_paths+=("${path#../}")
  done
  tar -C .. -cf - --exclude=node_modules --exclude=.venv-voices --exclude=__pycache__ \
    --exclude=.git --exclude=.vscode --exclude=data --exclude=evals/results \
    --exclude=.env --exclude='.env.*' --exclude='*.sqlite*' --exclude='*.key' \
    --exclude=key.pem --exclude='*.p8' -- "${context_paths[@]}" deploy/Dockerfile deploy/config/tls/cert.pem deploy/config/build-ca.pem \
    | DOCKER_BUILDKIT=0 docker build --file deploy/Dockerfile --build-arg "APP_PORT=$APP_PORT" \
      --build-arg "HTTP_PROXY=$BUILD_HTTP_PROXY" --build-arg "http_proxy=$BUILD_HTTP_PROXY" \
      --build-arg "HTTPS_PROXY=$BUILD_HTTPS_PROXY" --build-arg "https_proxy=$BUILD_HTTPS_PROXY" \
      --tag digital-executive:local -
}

main() {
  cd "$SCRIPT_DIR"
  load_config

  if [[ ${1:-} == regen-cert ]]; then
    rm -f "$TLS_DIR/key.pem" "$TLS_DIR/cert.pem" "$TLS_DIR/cert.san"
    generate_cert
    return
  fi

  ensure_certificate "$@"

  if [[ ${1:-} == build ]]; then
    validate_build_ca
    if ! docker buildx version >/dev/null 2>&1; then
      legacy_build "$@"
      return
    fi
  fi

  exec docker compose "$@"
}

main "$@"