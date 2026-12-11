#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
COMPOSE_FILE="${SCRIPT_DIR}/docker-compose.yml"

usage() {
  cat <<'EOF' >&2
Usage:
  dev/stack.sh up <task-id>
  dev/stack.sh info <task-id>
  dev/stack.sh logs <task-id> [service]
  dev/stack.sh exec-hermes <task-id> <command...>
  dev/stack.sh down <task-id>
EOF
  exit 2
}

validate_task_id() {
  local task_id="$1"
  if [[ ! "$task_id" =~ ^[a-z0-9][a-z0-9_-]{0,47}$ ]]; then
    echo "Invalid task-id '$task_id': use lowercase letters, digits, '-' or '_' (max 48 chars)." >&2
    exit 2
  fi
}

project_name() {
  printf 'apollo-%s' "$1"
}

compose() {
  local task_id="$1"
  shift
  docker compose -p "$(project_name "$task_id")" -f "$COMPOSE_FILE" "$@"
}

print_info() {
  local task_id="$1"
  local relay_addr fake_llm_addr relay_port fake_llm_port
  relay_addr="$(compose "$task_id" port relay 8080)"
  fake_llm_addr="$(compose "$task_id" port fake-llm 8000)"
  relay_port="${relay_addr##*:}"
  fake_llm_port="${fake_llm_addr##*:}"

  cat <<EOF
PROJECT=$(project_name "$task_id")
RELAY_PORT=${relay_port}
FAKE_LLM_PORT=${fake_llm_port}
RELAY_HTTP_URL=http://${relay_addr}
RELAY_WS_URL=ws://${relay_addr}
FAKE_LLM_URL=http://${fake_llm_addr}
ANDROID_ADB_REVERSE="adb reverse tcp:${relay_port} tcp:${relay_port}"
EOF
}

[[ $# -ge 2 ]] || usage
ACTION="$1"
TASK_ID="$2"
shift 2
validate_task_id "$TASK_ID"

case "$ACTION" in
  up)
    compose "$TASK_ID" up -d --build --wait
    print_info "$TASK_ID"
    ;;
  info)
    print_info "$TASK_ID"
    compose "$TASK_ID" ps
    ;;
  logs)
    compose "$TASK_ID" logs --tail=200 "$@"
    ;;
  exec-hermes)
    [[ $# -ge 1 ]] || usage
    compose "$TASK_ID" exec -T -u hermes hermes "$@"
    ;;
  down)
    compose "$TASK_ID" down -v --remove-orphans --rmi local
    ;;
  *)
    usage
    ;;
esac
