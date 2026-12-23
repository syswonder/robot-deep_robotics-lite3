#!/usr/bin/env bash
set -euo pipefail

DEPLOY_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck disable=SC1091
source "$DEPLOY_DIR/scripts/common.sh"

mode=""
declare -a rbnx_args=()
while (($#)); do
  case "$1" in
    --mode)
      (($# >= 2)) || { echo "--mode requires a value" >&2; exit 2; }
      mode="$2"; shift 2 ;;
    --mode=*) mode="${1#*=}"; shift ;;
    -h|--help)
      echo "usage: $0 --mode $(mode_choices) [rbnx build options]"
      exit 0 ;;
    *) rbnx_args+=("$1"); shift ;;
  esac
done

require_mode "$mode"
load_deployment_env
require_rbnx "$mode"
manifest="$(deployment_manifest "$mode")"
validate_deployment_manifest "$mode" "$manifest"

echo "[build] mode=$mode manifest=$manifest"
if [[ "$mode" == "simulation" ]]; then
  # rbnx codegen uses RBNX_CODEGEN_PYTHON verbatim, so export it only when
  # that interpreter exists; otherwise rbnx manages its own toolchain.
  [[ ! -x "$ROBONIX_PYTHON_ENV/bin/python" ]] || export RBNX_CODEGEN_PYTHON="$ROBONIX_PYTHON_ENV/bin/python"
  # The chassis primitive builds its host-side ROS workspace whenever colcon
  # is on PATH; simulation never uses it, so a host with colcon but no ROS
  # would fail the build. scripts/shim/colcon takes the package's skip path.
  # Resolve the real colcon before the shim shadows it on PATH, and hand it
  # to the shim so its passthrough works wherever colcon is installed.
  REAL_COLCON="$(command -v colcon 2>/dev/null || true)"
  export REAL_COLCON
  export PATH="$DEPLOY_DIR/scripts/shim:$PATH"
  # rbnx must fetch URL packages before Docker Compose evaluates the primitive
  # cache bind mount; otherwise Compose creates an empty directory first.
  rbnx build --no-update-check -f "$manifest" "${rbnx_args[@]}"
  exec "$DEPLOY_DIR/sim/manage.sh" build
fi
# Primitive manifests (the chassis driver ROS workspace) run colcon against
# the inherited environment; only the jetson-native service manifests source
# ROS themselves. Hardware builds therefore need the host ROS 2 env exported.
source_ros_humble
exec rbnx build --no-update-check -f "$manifest" "${rbnx_args[@]}"
