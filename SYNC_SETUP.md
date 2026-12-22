# Guia de Configuração — Alternância entre Máquinas (Máquina 1 ↔ Máquina 2)

Este guia cobre:

1. A primeira transferência do estado (via `openbot-state.tar.gz`) da Máquina 1 para a Máquina 2.
2. O pareamento do Syncthing para sincronizar `./openbot-data` (e opcionalmente `./workspace`) continuamente.
3. A regra operacional obrigatória para evitar corrupção do banco SQLite.

A partir de agora os dados persistem em `./openbot-data` (bind mount para `/home/openbot`), não mais em um volume Docker nomeado.

---

## 0. Pré-requisitos (ambas as máquinas)

- Docker Desktop (Windows) com WSL2.
- Git.
- Node.js + npm (para os scripts de ciclo de vida do `package.json`).
- O repositório clonado no mesmo caminho relativo (ex.: `C:\Users\<user>\Documents\project\daPLANCK\OpenBot`).
- Um `.env` válido com `GITHUB_TOKEN` (use `.env.example` como base). **O `.env` nunca é commitado** — copie/cole o token manualmente entre máquinas.

Scripts disponíveis (compatíveis com PowerShell e Git Bash):

| Comando | Ação |
|---|---|
| `npm run build:docker` | Sobe o container reconstruindo a imagem |
| `npm run up:docker` | Sobe o container (sem rebuild) |
| `npm run down:docker` | Para e remove o container |
| `npm run logs:docker` | Acompanha os logs |
| `npm run gh:status` | Verifica a autenticação do GitHub CLI no container |

---

## 1. Primeira transferência de estado (uso único do `openbot-state.tar.gz`)

O arquivo `openbot-state.tar.gz` (gerado na Máquina 1 a partir do antigo volume Docker) é usado **uma única vez** para inicializar a Máquina 2. **Depois disso ele deve ser removido em ambas as máquinas.**

### Máquina 2 — preparação

```powershell
cd C:\Users\<user>\Documents\project\daPLANCK\OpenBot
git pull origin main
docker compose down -v   # remove containers e volumes residuais (não afeta ./openbot-data)
```

> ⚠️ `down -v` remove volumes nomeados (como o antigo `openbot_data`). O bind mount `./openbot-data` é uma pasta local e não é afetado.

### Máquina 1 — transferir o arquivo

Copie `openbot-state.tar.gz` para a Máquina 2 por qualquer canal seguro (pendrive, SCP, compartilhamento de rede). Exemplo com `scp` (ajuste o IP/destino):

```powershell
scp .\openbot-state.tar.gz usuario@<ip-maquina2>:C:/Users/<user>/Documents/project/daPLANCK/OpenBot/
```

### Máquina 2 — extrair e subir

```powershell
cd C:\Users\<user>\Documents\project\daPLANCK\OpenBot
tar -xzf openbot-state.tar.gz    # cria/restaura ./openbot-data
Remove-Item .\openbot-state.tar.gz   # remover o .tar.gz
npm run up:docker
docker exec openbot-team gh auth status   # confirmar que o token do .env está autenticado
```

### Máquina 1 — limpeza

```powershell
Remove-Item .\openbot-state.tar.gz   # remover o .tar.gz também aqui
```

O arquivo está no `.gitignore`, então ele nunca deve aparecer no Git — a remoção é apenas higiene local.

---

## 2. Pareamento do Syncthing

### 2.1 Instalação (se ainda não instalado)

```powershell
winget install --id Syncthing.Syncthing -e --accept-package-agreements --accept-source-agreements
```

Se o winget pedir confirmação interativa, rode o comando acima manualmente em um terminal e aceite os termos. Verifique com `where syncthing` (ou `syncthing --version`) — **note que o PATH só é atualizado em terminais abertos após a instalação** (na Máquina 1 o executável ficou em `%LOCALAPPDATA%\Microsoft\WinGet\Packages\Syncthing.Syncthing_Microsoft.Winget.Source_8wekyb3d8bbwe\syncthing-windows-amd64-v2.2.0\syncthing.exe`).

### 2.2 Rodar em ambas as máquinas

A interface Web fica em **http://127.0.0.1:8384**.

```powershell
syncthing
```

### 2.2.1 Iniciar com o Windows automaticamente, 100% oculto (recomendado)

Crie uma tarefa agendada em **modo S4U** ("executar esteja o usuário logado ou não") — é isso que garante **nenhuma janela** no login. **Rode o PowerShell abaixo como Administrador** (o `LogonType S4U` exige elevação). Ajuste `$exe` e o nome do usuário se necessário:

