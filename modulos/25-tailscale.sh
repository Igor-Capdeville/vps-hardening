# shellcheck shell=bash
# Tailscale: canal administrativo opcional, somado ao WireGuard ou no lugar dele
# (--vpn tailscale|ambos). O SSH continua sendo o OpenSSH endurecido pelo
# módulo 40, escutando também em tailscale0; o "Tailscale SSH" fica desligado.
#
# --netfilter-mode=off: o Tailscale não mexe no iptables. Sem isso ele cria
# regras próprias que podem liberar portas para a rede Tailscale por fora do
# UFW. Assim o UFW continua sendo o único dono do firewall.

TS_KEYRING="/usr/share/keyrings/tailscale-archive-keyring.gpg"
TS_LISTA="/etc/apt/sources.list.d/tailscale.list"
TS_REPO="https://pkgs.tailscale.com/stable/ubuntu"

ts_conectado() {
  tailscale status --json 2>/dev/null \
    | python3 -c 'import json,sys; sys.exit(json.load(sys.stdin).get("BackendState") != "Running")' 2>/dev/null
}

_ts_instalar() {
  local codinome tmp
  # shellcheck source=/dev/null
  codinome="$(source /etc/os-release; echo "$VERSION_CODENAME")"
  if [[ "$DRY_RUN" == 1 ]]; then
    info "[dry-run] instalaria o Tailscale pelo repositório oficial ($TS_REPO/$codinome)"
    return 0
  fi
  tmp="$(mktemp)"
  # Repositório oficial com chave GPG (nada de "curl | sh"). Versão do Ubuntu
  # recém-lançada pode ainda não ter repositório: cai para a LTS anterior.
  if ! curl -fsSL "$TS_REPO/$codinome.noarmor.gpg" -o "$tmp"; then
    aviso "O repositório do Tailscale ainda não tem '$codinome'; usando o da 24.04 (noble)."
    codinome="noble"
    curl -fsSL "$TS_REPO/$codinome.noarmor.gpg" -o "$tmp" || { rm -f "$tmp"; morrer "Não consegui baixar a chave do repositório do Tailscale."; }
  fi
  salvar_original "$TS_KEYRING"
  install -m 644 "$tmp" "$TS_KEYRING"; rm -f "$tmp"
  curl -fsSL "$TS_REPO/$codinome.tailscale-keyring.list" | escrever_arquivo "$TS_LISTA" 644
  apt-get update -qq
  apt-get install -y -qq tailscale
}

mod_25_tailscale() {
  titulo "25 · Tailscale"
  if command -v tailscale >/dev/null 2>&1; then
    ok "Tailscale já instalado."
  else
    _ts_instalar
  fi
  run systemctl enable --now tailscaled

  if [[ "$DRY_RUN" == 1 ]]; then
    info "[dry-run] conectaria a VPS ao Tailscale (auth key pedida na hora; --ssh=false, --netfilter-mode=off)"
    return 0
  fi

  local -a args=(up --hostname "$(hostname)" --ssh=false --accept-dns=false --netfilter-mode=off)
  if ts_conectado; then
    # Já conectado: só garante as opções de segurança.
    tailscale set --ssh=false --accept-dns=false 2>/dev/null || aviso "Confira manualmente: tailscale set --ssh=false --accept-dns=false"
    tailscale set --netfilter-mode=off 2>/dev/null || aviso "Confira manualmente: o Tailscale deve rodar com --netfilter-mode=off"
    ok "Tailscale já estava conectado."
  else
    local chave="" tmp
    if [[ -t 0 ]]; then
      echo
      read -rs -p "Cole a auth key do Tailscale (não aparece na tela). Deixe vazio para entrar pelo navegador: " chave
      echo
    fi
    if [[ -n "$chave" ]]; then
      # A chave vai por arquivo temporário, nunca na linha de comando
      # (onde ficaria visível no histórico e na lista de processos).
      tmp="$(mktemp)"; chmod 600 "$tmp"; printf '%s' "$chave" > "$tmp"; chave=""
      tailscale "${args[@]}" --auth-key="file:$tmp" || { shred -u "$tmp"; morrer "O Tailscale recusou a auth key."; }
      shred -u "$tmp"
    else
      info "Abra o link que vai aparecer, entre na sua conta Tailscale e aprove esta VPS. O script espera."
      tailscale "${args[@]}" || morrer "Não consegui conectar ao Tailscale."
    fi
  fi

  local ip; ip="$(tailscale ip -4 2>/dev/null | head -1)"
  [[ -n "$ip" ]] || morrer "Tailscale conectado, mas sem IP. Veja: tailscale status"
  salvar_estado TS_IP "$ip"
  ok "Tailscale conectado: esta VPS é $ip na sua rede Tailscale."
}
