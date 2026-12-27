#!/usr/bin/env bash
# test-freeform-verify.sh — Verify ddev launch and ddev describe URLs for three PHP test projects.
# Run inside a freeform workspace after test-freeform-start.sh.
#
# Usage: bash test-freeform-verify.sh [suffix] [workspace] [owner] [domain]
#   suffix     same suffix used with test-freeform-start.sh (default: current PID)
#   workspace  Coder workspace name (default: $CODER_WORKSPACE_NAME)
#   owner      Coder workspace owner (default: $CODER_WORKSPACE_OWNER_NAME)
#   domain     Coder proxy domain, e.g. staging-coder.ddev.com
#              (default: derived from $VSCODE_PROXY_URI or $CODER_AGENT_URL)

set -euo pipefail

SUFFIX="${1:-$$}"
WORKSPACE="${2:-${CODER_WORKSPACE_NAME:-}}"
OWNER="${3:-${CODER_WORKSPACE_OWNER_NAME:-}}"
DOMAIN="${4:-}"

if [ -z "${DOMAIN}" ]; then
  if [ -n "${VSCODE_PROXY_URI:-}" ]; then
    DOMAIN=$(echo "${VSCODE_PROXY_URI}" | sed -E 's|https?://[^.]+\.(.+?)(/.*)?$|\1|')
  elif [ -n "${CODER_AGENT_URL:-}" ]; then
    DOMAIN=$(echo "${CODER_AGENT_URL}" | sed -E 's|https?://(.+?)(/.*)?$|\1|')
  fi
fi

if [ -z "${WORKSPACE}" ] || [ -z "${OWNER}" ] || [ -z "${DOMAIN}" ]; then
  echo "Error: cannot determine workspace/owner/domain." >&2
  echo "  Set CODER_WORKSPACE_NAME, CODER_WORKSPACE_OWNER_NAME, and VSCODE_PROXY_URI/CODER_AGENT_URL," >&2
  echo "  or pass them as positional arguments." >&2
  exit 1
fi

for N in 1 2 3; do
  PROJ="ci-site${N}-${SUFFIX}"
  # Each project's coder_app slug matches the DDEV project name.
  WEB_URL="https://${PROJ}--${WORKSPACE}--${OWNER}.${DOMAIN}"
  if [ "$N" = 3 ]; then
    # Not a registered name: the site is at the port URL of its fixed web port.
    WEB_PORT=$(yq e '.host_webserver_port' "/tmp/${PROJ}/.ddev/config.coder.yaml")
    WEB_URL="https://${WEB_PORT}--${CODER_WORKSPACE_AGENT_NAME:-main}--${WORKSPACE}--${OWNER}.${DOMAIN}"
    ss -ltnH "sport = :${WEB_PORT}" | grep . || {
      echo "ERROR: ${PROJ} is not listening on port ${WEB_PORT}" >&2
      exit 1
    }
  fi

  echo "--- ${PROJ}: ddev launch ---"
  cd "/tmp/${PROJ}"
  LAUNCH=$(ddev launch 2>&1)
  echo "${LAUNCH}"
  echo "${LAUNCH}" | grep -qF "${WEB_URL}" || {
    echo "ERROR: expected ${WEB_URL} not found in ddev launch output" >&2
    exit 1
  }
  echo "  OK: ddev launch shows correct Web URL"

  # docker-compose.coder-describe.yaml is written by the post-start hook (coder-routes)
  # during ddev start, so ddev describe picks it up immediately — no restart needed.
  echo "--- ${PROJ}: ddev describe ---"
  DESCRIBE=$(ddev describe 2>&1)
  echo "${DESCRIBE}"
  echo "${DESCRIBE}" | grep -qiE "running|OK" || {
    echo "ERROR: ddev describe did not show running status" >&2
    exit 1
  }
  echo "  OK: ddev describe shows project running"
  echo "${DESCRIBE}" | grep -qF "${WEB_URL}" || {
    echo "ERROR: Web URL ${WEB_URL} not found in ddev describe output" >&2
    exit 1
  }
  echo "  OK: ddev describe shows Web URL"
done

# A copied project brings the original's saved port along, which DDEV refuses to
# share. coder-setup must pick another one.
echo "--- copy of ci-site3-${SUFFIX}: ddev coder-setup ---"
ORIG="/tmp/ci-site3-${SUFFIX}"
COPY="/tmp/ci-copy3-${SUFFIX}"
cp -r "${ORIG}" "${COPY}"
cd "${COPY}"
ddev config --project-name="ci-copy3-${SUFFIX}"
ddev coder-setup
ORIG_PORT=$(yq e '.host_webserver_port' "${ORIG}/.ddev/config.coder.yaml")
COPY_PORT=$(yq e '.host_webserver_port' "${COPY}/.ddev/config.coder.yaml")
cd /tmp
ddev delete "ci-copy3-${SUFFIX}" -Oy || true
rm -rf "${COPY}"
if [ "${COPY_PORT}" = "${ORIG_PORT}" ]; then
  echo "ERROR: the copy reused port ${ORIG_PORT}" >&2
  exit 1
fi
echo "  OK: the copy got port ${COPY_PORT}, the original has ${ORIG_PORT}"
