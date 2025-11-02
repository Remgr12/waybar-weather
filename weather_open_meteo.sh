#!/usr/bin/env bash
# Waybar weather script using Open-Meteo (no API key required).
# ENV:
#   LOCATION         - "lat,lon" (e.g. "51.5074,-0.1278") OR a city name "City,Country"
#   UNITS            - "metric" (default) or "imperial"
#   NOMINATIM_EMAIL  - required if LOCATION is a city name (used as contact header for Nominatim)
#
# Outputs: "<ICON> <TEMP><unit>"

set -euo pipefail

err() { echo "⚠️ Error: $*" >&2; }

for cmd in curl jq; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    err "required command '$cmd' not found"
    echo "N/A"
    exit 0
  fi
done

: "${LOCATION:=}"
: "${UNITS:=metric}"
: "${NOMINATIM_EMAIL:=}"

if [ -z "$LOCATION" ]; then
  err "LOCATION not set (use lat,lon or city name)"
  echo "N/A"
  exit 0
fi

# detect lat,lon
if [[ "$LOCATION" =~ ^[[:space:]]*-?[0-9]+(\.[0-9]+)?,[[:space:]]*-?[0-9]+(\.[0-9]+)?[[:space:]]*$ ]]; then
  lat=$(echo "$LOCATION" | awk -F, '{print $1}' | tr -d ' ')
  lon=$(echo "$LOCATION" | awk -F, '{print $2}' | tr -d ' ')
else
  # geocode with Nominatim (require contact email per policy)
  if [ -z "$NOMINATIM_EMAIL" ]; then
    err "NOMINATIM_EMAIL is required when LOCATION is a city name (Nominatim usage policy)"
    echo "N/A"
    exit 0
  fi
  q=$(printf '%s' "$LOCATION" | sed 's/ /+/g')
  nominatim_url="https://nominatim.openstreetmap.org/search?q=${q}&format=json&limit=1"
  nomresp="$(curl -s -A "waybar-weather/1.0 (+$NOMINATIM_EMAIL)" -H "From: $NOMINATIM_EMAIL" "$nominatim_url")" || {
    err "Failed to contact geocoding service"
    echo "N/A"
    exit 0
  }
  lat="$(echo "$nomresp" | jq -r '.[0].lat // empty')"
  lon="$(echo "$nomresp" | jq -r '.[0].lon // empty')"
  if [ -z "$lat" ] || [ -z "$lon" ]; then
    err "Geocoding failed for LOCATION='$LOCATION'"
    echo "N/A"
    exit 0
  fi
fi

# units mapping
temp_unit="celsius"
wind_unit="ms"
precip_unit="mm"
unit_symbol="°C"
if [ "$UNITS" = "imperial" ]; then
  temp_unit="fahrenheit"
  wind_unit="mph"
  precip_unit="inch"
  unit_symbol="°F"
fi

api_url="https://api.open-meteo.com/v1/forecast?latitude=${lat}&longitude=${lon}&current_weather=true&temperature_unit=${temp_unit}&windspeed_unit=${wind_unit}&precipitation_unit=${precip_unit}"

resp="$(curl -s --max-time 10 "$api_url")" || {
  err "Failed to query Open-Meteo"
  echo "N/A"
  exit 0
}

temp="$(echo "$resp" | jq -r '.current_weather.temperature // empty')"
wcode="$(echo "$resp" | jq -r '.current_weather.weathercode // empty')"

if [ -z "$temp" ]; then
  err "Failed to parse Open-Meteo response"
  echo "N/A"
  exit 0
fi

# Map Open-Meteo weather codes to icons:
# 0: Clear, 1-3: Mainly clear/partly cloudy/overcast
# 45,48: Fog
# 51-67: Drizzle / Freezing drizzle / Rain
# 71-77: Snow
# 80-86: Showers
# 95-99: Thunderstorm (+ hail)
icon="🌡️"
case "$wcode" in
  0) icon="☀️" ;;
  1|2) icon="🌤️" ;;
  3) icon="☁️" ;;
  45|48) icon="🌫️" ;;
  51|53|55|56|57|61|63|65|66|67|80|81|82) icon="🌧️" ;;
  71|73|75|77|85|86) icon="❄️" ;;
  95|96|99) icon="⛈️" ;;
esac

# round temperature
if printf '%s\n' "$temp" | grep -Eq '^-?[0-9]+([.][0-9]+)?$'; then
  temp_fmt="$(printf '%.0f' "$temp")"
else
  temp_fmt="$temp"
fi

echo "${icon} ${temp_fmt}${unit_symbol}"
