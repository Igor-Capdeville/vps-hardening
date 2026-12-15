# shellcheck shell=bash
# Cria o administrador principal (sudo + grupo vps-admins) com a chave SSH dele.
# Outros administradores: ferramentas/novo-admin.sh.

mod_10_usuario() {
  titulo "10 · Usuário administrador"
  validar_nome_admin "$ADMIN_USER"

  # De onde vêm as chaves: --chave-ssh, ou as que o usuário/root já têm.
  local chaves="" home_admin="/home/$ADMIN_USER"
  if [[ -n "${CHAVE_SSH:-}" ]]; then
    chaves="$(chaves_validas "$CHAVE_SSH")"
    [[ -n "$chaves" ]] || morrer "Nenhuma chave SSH aceita em --chave-ssh. $MSG_CHAVE_RECUSADA"
  elif [[ -s "$home_admin/.ssh/authorized_keys" ]]; then
    chaves="$(chaves_validas "$home_admin/.ssh/authorized_keys")"
  elif [[ -s /root/.ssh/authorized_keys ]]; then
    chaves="$(chaves_validas /root/.ssh/authorized_keys)"
    if [[ -n "$chaves" ]]; then
      aviso "Usando as chaves que hoje estão no root. Elas podem ter sido colocadas pelo provedor. Confira se a SUA está aqui:"
      ssh-keygen -lf /dev/stdin <<<"$chaves" | sed 's/^/      /' >&2
      aviso "Se não reconhecer nenhuma, cancele e rode de novo com --chave-ssh \"ssh-ed25519 AAAA...\"."
    fi
  fi
  [[ -n "$chaves" ]] || morrer "Nenhuma chave SSH encontrada. Passe a sua chave pública com --chave-ssh \"ssh-ed25519 AAAA...\"."

  criar_admin "$ADMIN_USER" "$chaves"

  # sudo: com senha por padrão (a mesma senha entra no console de emergência).
  if [[ "${SUDO_SEM_SENHA:-0}" == 1 ]]; then
    local sudoers="/etc/sudoers.d/90-vps-hardening"
    echo "$ADMIN_USER ALL=(ALL) NOPASSWD:ALL" | escrever_arquivo "$sudoers" 440
    [[ "$DRY_RUN" == 1 ]] || visudo -cf "$sudoers" >/dev/null || { rm -f "$sudoers"; morrer "sudoers inválido; nada foi aplicado."; }
    aviso "sudo sem senha ativado para '$ADMIN_USER'. A senha gerada continua valendo para o console de emergência."
  fi

  salvar_estado ADMIN_USER "$ADMIN_USER"
}
