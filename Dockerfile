# syntax=docker/dockerfile:1
FROM ubuntu:24.04

ENV DEBIAN_FRONTEND=noninteractive \
    LANG=C.UTF-8 \
    LC_ALL=C.UTF-8 \
    DISPLAY=:99 \
    NOVNC_PORT=6080

# 1. Dependências do Electron, Xvfb, D-Bus, gerenciador de janelas leve e acesso web (x11vnc + noVNC)
RUN apt-get -o Acquire::Retries=5 update \
    && apt-get -o Acquire::Retries=5 install -y --no-install-recommends --fix-missing \
    ca-certificates \
    curl \
    jq \
    xvfb \
    x11vnc \
    novnc \
    websockify \
    openbox \
    dbus \
    dbus-x11 \
    libnss3 \
    libatk1.0-0 \
    libatk-bridge2.0-0 \
    libcups2t64 \
    libdrm2 \
    libxkbcommon0 \
    libxcomposite1 \
    libxdamage1 \
    libxfixes3 \
    libxrandr2 \
    libgbm1 \
    libasound2t64 \
    libgtk-3-0t64 \
    libxshmfence1 \
    fonts-liberation \
    xdg-utils \
    && rm -rf /var/lib/apt/lists/*

# 2. Usuário não-root e diretórios de runtime
RUN groupadd --system openbot \
    && useradd --system --gid openbot --create-home --home-dir /home/openbot --shell /bin/bash openbot \
    && mkdir -p /opt/openbot /run/openbot /workspace \
    && chown -R openbot:openbot /opt/openbot /run/openbot /home/openbot /workspace

# 3. Baixa e extrai a última release oficial do OpenBot
RUN ARCH="$(dpkg --print-architecture)" \
    && if [ "$ARCH" = "amd64" ]; then \
         ASSET_PATTERN="OpenBot-.*-x86_64\\.AppImage$"; \
       elif [ "$ARCH" = "arm64" ]; then \
         ASSET_PATTERN="OpenBot-.*-arm64\\.AppImage$"; \
       else \
         echo "Arquitetura não suportada: $ARCH" && exit 1; \
       fi \
    && RELEASE_JSON="$(curl -fsSL https://api.github.com/repos/nightly-labs/openbot/releases/latest)" \
    && DOWNLOAD_URL="$(printf '%s' "$RELEASE_JSON" | jq -r --arg pat "$ASSET_PATTERN" '.assets[] | select(.name | test($pat)) | .browser_download_url' | head -n1)" \
    && test -n "$DOWNLOAD_URL" \
    && curl -fsSL "$DOWNLOAD_URL" -o /tmp/openbot.AppImage \
    && chmod +x /tmp/openbot.AppImage \
    && cd /opt/openbot \
    && /tmp/openbot.AppImage --appimage-extract \
    && rm -f /tmp/openbot.AppImage \
    && chown -R openbot:openbot /opt/openbot

# 4. Copia o entrypoint e normaliza LF
COPY --chown=openbot:openbot entrypoint.sh /usr/local/bin/entrypoint.sh
RUN sed -i 's/\r$//' /usr/local/bin/entrypoint.sh \
    && chmod +x /usr/local/bin/entrypoint.sh
# 5. Redireciona a raiz http://localhost:6080 direto para o cliente noVNC conectado
RUN printf '<!doctype html><meta http-equiv="refresh" content="0; url=/vnc.html?autoconnect=true&resize=scale">' > /usr/share/novnc/index.html

USER openbot
WORKDIR /workspace

EXPOSE 6080

ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]