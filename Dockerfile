ARG BASE_IMAGE=devpanel/nodejs:26-base
FROM ${BASE_IMAGE}

# Debian Bookworm + Node 26, user www (UID/GID 1000), passwordless sudo,
# code-server on 8080, default PORT=3000. Do not override PORT here.

USER root

# Hermes runtime tools
RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        ripgrep \
        ffmpeg \
    && rm -rf /var/lib/apt/lists/*

# Official uv binary on PATH for every user
RUN curl -LsSf https://astral.sh/uv/install.sh \
      | env UV_INSTALL_DIR=/usr/local/bin UV_NO_MODIFY_PATH=1 sh \
    && uv --version

ARG CODEX_VERSION=0.180.0
ARG OPENCODE_VERSION=1.19.6
ARG GEMINI_CLI_VERSION=0.74.1
ARG CLAUDE_CODE_VERSION=2.1.358
ARG GROK_CLI_VERSION=1.0.116
ARG HERMES_VERSION=v1.1.1

# AI SDKs + Codex
RUN npm install -g \
    @anthropic-ai/sdk \
    openai \
    @openai/codex@${CODEX_VERSION} \
    @google/genai \
    @ai-sdk/xai \
    ai \
    langchain

# OpenCode requires --allow-scripts for its native binary setup
RUN npm install -g --allow-scripts=opencode-ai opencode-ai@${OPENCODE_VERSION} \
    && opencode --version

# AI coding CLIs: Gemini CLI, Claude Code, Grok CLI
RUN npm install -g \
      @google/gemini-cli@${GEMINI_CLI_VERSION} \
      @anthropic-ai/claude-code@${CLAUDE_CODE_VERSION} \
      @xai-official/grok@${GROK_CLI_VERSION} \
      --allow-scripts=@anthropic-ai/claude-code,@xai-official/grok \
    && gemini --version && claude --version && grok --version \
    && rm -rf /root/.grok

ENV CLAUDE_CODE_EXECUTABLE=/usr/local/bin/claude

# Hermes Agent (PyPI hermes-agent is outdated; editable install from the git tag)
ENV UV_PYTHON_INSTALL_DIR=/opt/hermes/python
RUN git clone --depth 1 --branch "${HERMES_VERSION}" \
      https://github.com/NousResearch/hermes-agent.git /opt/hermes \
    && uv python install 3.14 \
    && uv venv --python 3.14 /opt/hermes/.venv \
    && VIRTUAL_ENV=/opt/hermes/.venv uv pip install --no-cache -e '/opt/hermes[web]' \
    && ln -sf /opt/hermes/.venv/bin/hermes /usr/local/bin/hermes \
    && ln -sf /opt/hermes/.venv/bin/hermes-acp /usr/local/bin/hermes-acp \
    && if [ -e /opt/hermes/.venv/bin/hermes-agent ]; then \
         ln -sf /opt/hermes/.venv/bin/hermes-agent /usr/local/bin/hermes-agent; \
       fi \
    && hermes --version \
    && HERMES_HOME=/tmp/hermes-build hermes webapp --build-only \
    && rm -rf /opt/hermes/.build /tmp/hermes-build \
    && uv cache clean \
    && rm -rf /root/.cache/uv /root/.npm /tmp/hermes-build \
    && chown -R www:www /opt/hermes \
    && chmod -R a+rX /opt/hermes

ENV PYTHONUNBUFFERED=1 \
    PYTHONDONTWRITEBYTECODE=1 \
    ANTHROPIC_API_KEY="" \
    OPENAI_API_KEY="" \
    GEMINI_API_KEY="" \
    XAI_API_KEY="" \
    LANGCHAIN_API_KEY=""

COPY scripts /scripts
RUN chmod +x /scripts/docker-entrypoint.sh

USER www

CMD ["/bin/bash", "-c", "/scripts/docker-entrypoint.sh"]
