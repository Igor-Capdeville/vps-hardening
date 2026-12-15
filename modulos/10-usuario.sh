# shellcheck shell=bash
# Cria o usuário administrador (sudo) e instala a chave SSH dele.

# Lê chaves de um arquivo ou de texto e devolve só as que vão funcionar no
# login (mesma lista do PubkeyAcceptedAlgorithms). As recusadas são avisadas.
_chaves_validas() {
  local origem="$1" linha motivo
  local -a linhas
  if [[ -f "$origem" ]]; then mapfile -t linhas < "$origem"; else mapfile -t linhas <<<"$origem"; fi
  for linha in "${linhas[@]}"; do
    linha="${linha%$'\r'}"   # chave colada do Windows vem com \r no fim
    [[ -z "$linha" || "$linha" == \#* ]] && continue
    motivo="$(motivo_recusa_chave "$linha")"
    if [[ -z "$motivo" ]]; then
      echo "$linha"
    else
      aviso "Chave ignorada (${motivo}): ${linha:0:40}..."
    fi
  done
  return 0
}

mod_10_usuario() {
  titulo "10 · Usuário administrador"
  [[ -n "${ADMIN_USER:-}" ]] || morrer "Informe o usuário administrador com --usuario <nome>."
  [[ "$ADMIN_USER" =~ ^[a-z_][a-z0-9_-]{0,31}$ ]] || morrer "Nome de usuário inválido: $ADMIN_USER"
  [[ "$ADMIN_USER" != root ]] || morrer "O administrador não pode ser root."

  # De onde vêm as chaves: --chave-ssh, ou as que o usuário/root já têm.
  local chaves="" home_admin="/home/$ADMIN_USER"
  if [[ -n "${CHAVE_SSH:-}" ]]; then
    chaves="$(_chaves_validas "$CHAVE_SSH")"
    [[ -n "$chaves" ]] || morrer "Nenhuma chave SSH aceita em --chave-ssh. Passe o CONTEÚDO da chave pública (a linha que começa com ssh-ed25519, ecdsa-sha2-... ou ssh-rsa), não o caminho do arquivo. Tipos aceitos: ed25519, ecdsa, chaves físicas (sk-) e RSA a partir de ${VH_RSA_MIN_BITS} bits."
  elif [[ -s "$home_admin/.ssh/authorized_keys" ]]; then
    chaves="$(_chaves_validas "$home_admin/.ssh/authorized_keys")"
  elif [[ -s /root/.ssh/authorized_keys ]]; then
    chaves="$(_chaves_validas /root/.ssh/authorized_keys)"
    if [[ -n "$chaves" ]]; then
      aviso "Usando as chaves que hoje estão no root. Elas podem ter sido colocadas pelo provedor. Confira se a SUA está aqui:"
      ssh-keygen -lf /dev/stdin <<<"$chaves" | sed 's/^/      /' >&2
      aviso "Se não reconhecer nenhuma, cancele e rode de novo com --chave-ssh \"ssh-ed25519 AAAA...\"."
    fi
  fi
  [[ -n "$chaves" ]] || morrer "Nenhuma chave SSH encontrada. Passe a sua chave pública com --chave-ssh \"ssh-ed25519 AAAA...\"."

  if id "$ADMIN_USER" >/dev/null 2>&1; then
    ok "Usuário '$ADMIN_USER' já existe."
  else
    run useradd --create-home --shell /bin/bash "$ADMIN_USER"
  fi
  run usermod -aG sudo "$ADMIN_USER"

  # authorized_keys: junta as chaves novas com as existentes, sem duplicar.
  local ak="$home_admin/.ssh/authorized_keys" atual=""
  [[ -f "$ak" ]] && atual="$(cat "$ak")"
  run install -d -m 700 -o "$ADMIN_USER" -g "$ADMIN_USER" "$home_admin/.ssh"
  printf '%s\n%s\n' "$atual" "$chaves" | awk 'NF && !visto[$0]++' | escrever_arquivo "$ak" 600
  run chown "$ADMIN_USER:$ADMIN_USER" "$ak"

  # sudo: com senha por padrão (a mesma senha entra no console de emergência).
  if [[ "${SUDO_SEM_SENHA:-0}" == 1 ]]; then
    local sudoers="/etc/sudoers.d/90-vps-hardening"
    echo "$ADMIN_USER ALL=(ALL) NOPASSWD:ALL" | escrever_arquivo "$sudoers" 440
    [[ "$DRY_RUN" == 1 ]] || visudo -cf "$sudoers" >/dev/null || { rm -f "$sudoers"; morrer "sudoers inválido; nada foi aplicado."; }
    aviso "sudo sem senha ativado. Lembre de definir uma senha (passwd) para entrar pelo console de emergência."
  elif [[ "$DRY_RUN" != 1 ]] && [[ "$(passwd -S "$ADMIN_USER" | awk '{print $2}')" != P ]]; then
    SENHA_GERADA="$(head -c 600 /dev/urandom | LC_ALL=C tr -dc 'A-Za-z0-9' | cut -c1-24)"
    echo "$ADMIN_USER:$SENHA_GERADA" | chpasswd
    ok "Senha aleatória definida para '$ADMIN_USER' (aparece no resumo final)."
  fi

  salvar_estado ADMIN_USER "$ADMIN_USER"
  ok "Administrador '$ADMIN_USER' pronto, com $(grep -c . <<<"$chaves") chave(s)."
}
