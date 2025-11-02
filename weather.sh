#!/usr/bin/env bash
# Simple Waybar weather script using OpenWeatherMap API
# Configure via environment variables:
#   OWM_API_KEY  - (required) your OpenWeatherMap API key
#   LOCATION     - either "City,Country" (e.g. "London,UK") OR "lat,lon" (e.g. "51.5074,-0.1278")
#   UNITS        - "metric" (default) or "imperial"
# Outputs a single-line: "<ICON> <TEMP><unit>" suitable for Waybar exec module.

set -euo pipefail

readonly SCRIPT_PATH="$(realpath "${BASH_SOURCE[0]}")"

err() {
  echo "⚠️ Error: $*" >&2
}

# Check dependencies
for cmd in curl jq; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    err "required command '$cmd' not found"
    echo "N/A"
    exit 0
  fi
done

: "${OWM_API_KEY:=}"
: "${LOCATION:=}"
: "${UNITS:=metric}"

if [ -z "$OWM_API_KEY" ]; then
  err "OWM_API_KEY is not set. Obtain one at https://openweathermap.org/ and export OWM_API_KEY"
  echo "N/A"
  exit 0
fi

if [ -z "$LOCATION" ]; then
  err "LOCATION is not set. Set LOCATION to 'City,Country' or 'lat,lon'"
  echo "N/A"
  exit 0
fi

# Build query string
if [[ "$LOCATION" =~ ^[[:space:]]*-?[0-9]+(\.[0-9]+)?,[[:space:]]*-?[0-9]+(\.[0-9]+)?[[:space:]]*$ ]]; then
  # lat,lon
  lat=$(echo "$LOCATION" | awk -F, '{print $1}' | tr -d ' ')
  lon=$(echo "$LOCATION" | awk -F, '{print $2}' | tr -d ' ')
  query="lat=${lat}&lon=${lon}"
else
  # City name (URL-encode)
  city=$(printf '%s' "$LOCATION" | sed 's/ /%20/g')
  query="q=${city}"
fi

units="$UNITS"
if [ "$units" != "metric" ] && [ "$units" != "imperial" ]; then
  units="metric"
fi

api_url="https://api.openweathermap.org/data/2.5/weather?${query}&units=${units}&appid=${OWM_API_KEY}"

# Fetch (with a short timeout)
resp="$(curl -s --max-time 10 "$api_url")" || {
  err "Failed to query API"
  echo "N/A"
  exit 0
}

# Basic error handling from API
cod="$(echo "$resp" | jq -r '.cod' 2>/dev/null || echo "error")"
if [ "$cod" != "200" ]; then
  message="$(echo "$resp" | jq -r '.message // empty')"
  err "API error: $cod ${message}"
  echo "N/A"
  exit 0
fi

# Parse fields
temp="$(echo "$resp" | jq -r '.main.temp' 2>/dev/null)"
id="$(echo "$resp" | jq -r '.weather[0].id' 2>/dev/null)"
main="$(echo "$resp" | jq -r '.weather[0].main' 2>/dev/null)"
desc="$(echo "$resp" | jq -r '.weather[0].description' 2>/dev/null)"
city_name="$(echo "$resp" | jq -r '.name' 2>/dev/null)"
country="$(echo "$resp" | jq -r '.sys.country' 2>/dev/null)"

# Fallback if parsing failed
if [ -z "$temp" ] || [ "$temp" = "null" ]; then
  err "Failed to parse API response"
  echo "N/A"
  exit 0
fi

# Choose icon based on weather id
icon="🌡️"
case "$id" in
  800) icon="☀️" ;;                                   # Clear
  801|802|803|804) icon="☁️" ;;                      # Clouds
  200|201|202|210|211|212|221|230|231|232) icon="⛈️" ;; # Thunderstorm
  300|301|302|310|311|312|313|314|321) icon="🌦️" ;;   # Drizzle
  500|501|502|503|504|511|520|521|522|531) icon="🌧️" ;; # Rain
  600|601|602|611|612|613|615|616|620|621|622) icon="❄️" ;; # Snow
  701|711|721|731|741|751|761|762|771|781) icon="🌫️" ;; # Atmosphere (mist etc)
esac

# Unit symbol
unit_symbol="°C"
if [ "$units" = "imperial" ]; then
  unit_symbol="°F"
fi

# Format temperature (round to nearest integer)
if printf '%s\n' "$temp" | grep -Eq '^-?[0-9]+([.][0-9]+)?$'; then
  temp_fmt="$(printf '%.0f' "$temp")"
else
  temp_fmt="$temp"
fi

# Output for Waybar
# Single-line: ICON TEMP UNIT  (tooltip can include more if waybar uses stdout for tooltip)
echo "${icon} ${temp_fmt}${unit_symbol}"

# Print tooltip to stderr (Waybar can show tooltip from stdout too depending on config;
# if you want a multiline tooltip, enable "tooltip": true in the Waybar module and
# uncomment the following lines to print to stdout after main line.)
# echo ""
# echo "${city_name}, ${country} — ${main} (${desc})"
# echo "Feels like: $(echo "$resp" | jq -r '.main.feels_like')${unit_symbol}"
# echo "Humidity: $(echo "$resp" | jq -r '.main.humidity')%"
# echo "Wind: $(echo "$resp" | jq -r '.wind.speed') $( [ "$units" = "metric" ] && echo "m/s" || echo "mph" )"
