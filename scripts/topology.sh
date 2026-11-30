#!/usr/bin/env bash
# Visual demonstration of the running architecture, read live from Docker:
#   - prints containers (image, health, ports) and networks (subnet, internal flag, IPs)
#   - writes docs/topology.live.md   (Mermaid diagram, renders on GitHub)
#   - writes docs/topology.live.html (open in a browser)
set -euo pipefail
cd "$(dirname "$0")/.."
DOCKER="docker"; docker info >/dev/null 2>&1 || DOCKER="sudo docker"
PROJECT=apples
PORT="$(grep -E '^HTTP_PORT=' .env 2>/dev/null | cut -d= -f2)"; PORT="${PORT:-8080}"
id_of() { printf '%s' "$1" | tr -c 'A-Za-z0-9' '_'; }

containers="$($DOCKER ps --filter "label=com.docker.compose.project=$PROJECT" \
  --format '{{.Label "com.docker.compose.service"}}|{{.Names}}|{{.Image}}|{{.Status}}|{{.Ports}}' | sort)"
[ -n "$containers" ] || { echo "No running containers for project '$PROJECT' - run scripts/provision.sh first" >&2; exit 1; }
networks="$($DOCKER network ls --filter "label=com.docker.compose.project=$PROJECT" --format '{{.Name}}' | sort)"

echo "Containers:"
printf '%s\n' "$containers" | awk -F'|' '{printf "  %-16s %-22s %-34s %s\n", $2, $3, $4, $5}'

mmd="$(mktemp)"; trap 'rm -f "$mmd"' EXIT
{
  echo "flowchart LR"
  echo "  user((\"Browser / curl\"))"
  printf '%s\n' "$containers" | while IFS='|' read -r _svc name image status _ports; do
    echo "  $(id_of "$name")[\"<b>$name</b><br/>$image<br/>$status\"]"
  done
} > "$mmd"

echo; echo "Networks:"
for net in $networks; do
  internal="$($DOCKER network inspect -f '{{.Internal}}' "$net")"
  subnet="$($DOCKER network inspect -f '{{range .IPAM.Config}}{{.Subnet}}{{end}}' "$net")"
  note="bridge"; [ "$internal" = true ] && note="internal - no internet, not reachable from host"
  echo "  $net  $subnet  ($note)"
  echo "  $(id_of "$net"){{\"network: $net<br/>$subnet<br/>$note\"}}" >> "$mmd"
  $DOCKER network inspect -f '{{range .Containers}}{{.Name}} {{.IPv4Address}}{{"\n"}}{{end}}' "$net" \
    | sed '/^$/d' | sort | while read -r name ip; do
      echo "      $name  $ip"
      echo "  $(id_of "$name") ---|$ip| $(id_of "$net")" >> "$mmd"
    done
done

# Request path: host port -> nginx -> every app replica -> mongo
svc_names() { printf '%s\n' "$containers" | awk -F'|' -v s="$1" '$1==s {print $2}'; }
for lb in $(svc_names lb); do
  echo "  user ==>|\"host :$PORT\"| $(id_of "$lb")" >> "$mmd"
  for app in $(svc_names app); do echo "  $(id_of "$lb") -.->|round robin :3000| $(id_of "$app")" >> "$mmd"; done
done
for app in $(svc_names app); do
  for db in $(svc_names mongo); do echo "  $(id_of "$app") -.->|mongodb :27017| $(id_of "$db")" >> "$mmd"; done
done

mkdir -p docs
{ echo "# Live topology (generated $(date -u '+%Y-%m-%d %H:%M UTC'))"; echo; echo '```mermaid'; cat "$mmd"; echo '```'; } > docs/topology.live.md
cat > docs/topology.live.html <<HTML
<!doctype html>
<html lang="en"><head><meta charset="utf-8"><title>apples - live topology</title>
<style>body{font-family:system-ui,sans-serif;margin:24px}</style></head>
<body><h1>apples - live topology</h1>
<p>Read from Docker at $(date -u '+%Y-%m-%d %H:%M UTC'). Solid lines: network attachments with container IPs. Dotted: request path.</p>
<pre class="mermaid">
$(cat "$mmd")
</pre>
<script type="module">
import mermaid from 'https://cdn.jsdelivr.net/npm/mermaid@11.4.1/dist/mermaid.esm.min.mjs';
mermaid.initialize({ startOnLoad: true });
</script></body></html>
HTML
echo
echo "Diagram of the live topology written to docs/topology.live.md and docs/topology.live.html"
