#!/bin/bash
# Turn on bash's job control
set -m

DATA_ROOT="${APP_ROOT:-${WEB_ROOT:-/var/www/html}}"

# Resolve HERMES_HOME early so LiteLLM fallback can see persisted provider settings.
# Leave the image default unset; this matches the later Hermes boot path.
export HERMES_HOME="${HERMES_HOME:-$DATA_ROOT/.hermes}"

# True when $1 is unset, empty, or whitespace-only.
_env_blank() {
  local value="${1-}"
  value="${value#"${value%%[![:space:]]*}"}"
  value="${value%"${value##*[![:space:]]}"}"
  [ -z "$value" ]
}

# True when $HERMES_HOME/.env assigns a non-empty value to $1.
_hermes_dotenv_has() {
  local key="$1"
  local file="$HERMES_HOME/.env"
  local line name value
  [ -f "$file" ] || return 1
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in
      ''|\#*) continue ;;
    esac
    line="${line#"${line%%[![:space:]]*}"}"
    case "$line" in
      export[[:space:]]*) line="${line#export}" ; line="${line#"${line%%[![:space:]]*}"}" ;;
    esac
    name="${line%%=*}"
    name="${name%"${name##*[![:space:]]}"}"
    [ "$name" = "$key" ] || continue
    value="${line#*=}"
    value="${value#"${value%%[![:space:]]*}"}"
    value="${value%"${value##*[![:space:]]}"}"
    case "$value" in
      \"*\") value="${value#\"}" ; value="${value%\"}" ;;
      \'*\') value="${value#\'}" ; value="${value%\'}" ;;
    esac
    _env_blank "$value" && continue
    return 0
  done < "$file"
  return 1
}

# User provider credentials, OAuth, or an explicit model.provider under $HERMES_HOME.
# LiteLLM must not inject env keys that would override those persisted settings.
_hermes_home_has_persisted_provider_config() {
  local key provider_line provider
  if [ -s "$HERMES_HOME/auth.json" ] || [ -f "$HERMES_HOME/.anthropic_oauth.json" ]; then
    return 0
  fi
  for key in \
    OPENROUTER_API_KEY OPENAI_API_KEY OPENAI_BASE_URL \
    ANTHROPIC_API_KEY ANTHROPIC_AUTH_TOKEN ANTHROPIC_TOKEN ANTHROPIC_BASE_URL \
    CLAUDE_CODE_OAUTH_TOKEN GEMINI_API_KEY GOOGLE_API_KEY XAI_API_KEY \
    NOUS_API_KEY GLM_API_KEY ZAI_API_KEY KIMI_API_KEY DEEPSEEK_API_KEY \
    DASHSCOPE_API_KEY NVIDIA_API_KEY HF_TOKEN OLLAMA_API_KEY; do
    if _hermes_dotenv_has "$key"; then
      return 0
    fi
  done
  if [ -f "$HERMES_HOME/config.yaml" ]; then
    provider_line="$(awk '
      BEGIN { in_model=0 }
      /^model:[[:space:]]*$/ { in_model=1; next }
      in_model && /^[^[:space:]#]/ { in_model=0 }
      in_model && $1 == "provider:" {
        sub(/^[^:]+:[[:space:]]*/, "", $0)
        gsub(/["'\'']/, "", $0)
        print $0
        exit
      }
    ' "$HERMES_HOME/config.yaml")"
    provider="$(printf '%s' "$provider_line" | tr '[:upper:]' '[:lower:]')"
    provider="${provider%%#*}"
    provider="${provider%"${provider##*[![:space:]]}"}"
    if [ -n "$provider" ] && [ "$provider" != "auto" ]; then
      return 0
    fi
    if awk '
      BEGIN { in_model=0 }
      /^model:[[:space:]]*$/ { in_model=1; next }
      in_model && /^[^[:space:]#]/ { in_model=0 }
      in_model && $1 == "api_key:" {
        sub(/^[^:]+:[[:space:]]*/, "", $0)
        gsub(/["'\'']/, "", $0)
        if ($0 != "") exit 0
      }
      END { exit 1 }
    ' "$HERMES_HOME/config.yaml"; then
      return 0
    fi
  fi
  return 1
}

# --- LiteLLM default with BYOK precedence ---
# DevPanel injects DP_AI_VIRTUAL_KEY + DP_AI_BASE_URL when the SaaS AI key is enabled.
# Map those onto OpenAI-compatible and Anthropic-compatible client env vars only when
# the operator has not already supplied their own provider credentials.
_dp_ai_use_litellm="$(printf '%s' "${DP_AI_USE_LITELLM:-}" | tr '[:upper:]' '[:lower:]')"
case "$_dp_ai_use_litellm" in
  false|0|no) ;;
  *)
    if ! _env_blank "${DP_AI_VIRTUAL_KEY-}" && ! _env_blank "${DP_AI_BASE_URL-}"; then
      if _hermes_home_has_persisted_provider_config; then
        echo "🔑 Leaving persisted Hermes provider settings in ${HERMES_HOME} unchanged"
      else
        LITELLM_BASE="${DP_AI_BASE_URL}"
        while [ "${LITELLM_BASE%/}" != "$LITELLM_BASE" ]; do
          LITELLM_BASE="${LITELLM_BASE%/}"
        done

        # Hermes Gateway auto-detects openai-api from OPENAI_API_KEY and honors
        # OPENAI_BASE_URL for that provider. OpenAI SDK / Codex read the same pair.
        if _env_blank "${OPENAI_API_KEY-}" && _env_blank "${OPENAI_BASE_URL-}"; then
          export OPENAI_API_KEY="$DP_AI_VIRTUAL_KEY"
          export OPENAI_BASE_URL="${LITELLM_BASE}/v1"
        fi

        # Claude Code expects a bearer token + proxy root (no /v1). Do not set
        # ANTHROPIC_API_KEY: that header would override ANTHROPIC_AUTH_TOKEN.
        if _env_blank "${ANTHROPIC_API_KEY-}" \
          && _env_blank "${ANTHROPIC_AUTH_TOKEN-}" \
          && _env_blank "${ANTHROPIC_BASE_URL-}"; then
          export ANTHROPIC_AUTH_TOKEN="$DP_AI_VIRTUAL_KEY"
          export ANTHROPIC_BASE_URL="$LITELLM_BASE"
        fi

        if [ "${OPENAI_API_KEY-}" = "$DP_AI_VIRTUAL_KEY" ] \
          || [ "${ANTHROPIC_AUTH_TOKEN-}" = "$DP_AI_VIRTUAL_KEY" ]; then
          echo "🔑 LiteLLM default enabled (${LITELLM_BASE}); set provider API keys to use BYOK"
        fi
      fi
    fi
    ;;
esac
unset _dp_ai_use_litellm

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
