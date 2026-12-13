#!/bin/bash
# Scan SiteRM container images (Frontend, Agent, Debugger) with Trivy.
set -euo pipefail

usage() {
  cat <<EOF
Usage: $0 [-t TAG] [-r REGISTRY] [-o OUTDIR] [-f SEVERITIES] [-u] [IMAGE ...]

With no IMAGE arguments, pulls from REGISTRY and scans:
  siterm-fe:TAG, siterm-agent:TAG-{el9,el10,u22,u24,u26},
  siterm-debugger:TAG-{el10,u24,u26}
With IMAGE arguments, scans only those (a local Docker image is used first,
so CI can scan a freshly built image before pushing it).

  -t TAG         image tag (default: dev, the newest build)
  -r REGISTRY    registry and namespace (default: docker.io/sdnsense)
  -o OUTDIR      report directory (default: \$TMPDIR/siterm-trivy-<timestamp>)
  -f SEVERITIES  exit 1 if any vulnerability or secret has one of these
                 severities, e.g. CRITICAL or CRITICAL,HIGH (default: report only)
  -u             skip vulnerabilities that have no fixed version yet

Environment:
  TRIVY_VERSION  aquasec/trivy container tag (default: 0.77.0)
  TRIVY_BIN      path to a local trivy binary; skips the container
  TRIVY_IGNOREFILE  accepted findings (default: trivy-ignore.yaml next to this script)
  AGENT_OS       Agent variants to scan (default: "el9 el10 u22 u24 u26")
  DEBUGGER_OS    Debugger variants to scan (default: "el10 u24 u26")

Exit codes: 0 done, 1 -f threshold hit, 2 a scan failed.
EOF
}

TAG=dev
REGISTRY=docker.io/sdnsense
OUTDIR=""
FAIL_ON=""
SCAN_OPTS=()
TRIVY_VERSION=${TRIVY_VERSION:-0.77.0}
AGENT_OS=${AGENT_OS:-"el9 el10 u22 u24 u26"}
DEBUGGER_OS=${DEBUGGER_OS:-"el10 u24 u26"}

while getopts "t:r:o:f:uh" opt; do
  case $opt in
    t) TAG=$OPTARG ;;
    r) REGISTRY=${OPTARG%/} ;;
    o) OUTDIR=$OPTARG ;;
    f) FAIL_ON=$(echo "$OPTARG" | tr '[:lower:]' '[:upper:]') ;;
    u) SCAN_OPTS+=(--ignore-unfixed) ;;
    h) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
  esac
done
shift $((OPTIND - 1))

if [ $# -gt 0 ]; then
  IMAGES=("$@")
else
  IMAGES=("$REGISTRY/siterm-fe:$TAG")
  for os in $AGENT_OS; do IMAGES+=("$REGISTRY/siterm-agent:$TAG-$os"); done
  for os in $DEBUGGER_OS; do IMAGES+=("$REGISTRY/siterm-debugger:$TAG-$os"); done
  # Registry only: an old local copy of the same tag would hide newer builds.
  SCAN_OPTS+=(--image-src remote --platform linux/amd64)
fi

command -v jq >/dev/null || { echo "jq is required" >&2; exit 2; }

OUTDIR=${OUTDIR:-${TMPDIR:-/tmp}/siterm-trivy-$(date +%Y%m%d-%H%M%S)}
mkdir -p "$OUTDIR"
OUTDIR=$(cd "$OUTDIR" && pwd)
CACHE_DIR=${TRIVY_CACHE_DIR:-$HOME/.cache/trivy}
mkdir -p "$CACHE_DIR"
IGNOREFILE=${TRIVY_IGNOREFILE:-$(dirname "$0")/trivy-ignore.yaml}
[ -f "$IGNOREFILE" ] || { echo "ignore file $IGNOREFILE not found" >&2; exit 2; }
IGNOREFILE=$(cd "$(dirname "$IGNOREFILE")" && pwd)/$(basename "$IGNOREFILE")

run_trivy() {
  if [ -n "${TRIVY_BIN:-}" ]; then
    "$TRIVY_BIN" --cache-dir "$CACHE_DIR" "$@"
    return
  fi
  local sock=()
  [ -S /var/run/docker.sock ] && sock=(-v /var/run/docker.sock:/var/run/docker.sock)
  docker run --rm ${sock[@]+"${sock[@]}"} -v "$CACHE_DIR:/root/.cache/trivy" -v "$OUTDIR:$OUTDIR" \
    -v "$IGNOREFILE:$IGNOREFILE:ro" \
    "aquasec/trivy:$TRIVY_VERSION" "$@"
}

SUMMARY="$OUTDIR/summary.txt"
FMT="%-55s %9s %9s %9s %9s %9s %7s %9s\n"
{
  echo "Vulnerability columns: VULN/FIXABLE (FIXABLE = Trivy lists a fixed version)"
  printf "$FMT" IMAGE CRIT HIGH MEDIUM LOW UNKNOWN SECRETS MISCONFIG
} > "$SUMMARY"
rc=0

for img in "${IMAGES[@]}"; do
  name=$(echo "${img##*/}" | tr ':@' '__')
  json="$OUTDIR/$name.json"
  echo ">> Scanning $img"
  # Misconfig checks only the image config (our Dockerfile). On the filesystem they flag test
  # fixtures that pip packages ship, e.g. Kubernetes YAML in ansible_collections molecule dirs.
  if ! run_trivy image --quiet --timeout 30m ${SCAN_OPTS[@]+"${SCAN_OPTS[@]}"} \
       --ignorefile "$IGNOREFILE" \
       --scanners vuln,secret,license \
       --image-config-scanners misconfig,secret \
       --format json --output "$json" "$img"; then
    echo "ERROR: scan failed for $img" >&2
    printf "%-55s %s\n" "$img" "SCAN FAILED" >> "$SUMMARY"
    rc=2
    continue
  fi
  run_trivy convert --quiet --format table --output "$OUTDIR/$name.txt" "$json"

  jq -r --arg img "$img" '
    [.Results[]?.Vulnerabilities[]?] as $v
    | [$img]
      + ([ "CRITICAL", "HIGH", "MEDIUM", "LOW", "UNKNOWN" ]
         | map(. as $s | [$v[] | select(.Severity == $s)] as $m
               | "\($m | length)/\([$m[] | select((.FixedVersion // "") != "")] | length)"))
      + [ ([.Results[]?.Secrets[]?] | length),
          ([.Results[]?.Misconfigurations[]? | select(.Status == "FAIL")] | length) ]
    | @tsv' "$json" |
    while IFS=$'\t' read -r -a row; do printf "$FMT" "${row[@]}"; done >> "$SUMMARY"

  if [ -n "$FAIL_ON" ]; then
    hits=$(jq --arg sev "$FAIL_ON" '
      ($sev | split(",")) as $want
      | [.Results[]? | (.Vulnerabilities[]?, .Secrets[]?) | select(.Severity as $s | $want | index($s))]
      | length' "$json")
    if [ "$hits" -gt 0 ]; then
      echo "FAIL: $img has $hits finding(s) with severity $FAIL_ON" >&2
      [ $rc -eq 0 ] && rc=1
    fi
  fi
done

echo
cat "$SUMMARY"
echo
echo "Reports (full JSON + table per image): $OUTDIR"
exit $rc
