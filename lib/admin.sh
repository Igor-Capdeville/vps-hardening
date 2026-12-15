# shellcheck shell=bash
# Administradores: uma conta por pessoa, todas no grupo vps-admins.
# O SSH aceita só esse grupo (AllowGroups no módulo 40), então incluir ou
# remover alguém do grupo vale na hora, sem recarregar o sshd.
# Requer lib/comum.sh carregado.

VH_GRUPO_ADMIN="vps-admins"
VH_ADMINS_LOG="$VH_ESTADO_DIR/admins.log"

membros_admin() {
  getent group "$VH_GRUPO_ADMIN" | cut -d: -f4 | tr ',' '\n' | grep . || true
}

registrar_admin() { # acao nome
  [[ "$DRY_RUN" == 1 ]] && return 0
  install -d -m 700 "$VH_ESTADO_DIR"
  printf '%s\t%s\t%s\t%s\n' "$(date -Is)" "$1" "$2" "${SUDO_USER:-root}" >> "$VH_ADMINS_LOG"
}

validar_nome_admin() {
  [[ "$1" =~ ^[a-z_][a-z0-9_-]{0,31}$ ]] || morrer "Nome de usuário inválido: '$1' (minúsculas, números, - e _)."
  [[ "$1" != root ]] || morrer "O administrador não pode ser root."
}

# Lê chaves de um arquivo ou de texto e devolve só as que vão funcionar no
# login (mesma lista do PubkeyAcceptedAlgorithms). As recusadas são avisadas.
chaves_validas() {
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

MSG_CHAVE_RECUSADA="Passe o CONTEÚDO da chave pública (a linha que começa com ssh-ed25519, ecdsa-sha2-... ou ssh-rsa), não o caminho do arquivo. Tipos aceitos: ed25519, ecdsa, chaves físicas (sk-) e RSA a partir de ${VH_RSA_MIN_BITS} bits."

# criar_admin <nome> <chaves-validas>
# Cria (ou atualiza) a conta, junta as chaves sem duplicar, coloca nos grupos
# sudo e vps-admins e, se a conta não tiver senha, define uma aleatória em
# SENHA_GERADA (para o sudo e o console de emergência).
criar_admin() {
  local nome="$1" chaves="$2" home_admin ak atual=""
  validar_nome_admin "$nome"
  home_admin="/home/$nome"; ak="$home_admin/.ssh/authorized_keys"

  if id "$nome" >/dev/null 2>&1; then
    ok "Usuário '$nome' já existe."
  else
    run useradd --create-home --shell /bin/bash "$nome"
  fi
  getent group "$VH_GRUPO_ADMIN" >/dev/null || run groupadd --system "$VH_GRUPO_ADMIN"
  run usermod -aG "sudo,$VH_GRUPO_ADMIN" "$nome"

  [[ -f "$ak" ]] && atual="$(cat "$ak")"
  run install -d -m 700 -o "$nome" -g "$nome" "$home_admin/.ssh"
  printf '%s\n%s\n' "$atual" "$chaves" | awk 'NF && !visto[$0]++' | escrever_arquivo "$ak" 600
  run chown "$nome:$nome" "$ak"

  SENHA_GERADA=""
  if [[ "$DRY_RUN" != 1 ]] && [[ "$(passwd -S "$nome" | awk '{print $2}')" != P ]]; then
    SENHA_GERADA="$(head -c 600 /dev/urandom | LC_ALL=C tr -dc 'A-Za-z0-9' | cut -c1-24)"
    echo "$nome:$SENHA_GERADA" | chpasswd
    ok "Senha aleatória definida para '$nome' (aparece no fim)."
  fi
  registrar_admin CRIADO "$nome"
  ok "Administrador '$nome' pronto, com $(grep -c . <<<"$chaves") chave(s)."
}

# remover_admin <nome>  — tira o acesso na hora: trava a conta, tira dos
# grupos, apaga as chaves (com backup) e encerra as sessões abertas.
# A conta e a pasta pessoal ficam, para auditoria.
remover_admin() {
  local nome="$1" ak restantes
  validar_nome_admin "$nome"
  id "$nome" >/dev/null 2>&1 || morrer "Usuário '$nome' não existe."
  membros_admin | grep -qx "$nome" || morrer "'$nome' não está no grupo $VH_GRUPO_ADMIN."
  [[ "$nome" != "${SUDO_USER:-}" ]] || morrer "Você não pode remover a si mesmo. Peça a outro administrador."
  restantes="$(membros_admin | grep -vx "$nome" | grep -c . || true)"
  (( restantes > 0 )) || morrer "'$nome' é o último administrador. Crie outro com novo-admin.sh antes."

  ak="/home/$nome/.ssh/authorized_keys"
  usermod -L -e 1 "$nome"
  gpasswd -d "$nome" "$VH_GRUPO_ADMIN" >/dev/null
  gpasswd -d "$nome" sudo >/dev/null 2>&1 || true
  if [[ -f "$ak" ]]; then salvar_original "$ak"; rm -f "$ak"; fi
  if [[ -f /etc/sudoers.d/90-vps-hardening ]] && grep -q "^$nome " /etc/sudoers.d/90-vps-hardening; then
    salvar_original /etc/sudoers.d/90-vps-hardening
    rm -f /etc/sudoers.d/90-vps-hardening
  fi
  pkill -KILL -u "$nome" 2>/dev/null || true

  if [[ "${ADMIN_USER:-}" == "$nome" ]]; then
    salvar_estado ADMIN_USER "$(membros_admin | head -1)"
  fi
  registrar_admin REMOVIDO "$nome"
  ok "Acesso de '$nome' removido: conta travada, fora dos grupos, sem chaves e sem sessões abertas."
}
