#!/usr/bin/env bash
# Detect active camera, microphone, and screen-sharing streams via PipeWire + V4L2.
# Output format: cam=<0|1> mic=<0|1> screen=<0|1> tooltip=<text>
set -uo pipefail

cam=0
mic=0
screen=0
labels=()

if command -v pw-dump >/dev/null 2>&1 && command -v jq >/dev/null 2>&1; then
  dump="$(pw-dump 2>/dev/null || printf '[]')"

  mic_apps="$(printf '%s' "$dump" | jq -r '
    [.[]
      | select(.type == "PipeWire:Interface:Node")
      | select(.info.state == "running")
      | select(.info.props["media.class"] == "Stream/Input/Audio")
      | select((.info.props["stream.capture.sink"] // false) != true)
      | (.info.props["application.name"] // .info.props["node.name"] // "App")
    ] | unique | join(", ")
  ' 2>/dev/null || true)"

  if [[ -n "$mic_apps" ]]; then
    mic=1
    labels+=("Mic: $mic_apps")
  fi

  screen_apps="$(printf '%s' "$dump" | jq -r '
    [.[]
      | select(.type == "PipeWire:Interface:Node")
      | select(.info.state == "running")
      | select(.info.props["media.class"] == "Stream/Input/Video")
      | select(
          ((.info.props["media.name"] // "") + " " + (.info.props["node.name"] // "") + " " + (.info.props["node.description"] // ""))
          | test("screen|portal|xdg-desktop-portal|monitor|capture|desktop|wayland"; "i")
        )
      | (.info.props["application.name"] // .info.props["node.name"] // "App")
    ] | unique | join(", ")
  ' 2>/dev/null || true)"

  if [[ -n "$screen_apps" ]]; then
    screen=1
    labels+=("Screen: $screen_apps")
  fi

  cam_apps="$(printf '%s' "$dump" | jq -r '
    [.[]
      | select(.type == "PipeWire:Interface:Node")
      | select(.info.state == "running")
      | select(.info.props["media.class"] == "Stream/Input/Video")
      | select(
          ((.info.props["media.name"] // "") + " " + (.info.props["node.name"] // "") + " " + (.info.props["node.description"] // ""))
          | test("screen|portal|xdg-desktop-portal|monitor|capture|desktop|wayland"; "i") | not
        )
      | (.info.props["application.name"] // .info.props["node.name"] // "App")
    ] | unique | join(", ")
  ' 2>/dev/null || true)"

  if [[ -n "$cam_apps" ]]; then
    cam=1
    labels+=("Camera: $cam_apps")
  fi
fi

# Fallback: direct V4L2 camera capture outside PipeWire
if [[ "$cam" -eq 0 ]] && compgen -G "/dev/video*" >/dev/null 2>&1; then
  if fuser /dev/video* >/dev/null 2>&1; then
    cam=1
    labels+=("Camera: Active")
  fi
fi

tooltip="$(IFS=' · '; printf '%s' "${labels[*]}")"
printf '%s|%s|%s|%s\n' "$cam" "$mic" "$screen" "$tooltip"
