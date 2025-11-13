#!/bin/sh
# get-cloudflared-ip.sh
# Starts cloudflared tunnel on a specified port, captures the public URL, resolves IP(s) and prints output.

set -euo pipefail

# Defaults
TIMEOUT=30
PORT=443
CLOUDFLARED_CMD=()
DNS_PROVIDER="${DNS_PROVIDER:-}"

# Argument parsing
while [ $# -gt 0 ]; do
  case "$1" in
    --timeout) TIMEOUT="$2"; shift 2;;
    --timeout=*) TIMEOUT="${1#*=}"; shift;;
    --port|-p) PORT="$2"; shift 2;;
    --port=*) PORT="${1#*=}"; shift;;
    --dnsprovider) DNS_PROVIDER="$2"; shift 2;;
    --dnsprovider=*) DNS_PROVIDER="${1#*=}"; shift;;
    -h|--help)
      cat >&2 <<'EOF'
Usage: start.sh [--timeout SECONDS] [--port PORT] [--url] [--dnsprovider PROVIDER]

--timeout SECONDS      Wait up to SECONDS for cloudflared to show the public URL (default 30)
--port PORT            Start cloudflared tunnel on this local port (default 9000)
--url                  Print the public URL instead of IP
--dnsprovider PROVIDER Specify DNS provider name (e.g. "duckdns")
EOF
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      exit 1
      ;;
  esac
done


LOGFILE="$(mktemp /tmp/cloudflared-XXXX.log)"
CLOUDFLARED_PID=""

cleanup() {
  kill "$CLOUDFLARED_PID"
}
trap cleanup EXIT

SESSION="cloudflare${PORT}"
CLOUDFLARED_CMD="cloudflared tunnel --url http://localhost:$PORT/"

start_session() {
  echo "Starting tmux session ${SESSION} (log -> ${LOGFILE})..." >&2

  # Compose the command for tmux safely
  CMD="exec ${CLOUDFLARED_CMD} 2>&1 | tee -a \"${LOGFILE}\""

  if command -v stdbuf >/dev/null 2>&1; then
    CMD="exec stdbuf -oL ${CLOUDFLARED_CMD} 2>&1 | tee -a \"${LOGFILE}\""
  fi

  # Start tmux session detached
  tmux new-session -d -s "${SESSION}" bash -c "$CMD"

  # Give tmux a short moment to start the pane
  sleep 0.5

  # Get the PID of the process running in the pane
  PANE_PID=$(tmux list-panes -t "${SESSION}" -F "#{pane_pid}" | head -n1)

  echo "$PANE_PID"
}

check_and_restart() {
  if [ -z "${CLOUDFLARED_PID:-}" ] || ! kill -0 "$CLOUDFLARED_PID" 2>/dev/null; then
    echo "Cloudflared process stopped. Restarting..." >&2
    CLOUDFLARED_PID=$(start_session)

    URL=""
    end=$((SECONDS + TIMEOUT))
    
    while [ -z "$URL" ] && [ $SECONDS -lt $end ]; do
      URL=$(grep -Eo 'https?://[^ ]+' "$LOGFILE" \
            | grep -v 'cloudflare\.com/website-terms' \
            | grep -v 'developers\.cloudflare\.com/cloudflare-one/connections/connect-ap' \
            | head -n1 || true)
      
      if [ -z "$URL" ]; then    
        HOST_CAND=$(grep -Eo '[a-z0-9.-]+\.(trycloudflare|cfargotunnel|cloudflareaccess|trycloudflare)\.[a-z]+' "$LOGFILE" | head -n1 || true)
        if [ -n "$HOST_CAND" ]; then
          URL="https://$HOST_CAND"
        fi
      fi

      sleep 0.5
    done

    if [ -z "$URL" ]; then
      echo "ERROR: could not detect public URL after restart." >&2
      exit 3
    fi

    HOST=$(echo "$URL" | sed -E 's#https?://([^/]+).*#\1#')
    echo "URL saved in $PORT.txt: $URL" >&2
    echo "$URL" > "${PORT}.txt"
    if [ -n "${DNS_PROVIDER:-}" ]; then
      ./"${DNS_PROVIDER}.sh" "$URL"
    fi
  fi
}

while true; do
  check_and_restart
  sleep 5
done
