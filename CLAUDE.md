# CLAUDE.md — DevPanel Hermes Agent image

This repo builds and publishes the standalone DevPanel Docker image for [Nous Research Hermes Agent](https://github.com/NousResearch/hermes-agent). The image is published to Docker Hub as `devpanel/hermes`.

## Image conventions

- Base image: `devpanel/nodejs:26-base` (`devpanel/nodejs:26-base-rc` on `develop`).
- Do **not** install Tailscale.
- Install OpenCode globally from `opencode-ai` (CLI binary `opencode`). Do **not** install OpenClaw.
- Install Hermes Agent as an editable checkout in `/opt/hermes` with Python 3.14 via `uv`. PyPI `hermes-agent` is outdated; do not use it.
- Pin the main app and primary CLI packages to exact versions via Dockerfile `ARG`s. Do **not** use floating `@latest` tags. Current pins: `HERMES_VERSION=v1.1.1`, `OPENCODE_VERSION=1.19.6`, `CLAUDE_CODE_VERSION=2.1.358`, `CODEX_VERSION=0.180.0`, `GEMINI_CLI_VERSION=0.74.1`, `GROK_CLI_VERSION=1.0.116`. Bump these `ARG`s alongside `VERSION` for every new SemVer release.
- Set `CLAUDE_CODE_EXECUTABLE=/usr/local/bin/claude`.
- Do not hard-code `EXPOSE` in the Dockerfile. The listen port stays dynamic at runtime.
- Keep the base `PORT=3000` if the base image already sets it. Do not add `HERMES_ENABLE` or a separate `HERMES_PORT`.
- Default runtime: Hermes Gateway + Web UI is the foreground main process on `0.0.0.0:${PORT:-3000}` when `DP_APP_CMD` is unset. Use `$PORT` when provided; default to `3000` only if `PORT` is unset.
- If DevPanel `PASSWORD` is set and no Basic Auth / Nous OAuth / OIDC credentials are already configured, fall back to Basic Auth (`admin` / `$PASSWORD`) so the Web UI can bind `0.0.0.0`.
- `DP_APP_CMD` is an optional override only. Preserve the custom package installer hook and the `code-server` block.
- Do not hard-code `/var/www/html`. DevPanel may set `$APP_ROOT` or `$WEB_ROOT` to another mount path.
- Leave `HERMES_HOME` unset in the image. At runtime it defaults to `${APP_ROOT:-${WEB_ROOT}}/.hermes`, falling back to `/var/www/html/.hermes` only if neither `$APP_ROOT` nor `$WEB_ROOT` is set.

## Versioning and publish

- `VERSION` must be SemVer `X.Y.Z`.
- `main` publishes `devpanel/hermes:latest` and `devpanel/hermes:v${VERSION}`. If `v${VERSION}` already exists on Docker Hub, bump `VERSION` before releasing.
- `develop` publishes `devpanel/hermes:rc` and `devpanel/hermes:v${VERSION}-rc.${GITHUB_RUN_NUMBER}`.

## AI pipeline

1. Label an issue `ai-task`, or comment `@claude` on an issue.
2. `ai-implement.yml` implements from `main` and opens a PR to `develop` with labels `ai-task` and `ai-review-round-0`.
3. `ai-review.yml` reviews against this file. `REVIEW_DECISION: APPROVE` squash-merges into `develop`. `REVIEW_DECISION: REQUEST_CHANGES` runs the fix loop up to round 5, then labels `needs-human-review`.
4. After CI on `develop` passes, `ai-promote.yml` opens a `release` PR from `develop` to `main` for manual merge.

Required secrets: `DOCKERHUB_USERNAME`, `DOCKERHUB_TOKEN`, `ANTHROPIC_API_KEY`, `PAT_TOKEN`.
