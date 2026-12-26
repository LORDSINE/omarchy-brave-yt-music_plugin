#!/usr/bin/env bash
set -euo pipefail

APP_MODE=false
PREFER_BRAVE=false
TARGET_PID=0

while (( $# > 0 )); do
  case "$1" in
    --app) APP_MODE=true; shift ;;
    --prefer-brave) PREFER_BRAVE=true; shift ;;
    --pid)
      if [[ "${2:-}" =~ ^[0-9]+$ ]]; then
        TARGET_PID="$2"
      fi
      shift 2
      ;;
    *) shift ;;
  esac
done

YTM_URL="https://music.youtube.com"

focus_address() {
  local addr="$1"
  [[ -n "$addr" ]] || return 1
  hyprctl dispatch "hl.dsp.focus({ window = \"address:${addr}\" })" >/dev/null 2>&1 || \
    hyprctl dispatch focuswindow "address:${addr}" >/dev/null 2>&1 || true
}

find_brave_bin() {
  if [[ -x "${HOME}/.local/bin/brave" ]]; then
    printf '%s\n' "${HOME}/.local/bin/brave"
    return 0
  fi
  local candidate
  for candidate in brave brave-browser; do
    if command -v "$candidate" >/dev/null 2>&1; then
      command -v "$candidate"
      return 0
    fi
  done
  if [[ -x "/usr/bin/brave" ]]; then
    printf '%s\n' "/usr/bin/brave"
    return 0
  fi
  return 1
}

# 1. Focus an existing Brave YouTube Music window (or active Brave window when
#    a YouTube Music session is already playing in a background tab).
if [[ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]] && command -v hyprctl >/dev/null 2>&1 && command -v jq >/dev/null 2>&1; then
  clients_json=$(hyprctl clients -j 2>/dev/null || printf '[]')

  ytm_address=$(printf '%s' "$clients_json" | jq -r '
    def is_brave:
      ((.class // "") + " " + (.initialClass // "")) | test("(^|[\\s._-])brave([\\s._-]|$)"; "i");
    def is_ytm_app:
      is_brave and (
        ((.class // "") | test("(^|-)music\\.youtube\\.com__(-|$)"; "i")) or
        ((.initialClass // "") | test("(^|-)music\\.youtube\\.com__(-|$)"; "i"))
      );
    def is_ytm_title:
      is_brave and ((.title // "") | test("(^|[\\s|•·–—-])YouTube Music(\\s*[-–—]\\s*Brave(\\s*\\([^)]*\\))?)?$"; "i"));
    sort_by(.focusHistoryID // 999999)
    | (map(select(is_ytm_app)) + map(select(is_ytm_title)))
    | .[0].address // empty
  ')

  if [[ -n "$ytm_address" ]]; then
    focus_address "$ytm_address"
    jq -cn --arg address "$ytm_address" '{action: "focused", address: $address}'
    exit 0
  fi

  brave_address=$(printf '%s' "$clients_json" | jq -r --argjson pid "$TARGET_PID" '
    def is_brave:
      ((.class // "") + " " + (.initialClass // "")) | test("(^|[\\s._-])brave([\\s._-]|$)"; "i");
    sort_by(.focusHistoryID // 999999)
    | map(select(is_brave))
    | (if $pid > 0 then (map(select((.pid // 0) == $pid)) + .) else . end)
    | .[0].address // empty
  ')

  if [[ "$PREFER_BRAVE" == "true" && -n "$brave_address" ]]; then
    focus_address "$brave_address"
    jq -cn --arg address "$brave_address" '{action: "focused", address: $address}'
    exit 0
  fi
else
  brave_address=""
fi

# 2. Otherwise prepare the Brave launch command (executed detached by Quickshell).
brave_bin=$(find_brave_bin) || {
  echo "Brave browser not found. Install Brave to use this plugin." >&2
  exit 1
}

if [[ "$APP_MODE" == "true" ]]; then
  jq -cn --arg bin "$brave_bin" --arg arg "--app=${YTM_URL}" \
    '{action: "launch", command: [$bin, $arg], focusAddress: ""}'
else
  jq -cn --arg bin "$brave_bin" --arg url "$YTM_URL" --arg focus "$brave_address" \
    '{action: "launch", command: [$bin, $url], focusAddress: $focus}'
fi
