#!/usr/bin/env bash
set -euo pipefail

supervisor=${1:?Supply the path to the native plank-host-supervisor}
work_dir=$(mktemp -d)
server=""
cleanup() {
  if [[ -n $server ]]; then
    kill "$server" 2>/dev/null || true
    wait "$server" 2>/dev/null || true
  fi
  rm -r -- "$work_dir"
}
trap cleanup EXIT

check_mode() {
  local pixels=$1 expected=$2
  : >"$work_dir/display"
  Xvfb -displayfd 3 -screen 0 "${pixels}x24" -nolisten tcp -noreset \
    3>"$work_dir/display" >"$work_dir/xvfb.log" 2>&1 &
  server=$!
  for _ in {1..20}; do
    [[ -s $work_dir/display ]] && break
    sleep 0.1
  done
  export DISPLAY=:$(cat "$work_dir/display")
  xrandr --output screen --primary
  local connector_before
  connector_before=$(xrandr --query)
  "$supervisor" --set-virtual-monitor-sizes screen 0
  xrandr --listmonitors | grep -F "*FERNWEH-size-screen ${expected}+0+0"
  [[ $(xrandr --query) == "$connector_before" ]]

  if [[ $pixels == 3840x2160 ]]; then
    "$supervisor" --set-virtual-monitor-sizes screen 156
    xrandr --listmonitors | grep -F '*FERNWEH-size-screen 3840/345x2160/194+0+0'
    if "$supervisor" --set-virtual-monitor-sizes screen 69; then
      echo "Out-of-range diagonal was accepted" >&2
      exit 1
    fi
    "$supervisor" --clear-virtual-monitor-sizes screen
    xrandr --setmonitor UserMonitor '3840/600x2160/340+0+0' screen
    if "$supervisor" --set-virtual-monitor-sizes screen 0; then
      echo "A custom monitor was overwritten" >&2
      exit 1
    fi
    xrandr --listmonitors | grep -F 'UserMonitor 3840/600x2160/340+0+0'
    xrandr --delmonitor UserMonitor
  fi

  "$supervisor" --clear-virtual-monitor-sizes screen
  if xrandr --listmonitors | grep -Fq 'FERNWEH-size-'; then
    echo "A leased monitor was left behind" >&2
    exit 1
  fi
  [[ $(xrandr --query) == "$connector_before" ]]
  kill "$server"
  wait "$server"
  server=""
}

check_mode 1280x720 1280/531x720/299
check_mode 1920x1080 1920/531x1080/299
check_mode 2560x1440 2560/598x1440/336
check_mode 3840x2160 3840/708x2160/398
check_mode 3440x1440 3440/803x1440/336
check_mode 5120x1440 5120/1195x1440/336
check_mode 1440x2560 1440/336x2560/598
