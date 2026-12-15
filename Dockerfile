# syntax=docker/dockerfile:1
FROM ubuntu:24.04

ENV DEBIAN_FRONTEND=noninteractive \
    LANG=pt_BR.UTF-8 \
    LC_ALL=pt_BR.UTF-8 \
    LANGUAGE=pt_BR:pt:en \
    DISPLAY=:99 \
    NOVNC_PORT=6080 \
    BROWSER=/usr/local/bin/chrome-nosandbox

# 1. Dependências do Electron, Xvfb, D-Bus, VNC, UTF-8/Clipboard, Git e GitHub CLI
RUN apt-get -o Acquire::Retries=5 update \
    && apt-get -o Acquire::Retries=5 install -y --no-install-recommends --fix-missing \
    ca-certificates \
    curl \
    git \
    jq \
    locales \
    autocutsel \
    xclip \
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
    && sed -i '/pt_BR.UTF-8/s/^# //g' /etc/locale.gen \
    && sed -i '/en_US.UTF-8/s/^# //g' /etc/locale.gen \
    && locale-gen \
    && mkdir -p -m 755 /etc/apt/keyrings \
    && curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg | tee /etc/apt/keyrings/githubcli-archive-keyring.gpg > /dev/null \
    && chmod go+r /etc/apt/keyrings/githubcli-archive-keyring.gpg \
    && echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" | tee /etc/apt/sources.list.d/github-cli.list > /dev/null \
    && apt-get -o Acquire::Retries=5 update \
    && apt-get -o Acquire::Retries=5 install -y --no-install-recommends gh \
    && rm -rf /var/lib/apt/lists/*

# 1.1 Instala Google Chrome e configura wrappers para x-www-browser e xdg-open
RUN ARCH="$(dpkg --print-architecture)" \
    && if [ "$ARCH" = "amd64" ]; then \
         curl -fsSL https://dl.google.com/linux/direct/google-chrome-stable_current_amd64.deb -o /tmp/chrome.deb \
         && apt-get -o Acquire::Retries=5 update \
         && apt-get -o Acquire::Retries=5 install -y --no-install-recommends /tmp/chrome.deb \
         && rm -f /tmp/chrome.deb \
         && rm -rf /var/lib/apt/lists/* \
         && printf '#!/bin/sh\nexec google-chrome --no-sandbox --disable-dev-shm-usage --user-data-dir=/tmp/chrome-profile "$@" >/tmp/chrome.log 2>&1 &\n' > /usr/local/bin/chrome-nosandbox \
         && chmod +x /usr/local/bin/chrome-nosandbox \
         && cp /usr/local/bin/chrome-nosandbox /usr/local/bin/xdg-open \
         && chmod +x /usr/local/bin/xdg-open \
         && update-alternatives --install /usr/bin/x-www-browser x-www-browser /usr/local/bin/chrome-nosandbox 200 \
         && update-alternatives --set x-www-browser /usr/local/bin/chrome-nosandbox; \
       fi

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
# e adiciona sincronização automática de clipboard via clique/Ctrl+V
RUN printf '<!doctype html><meta http-equiv="refresh" content="0; url=/vnc.html?autoconnect=true&resize=scale">' > /usr/share/novnc/index.html

RUN cat <<'EOF' > /usr/share/novnc/clipboard-sync.js
(function () {
  async function syncClipboardToVNC() {
    if (!navigator.clipboard || !navigator.clipboard.readText) return;
    try {
      const text = await navigator.clipboard.readText();
      const el = document.getElementById("noVNC_clipboard_text");
      if (el && typeof text === "string" && text.length > 0 && el.value !== text) {
        el.value = text;
        el.dispatchEvent(new Event("change", { bubbles: true }));
      }
    } catch (_) {}
  }

  window.addEventListener("pointerdown", () => { syncClipboardToVNC(); }, true);

  window.addEventListener("keydown", async (e) => {
    if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === "v") {
      await syncClipboardToVNC();
    }
  }, true);
})();
EOF

RUN sed -i 's|</body>|<script src="clipboard-sync.js"></script></body>|' /usr/share/novnc/vnc.html

USER openbot
WORKDIR /workspace

EXPOSE 6080

ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]