```powershell
$exe = "C:\Users\<user>\AppData\Local\Microsoft\WinGet\Packages\Syncthing.Syncthing_Microsoft.Winget.Source_8wekyb3d8bbwe\syncthing-windows-amd64-v2.2.0\syncthing.exe"
$action    = New-ScheduledTaskAction -Execute $exe -Argument "--no-browser"
$trigger   = New-ScheduledTaskTrigger -AtLogOn -User "<user>"
$settings  = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero) -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 1)
$principal = New-ScheduledTaskPrincipal -UserId "<user>" -LogonType S4U
Register-ScheduledTask -TaskName "Syncthing Autostart" -Action $action -Trigger $trigger -Settings $settings -Principal $principal -Description "Inicia o Syncthing oculto no logon (OpenBot sync)" -Force
```

> ⚠️ **Importante**: se a tarefa for criada sem o `-Principal ... -LogonType S4U` (modo interativo padrão), uma **janela de console preta** aparece a cada login — esse foi o problema original na Máquina 1. Com `S4U`, o Syncthing roda em sessão oculta: sem janela, e a interface continua acessível em http://127.0.0.1:8384.

Para verificar: `Get-ScheduledTask -TaskName "Syncthing Autostart"` (estado `Ready`) e http://127.0.0.1:8384 respondendo. **Alternativa sem admin** (janela oculta, porém menos robusta): atalho na pasta `shell:startup` com destino `powershell -WindowStyle Hidden -Command "Start-Process 'C:\...\syncthing.exe' -ArgumentList '--no-browser' -WindowStyle Hidden"`.

### 2.3 Pareamento

1. Na **Máquina 1**, abra http://127.0.0.1:8384 → **Actions → Show ID** e copie o Device ID.
2. Na **Máquina 2**, abra http://127.0.0.1:8384 → **Add Remote Device**, cole o ID da Máquina 1, dê um nome (ex.: "Máquina 1") e salve.
3. Volte à Máquina 1: aparecerá uma notificação de novo dispositivo — **Add Device** e confirme.
4. Repita o processo inverso (ID da Máquina 2 adicionado na Máquina 1) se necessário — o Syncthing confirma os dois lados automaticamente após o primeiro pareamento.

### 2.4 Compartilhar a pasta `./openbot-data`

Na **Máquina 1** (que já tem os dados):

1. **Add Folder** → caminho: `C:\Users\vini\Documents\project\daPLANCK\OpenBot\openbot-data` (ajuste o caminho na Máquina 2 para o equivalente local).
2. Dê um rótulo, ex.: `OpenBot Data`.
3. Em **Sharing**, marque a Máquina 2.
4. Salve.

Na **Máquina 2**: aparecerá a notificação de nova pasta — **Add** com o mesmo caminho local (`...\OpenBot\openbot-data`) e aceite.

### 2.5 Opcional: compartilhar `./workspace`

Repita o item 2.4 para a pasta `workspace` (código de trabalho sincronizado). Não sincronize `.env` — ele contém o token e é transferido manualmente.

> ⚠️ Nunca sincronize `openbot-data` enquanto o container estiver rodando em **ambas** as máquinas simultaneamente (veja a regra abaixo).

---

## 3. ⚠️ Regra operacional OBRIGATÓRIA (integridade do SQLite)

O estado da aplicação inclui bancos SQLite, que **corrompem** se gravados por dois processos ao mesmo tempo ou sincronizados no meio de uma escrita.

**Ao trocar de computador, SEMPRE:**

1. Na máquina que você está **deixando**:
   ```powershell
   npm run down:docker
   ```
   (aguarde o Syncthing terminar de sincronizar — ícone verde/check na interface Web)
2. Na máquina que você está **assumindo**:
   ```powershell
   git pull
   npm run up:docker
   ```

**Nunca** rode o container nas duas máquinas ao mesmo tempo. A pasta `openbot-data` só deve ser escrita por uma máquina por vez.

---

## 4. Verificação rápida (checklist)

- [ ] `git status` não lista `openbot-data/`, `openbot-state.tar.gz` nem `.env`.
- [ ] `docker ps` mostra `openbot-team` rodando.
- [ ] `docker inspect openbot-team --format '{{ json .Mounts }}'` mostra `./openbot-data` → `/home/openbot`.
- [ ] `docker exec openbot-team gh auth status` autenticado com o novo token.
- [ ] Syncthing pareado e pasta `openbot-data` compartilhada.
