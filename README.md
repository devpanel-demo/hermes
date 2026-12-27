# Hermes Agent on DevPanel

Standalone DevPanel Docker template for [Nous Research Hermes Agent](https://github.com/NousResearch/hermes-agent) `v1.1.1`.

Published image: [`devpanel/hermes`](https://hub.docker.com/r/devpanel/hermes)

The image extends `devpanel/nodejs:26-base` (Debian Bookworm, Node 26, user `www`, code-server on port 8080). Hermes Gateway and the Web UI start automatically as the container's main process on `$PORT` when that variable is set, or on `3000` if `PORT` is unset. The Dockerfile does not hard-code `EXPOSE`. You do not need to set `DP_APP_CMD`.

## Deploy on DevPanel

1. Create a Node.js app (or custom Docker app) that uses `devpanel/hermes:latest`.
2. Leave **App command** / `DP_APP_CMD` empty so the default entrypoint starts Hermes.
3. On DevPanel quickstart with the SaaS AI key enabled, `DP_AI_VIRTUAL_KEY` and `DP_AI_BASE_URL` are injected automatically. Otherwise set at least one model provider key (`ANTHROPIC_API_KEY`, `OPENAI_API_KEY`, `GEMINI_API_KEY`, `XAI_API_KEY`, or Nous Portal).
4. Keep DevPanel's built-in `PASSWORD` set. The entrypoint uses it as Web UI Basic Auth so the gateway can bind `0.0.0.0`.
5. Open the app URL. DevPanel terminates HTTPS in front of the container `$PORT` (default `3000`).

On boot the entrypoint:

1. Maps LiteLLM defaults from `DP_AI_VIRTUAL_KEY` and `DP_AI_BASE_URL` when BYOK credentials are not already set.
2. Runs `.devpanel/custom_package_installer.sh` when that file exists.
3. Starts code-server when `CODES_ENABLE=yes`.
4. If `DP_APP_CMD` is set, `cd`s to `$WEB_ROOT` and runs that command instead of Hermes.
5. Otherwise creates `$HERMES_HOME`, enables the Web UI, sets `webapp.public_url` from `DP_HOSTNAME`, applies Basic Auth when needed, and `exec`s:

```bash
hermes gateway run --listen "0.0.0.0:${PORT:-3000}"
```

### Optional `DP_APP_CMD` override

Set `DP_APP_CMD` only when you want to replace the default Hermes process, for example to keep the container idle for debugging:

```bash
sleep infinity
```

When `DP_APP_CMD` is non-empty, Hermes does **not** start automatically.

## Web UI authentication

Hermes refuses to bind the Web UI to `0.0.0.0` unless a sign-in provider is configured. Binding the public DevPanel port therefore requires auth.

### Automatic Basic Auth from DevPanel `PASSWORD`

If all of the following are true:

- `HERMES_DASHBOARD_BASIC_AUTH_USERNAME` is unset
- `HERMES_DASHBOARD_BASIC_AUTH_PASSWORD` is unset
- `HERMES_DASHBOARD_BASIC_AUTH_PASSWORD_HASH` is unset
- Nous Portal OAuth / OIDC is not enabled (`HERMES_DASHBOARD_OAUTH_CLIENT_ID`, `HERMES_DASHBOARD_OIDC_ISSUER`, `HERMES_DASHBOARD_OIDC_CLIENT_ID`, or `$HERMES_HOME/webapp/sign-in-registration.json`)
- DevPanel `PASSWORD` is set

the entrypoint exports:

```bash
HERMES_DASHBOARD_BASIC_AUTH_USERNAME=admin
HERMES_DASHBOARD_BASIC_AUTH_PASSWORD="$PASSWORD"
```

and stores a generated `HERMES_DASHBOARD_BASIC_AUTH_SECRET` in `$HERMES_HOME/.dashboard_secret` so browser sessions survive restarts.

Sign in with username `admin` and the DevPanel app password.

This fallback does **not** run when you already set Basic Auth variables or enabled Nous OAuth / OIDC, so custom sign-in stays in control.

### Explicit Basic Auth

```bash
HERMES_DASHBOARD_BASIC_AUTH_USERNAME=admin
HERMES_DASHBOARD_BASIC_AUTH_PASSWORD=...
HERMES_DASHBOARD_BASIC_AUTH_SECRET=...   # optional; generated if omitted
```

`HERMES_DASHBOARD_BASIC_AUTH_PASSWORD_HASH` is preferred over a plaintext password when you want to avoid storing the password in the environment.

You can also run `hermes webapp password` inside the container.

Username/password auth is a shared credential. Prefer Nous Portal OAuth for internet-facing apps when you can.

### Nous Portal OAuth

1. Set `DP_HOSTNAME` so the entrypoint writes `webapp.public_url` to `https://$DP_HOSTNAME`.
2. Sign in to Nous Portal and register the Web UI:

```bash
hermes auth add nous
hermes webapp register --public-url "https://$DP_HOSTNAME"
```

Registration is stored in `$HERMES_HOME/webapp/sign-in-registration.json`. After that file exists, the `PASSWORD` Basic Auth fallback stays off.

For declarative deploys you can inject `HERMES_DASHBOARD_OAUTH_CLIENT_ID` instead of registering interactively.

Self-hosted OIDC uses `HERMES_DASHBOARD_OIDC_ISSUER` and `HERMES_DASHBOARD_OIDC_CLIENT_ID` (and optionally `HERMES_DASHBOARD_OIDC_CLIENT_SECRET`).

## LiteLLM default and BYOK

When DevPanel enables the SaaS AI key, it injects a LiteLLM virtual key and proxy URL:

| Variable | Default | Purpose |
| --- | --- | --- |
| `DP_AI_VIRTUAL_KEY` | unset | LiteLLM virtual API key. |
| `DP_AI_BASE_URL` | unset | LiteLLM proxy base URL, for example `https://ai.drupalforge.org` (no trailing slash required). |
| `DP_AI_USE_LITELLM` | enabled | Set to `false`, `0`, or `no` (any case) to disable LiteLLM mapping. |

LiteLLM mapping runs only when `DP_AI_USE_LITELLM` is not disabled **and** both `DP_AI_VIRTUAL_KEY` and `DP_AI_BASE_URL` are non-empty. Trailing slashes on `DP_AI_BASE_URL` are stripped.

Bring Your Own Key (BYOK) always wins:

- If `OPENAI_API_KEY` is already set, `OPENAI_API_KEY` and `OPENAI_BASE_URL` stay unchanged. Otherwise the entrypoint exports `OPENAI_API_KEY=$DP_AI_VIRTUAL_KEY` and `OPENAI_BASE_URL=$DP_AI_BASE_URL/v1` for Hermes Gateway, the OpenAI SDK, and Codex.
- If `ANTHROPIC_API_KEY` or `ANTHROPIC_AUTH_TOKEN` is already set, Anthropic variables stay unchanged. Otherwise the entrypoint exports `ANTHROPIC_AUTH_TOKEN=$DP_AI_VIRTUAL_KEY` and `ANTHROPIC_BASE_URL=$DP_AI_BASE_URL` for Claude Code. LiteLLM mode does **not** set `ANTHROPIC_API_KEY`.
- `LANGCHAIN_API_KEY` is never written; that variable is for LangSmith tracing.
- Provider keys, OAuth logins, and an explicit `model.provider` already stored under `$HERMES_HOME` are left untouched on restart.

Hermes Gateway `v1.1.1` auto-detects the `openai-api` provider from `OPENAI_API_KEY` and sends traffic to `OPENAI_BASE_URL`, so the LiteLLM OpenAI-compatible `/v1` endpoint is enough for Gateway + Web UI. No extra Hermes env var is required. Web UI Basic Auth from `PASSWORD` is independent of this mapping.

To switch from the SaaS LiteLLM default to your own keys, set the provider variables you want (`OPENAI_API_KEY`, `ANTHROPIC_API_KEY`, and so on) in the DevPanel app environment, or save them with `hermes model` / `$HERMES_HOME/.env`. You can also set `DP_AI_USE_LITELLM=false` to ignore the injected LiteLLM secrets.

## Environment variables

| Variable | Default | Purpose |
| --- | --- | --- |
| `PORT` | `3000` if unset | Hermes Gateway + Web UI listen port. Resolved at runtime; the image does not `EXPOSE` a fixed port. |
| `HERMES_HOME` | `${APP_ROOT:-${WEB_ROOT}}/.hermes` | Persistent Hermes config, sessions, memory, and Web UI auth state. Falls back to `/var/www/html/.hermes` only if neither `$APP_ROOT` nor `$WEB_ROOT` is set. |
| `DP_HOSTNAME` | unset | When set, `webapp.public_url` becomes `https://$DP_HOSTNAME`. |
| `DP_APP_CMD` | unset | Optional override. When set, replaces the default Hermes process. |
| `PASSWORD` | unset | DevPanel app password. Used as Basic Auth when no other Web UI auth is configured. |
| `CODES_ENABLE` | `yes` | Start code-server on `CODES_PORT` (`8080`). |
| `DP_AI_VIRTUAL_KEY` | unset | LiteLLM virtual API key injected by DevPanel when the SaaS AI key is enabled. |
| `DP_AI_BASE_URL` | unset | LiteLLM proxy base URL. Trailing slashes are stripped at boot. |
| `DP_AI_USE_LITELLM` | enabled | Set `false`, `0`, or `no` to disable LiteLLM fallback. |
| `ANTHROPIC_API_KEY` | empty | Anthropic / Claude. When set, LiteLLM does not override Anthropic variables. |
| `ANTHROPIC_AUTH_TOKEN` | unset | Bearer token for Anthropic-compatible proxies. LiteLLM sets this only when Anthropic BYOK is empty. |
| `ANTHROPIC_BASE_URL` | unset | Anthropic-compatible API root. LiteLLM sets this to `DP_AI_BASE_URL` when Anthropic BYOK is empty. |
| `OPENAI_API_KEY` | empty | OpenAI. When set, LiteLLM does not override OpenAI variables. |
| `OPENAI_BASE_URL` | unset | OpenAI-compatible API root. LiteLLM sets this to `$DP_AI_BASE_URL/v1` when OpenAI BYOK is empty. |
| `GEMINI_API_KEY` | empty | Google Gemini. |
| `XAI_API_KEY` | empty | xAI Grok. |
| `LANGCHAIN_API_KEY` | empty | LangChain / LangSmith tracing. Not used for LiteLLM. |
| `HERMES_DASHBOARD_BASIC_AUTH_USERNAME` | unset | Explicit Basic Auth username. |
| `HERMES_DASHBOARD_BASIC_AUTH_PASSWORD` | unset | Explicit Basic Auth password. |
| `HERMES_DASHBOARD_BASIC_AUTH_PASSWORD_HASH` | unset | Explicit Basic Auth password hash. |
| `HERMES_DASHBOARD_BASIC_AUTH_SECRET` | generated | Session signing key. Persisted under `$HERMES_HOME` when Basic Auth is active. |
| `HERMES_DASHBOARD_OAUTH_CLIENT_ID` | unset | Nous Portal OAuth client id. Disables the `PASSWORD` fallback. |
| `CLAUDE_CODE_EXECUTABLE` | `/usr/local/bin/claude` | Claude Code binary used by integrations. |

The image also ships `uv`, `ripgrep`, `ffmpeg`, OpenCode (`opencode`), Gemini CLI, Claude Code, Grok CLI, and the common AI SDKs.

## Package versions

Only the main template application is pinned. Hermes Agent is installed from git tag `ARG HERMES_VERSION=v1.1.1`. Bump `HERMES_VERSION` together with [`VERSION`](VERSION) when cutting a release that changes the Hermes Agent version.

AI CLI tools stay on `@latest`:

| Package | Version |
| --- | --- |
| Hermes Agent | `v1.1.1` (`HERMES_VERSION`) |
| `opencode-ai` | `@latest` |
| `@anthropic-ai/claude-code` | `@latest` |
| `@openai/codex` | `@latest` |
| `@google/gemini-cli` | `@latest` |
| `@xai-official/grok` | `@latest` |

## Persistence

Hermes state lives in `HERMES_HOME`. The image leaves `HERMES_HOME` unset so the entrypoint resolves it at runtime to `${APP_ROOT:-${WEB_ROOT}}/.hermes`. If neither `$APP_ROOT` nor `$WEB_ROOT` is set, the fallback is `/var/www/html/.hermes`. On DevPanel that path is on the app volume, so config, chats, skills, and `.dashboard_secret` survive container rebuilds.

Do not store long-lived state under `/opt/hermes`; that tree is the installed application.

## Local run

```bash
docker build -t devpanel/hermes:dev .
docker run --rm -p 3000:3000 -p 8080:8080 \
  -e PORT=3000 \
  -e PASSWORD=changeme \
  -e OPENAI_API_KEY="$OPENAI_API_KEY" \
  -e APP_ROOT=/data \
  -v "$PWD/.hermes-data:/data/.hermes" \
  devpanel/hermes:dev
```

To try the LiteLLM default instead of a personal key:

```bash
docker run --rm -p 3000:3000 -p 8080:8080 \
  -e PORT=3000 \
  -e PASSWORD=changeme \
  -e DP_AI_VIRTUAL_KEY="$DP_AI_VIRTUAL_KEY" \
  -e DP_AI_BASE_URL="https://ai.drupalforge.org" \
  -e APP_ROOT=/data \
  -v "$PWD/.hermes-data:/data/.hermes" \
  devpanel/hermes:dev
```

Open `http://localhost:3000` and sign in as `admin` / `changeme`.

## Release workflow

Image tags come from the [`VERSION`](VERSION) file (`X.Y.Z`).

| Branch | Base image | Tags |
| --- | --- | --- |
| `develop` | `devpanel/nodejs:26-base-rc` | `devpanel/hermes:rc`, `devpanel/hermes:v${VERSION}-rc.${GITHUB_RUN_NUMBER}` |
| `main` | `devpanel/nodejs:26-base` | `devpanel/hermes:latest`, `devpanel/hermes:v${VERSION}` |

On `main`, CI refuses to publish if `devpanel/hermes:v${VERSION}` already exists on Docker Hub. Bump `VERSION` before merging a new release. If the release also changes Hermes Agent, bump `HERMES_VERSION` as well.

The workflow runs on push to `main` and `develop`, and on `workflow_dispatch`.

## CI automation

Required repository secrets:

| Secret | Purpose |
| --- | --- |
| `DOCKERHUB_USERNAME` | Docker Hub login and README description sync |
| `DOCKERHUB_TOKEN` | Docker Hub login and README description sync |
| `ANTHROPIC_API_KEY` | Claude implement / review workflows |
| `PAT_TOKEN` | Push branches, open PRs, and merge with `workflows` scope |

The `develop` branch and labels `ai-task`, `ai-review-round-0` … `ai-review-round-5`, `needs-human-review`, and `release` power the automated implement → review → promote workflow. See [`CLAUDE.md`](CLAUDE.md) for the agent conventions.
