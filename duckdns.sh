#!/bin/sh
set -euo pipefail

CONFIG_FILE="./duckdns.txt"

source $CONFIG_FILE
url="${1:-}"

if [ -z "$url" ]; then
  echo "Usage: $0 <URL>" >&2
  exit 1
fi

if [ ! -f "$CONFIG_FILE" ]; then
  echo "Configuration file not found: $CONFIG_FILE" >&2
  exit 1
fi

# Use the URL/IP passed as parameter to update DuckDNS
echo "Updating DuckDNS for domain '$domain' with IP '$url'..."
curl -k "https://www.duckdns.org/update?domains=${domain}&token=${token}&ip=$url" | tee /dev/stderr