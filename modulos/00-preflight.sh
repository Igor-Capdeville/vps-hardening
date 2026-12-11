# shellcheck shell=bash
# Verifica o sistema e mostra o que existe antes de mexer em qualquer coisa.

mod_00_preflight() {
  titulo "00 · Preflight"
  exigir_root

  # shellcheck source=/dev/null
  source /etc/os-release
  [[ "${ID:-}" == "ubuntu" ]] || morrer "Sistema não suportado: ${PRETTY_NAME:-desconhecido}. Só Ubuntu LTS."
  [[ "${VERSION:-}" == *LTS* ]] || morrer "$PRETTY_NAME não é LTS. Suportado: Ubuntu 24.04 LTS ou mais novo."
  (( ${VERSION_ID%%.*} >= 24 )) || morrer "$PRETTY_NAME é antigo demais. Suportado: Ubuntu 24.04 LTS ou mais novo."
  ok "$PRETTY_NAME"

  command -v systemctl >/dev/null || morrer "systemd não encontrado."
  command -v sshd >/dev/null || morrer "OpenSSH server não encontrado."

  info "Portas escutando agora:"
  ss -Htlnu | awk '{printf "    %-5s %s\n", $1, $5}' | sort -u

  local origens; origens="$(origens_ssh | tr '\n' ' ')"
  if [[ -n "${origens// }" ]]; then
    info "Sessões SSH ativas vindas de: $origens"
  fi

  local contas
  contas="$(for h in /root /home/*; do if [[ -s "$h/.ssh/authorized_keys" ]]; then basename "$h"; fi; done | tr '\n' ' ')"
  [[ -n "${contas// }" ]] && info "Contas com chave SSH: $contas"
  if [[ -n "${ADMIN_USER:-}" ]]; then
    aviso "Depois deste script, SÓ o usuário '$ADMIN_USER' entra por SSH (AllowUsers). Root e as demais contas ficam bloqueados."
  fi

  if [[ -z "${ENDPOINT:-}" ]]; then
    ENDPOINT="$(ip -4 route get 1.1.1.1 2>/dev/null | grep -oP 'src \K\S+' || true)"
    if [[ -z "$ENDPOINT" ]] || ip_privado "$ENDPOINT"; then
      morrer "Não consegui descobrir o IP público (achei '${ENDPOINT:-nada}'). Informe com --endpoint <ip-ou-dominio>."
    fi
    info "IP público detectado para o WireGuard: $ENDPOINT"
  fi

  iniciar_backup
  [[ "$DRY_RUN" == 1 ]] || info "Backups desta execução: $VH_BACKUP_DIR"

  aviso "Antes de continuar: tire um snapshot da VPS no painel do provedor e confirme que o console web (VNC/serial) funciona. Ele é o acesso de emergência."
}
