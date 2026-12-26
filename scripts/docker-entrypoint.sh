#!/bin/bash
# Turn on bash's job control
set -m

DATA_ROOT="${APP_ROOT:-${WEB_ROOT:-/var/www/html}}"

# --- Custom packages ---
[ -f "${APP_ROOT:-$DATA_ROOT}/.devpanel/custom_package_installer.sh" ] && /bin/bash "${APP_ROOT:-$DATA_ROOT}/.devpanel/custom_package_installer.sh" >> /tmp/custom_package_installer.log

# --- code-server ---
if [[ "$CODES_ENABLE" == "yes" ]]; then
  if [[ "$CODES_AUTH" == "yes" ]]; then
    sudo -u www -E -- code-server --port "$CODES_PORT" --host 0.0.0.0 "$CODES_WORKING_DIR" --user-data-dir="$CODES_USER_DATA_DIR" &
  else
    sudo -u www -E -- code-server --auth none --port "$CODES_PORT" --host 0.0.0.0 "$CODES_WORKING_DIR" --user-data-dir="$CODES_USER_DATA_DIR" &
  fi
fi

# --- Optional DP_APP_CMD override ---
if [ -n "$DP_APP_CMD" ]; then
  echo "🚀 Running: $DP_APP_CMD"
  cd "${WEB_ROOT:-$DATA_ROOT}"
  eval "$DP_APP_CMD"
  exit $?
fi

# --- Default: Hermes Gateway + Web UI as the foreground main process ---
export HERMES_HOME="${HERMES_HOME:-$DATA_ROOT/.hermes}"
mkdir -p "$HERMES_HOME"

hermes config set webapp.enabled true
if [ -n "${DP_HOSTNAME:-}" ]; then
  hermes config set webapp.public_url "https://${DP_HOSTNAME}"
fi

# Out-of-the-box Web UI auth on DevPanel.
# Hermes refuses to bind 0.0.0.0 unless a sign-in provider is configured.
# Apply DevPanel PASSWORD as Basic Auth only when the operator has not set
# Basic Auth credentials and has not enabled Nous Portal OAuth / OIDC.
basic_auth_explicit=no
if [ -n "${HERMES_DASHBOARD_BASIC_AUTH_USERNAME:-}" ] \
  || [ -n "${HERMES_DASHBOARD_BASIC_AUTH_PASSWORD:-}" ] \
  || [ -n "${HERMES_DASHBOARD_BASIC_AUTH_PASSWORD_HASH:-}" ]; then
  basic_auth_explicit=yes
fi

nous_oauth_enabled=no
if [ -n "${HERMES_DASHBOARD_OAUTH_CLIENT_ID:-}" ] \
  || [ -n "${HERMES_DASHBOARD_OIDC_ISSUER:-}" ] \
  || [ -n "${HERMES_DASHBOARD_OIDC_CLIENT_ID:-}" ] \
  || [ -f "$HERMES_HOME/webapp/sign-in-registration.json" ]; then
  nous_oauth_enabled=yes
fi

if [ "$basic_auth_explicit" = "no" ] && [ -n "${PASSWORD:-}" ] && [ "$nous_oauth_enabled" = "no" ]; then
  export HERMES_DASHBOARD_BASIC_AUTH_USERNAME="${HERMES_DASHBOARD_BASIC_AUTH_USERNAME:-admin}"
  export HERMES_DASHBOARD_BASIC_AUTH_PASSWORD="$PASSWORD"
  echo "🔐 Hermes Web UI Basic Auth enabled from DevPanel PASSWORD (username: ${HERMES_DASHBOARD_BASIC_AUTH_USERNAME})"
fi

# Persist a stable dashboard signing secret so sessions survive restarts.
if [ -z "${HERMES_DASHBOARD_BASIC_AUTH_SECRET:-}" ] \
  && { [ -n "${HERMES_DASHBOARD_BASIC_AUTH_PASSWORD:-}" ] || [ -n "${HERMES_DASHBOARD_BASIC_AUTH_PASSWORD_HASH:-}" ]; }; then
  secret_file="$HERMES_HOME/.dashboard_secret"
  if [ ! -s "$secret_file" ]; then
    umask 077
    openssl rand -base64 32 > "$secret_file"
  fi
  HERMES_DASHBOARD_BASIC_AUTH_SECRET="$(tr -d '\n' < "$secret_file")"
  export HERMES_DASHBOARD_BASIC_AUTH_SECRET
fi

echo "🚀 Starting Hermes Gateway + Web UI on 0.0.0.0:${PORT:-3000}"
exec hermes gateway run --listen "0.0.0.0:${PORT:-3000}"
