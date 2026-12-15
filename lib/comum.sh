# shellcheck shell=bash
# Funções compartilhadas por harden.sh e pelas ferramentas.

VH_ESTADO_DIR="/etc/vps-hardening"
VH_ESTADO="$VH_ESTADO_DIR/estado.conf"
VH_PORTAS="$VH_ESTADO_DIR/portas.log"
VH_BACKUP_RAIZ="/var/backups/vps-hardening"
DRY_RUN="${DRY_RUN:-0}"

if [[ -t 1 ]]; then
  C_AZUL=$'\e[34m'; C_VERDE=$'\e[32m'; C_AMARELO=$'\e[33m'; C_VERM=$'\e[31m'; C_NEGRITO=$'\e[1m'; C_FIM=$'\e[0m'
else
  C_AZUL=''; C_VERDE=''; C_AMARELO=''; C_VERM=''; C_NEGRITO=''; C_FIM=''
fi

info()   { printf '%s[i]%s %s\n' "$C_AZUL" "$C_FIM" "$*"; }
ok()     { printf '%s[ok]%s %s\n' "$C_VERDE" "$C_FIM" "$*"; }
aviso()  { printf '%s[!]%s %s\n' "$C_AMARELO" "$C_FIM" "$*" >&2; }
erro()   { printf '%s[x]%s %s\n' "$C_VERM" "$C_FIM" "$*" >&2; }
morrer() { erro "$*"; exit 1; }
titulo() { printf '\n%s== %s ==%s\n' "$C_NEGRITO" "$*" "$C_FIM"; }

# Executa um comando que altera o sistema; no --dry-run só mostra.
run() {
  if [[ "$DRY_RUN" == 1 ]]; then
    printf '  [dry-run]'; printf ' %q' "$@"; printf '\n'
    return 0
  fi
  "$@"
}

exigir_root() {
  [[ $EUID -eq 0 ]] || morrer "Rode como root (ex.: sudo $0 ...)."
}

# Pergunta s/N. Sem terminal interativo, exige --sim (VH_SIM=1).
confirmar() {
  local msg="$1" resp
  [[ "${VH_SIM:-0}" == 1 || "$DRY_RUN" == 1 ]] && return 0
  [[ -t 0 ]] || morrer "Sem terminal interativo para confirmar. Revise com --dry-run e rode de novo com --sim."
  read -r -p "$msg [s/N] " resp
  [[ "$resp" =~ ^[sS]$ ]]
}

# ---------- backup e rollback ----------

# O caminho é decidido no início (e exportado, para os subshells usarem o
# mesmo), mas a pasta só é criada quando o primeiro arquivo vai ser alterado.
# Assim uma execução cancelada ou que falha antes de mudar algo não deixa
# backup vazio para o rollback.sh escolher por engano.
definir_backup() {
  : "${VH_BACKUP_DIR:=$VH_BACKUP_RAIZ/$(date +%Y%m%d-%H%M%S)}"
  export VH_BACKUP_DIR
}

iniciar_backup() {
  definir_backup
  [[ "$DRY_RUN" == 1 || -f "$VH_BACKUP_DIR/manifesto" ]] && return 0
  install -d -m 700 "$VH_BACKUP_DIR"
  : > "$VH_BACKUP_DIR/manifesto"
}

# Guarda o original antes de alterar. Arquivos que ainda não existem
# são marcados como "novo" para o rollback apagar.
salvar_original() {
  local arq="$1"
  [[ "$DRY_RUN" == 1 ]] && return 0
  iniciar_backup
  grep -qE "^(copia|novo) ${arq}\$" "$VH_BACKUP_DIR/manifesto" && return 0
  if [[ -e "$arq" ]]; then
    install -d -m 700 "$VH_BACKUP_DIR/arquivos$(dirname "$arq")"
    cp -a "$arq" "$VH_BACKUP_DIR/arquivos$arq"
    echo "copia $arq" >> "$VH_BACKUP_DIR/manifesto"
  else
    echo "novo $arq" >> "$VH_BACKUP_DIR/manifesto"
  fi
}

# escrever_arquivo <caminho> <modo>  — conteúdo vem do stdin.
escrever_arquivo() {
  local arq="$1" modo="$2" tmp
  if [[ "$DRY_RUN" == 1 ]]; then
    printf '  [dry-run] escreveria %s (modo %s):\n' "$arq" "$modo"
    sed 's/^/    | /'
    return 0
  fi
  salvar_original "$arq"
  [[ -d "$(dirname "$arq")" ]] || install -d "$(dirname "$arq")"
  tmp="$(mktemp "${arq}.vh.XXXXXX")"
  cat > "$tmp"
  chmod "$modo" "$tmp"
  mv -f "$tmp" "$arq"
}

# ---------- estado ----------

carregar_estado() {
  # shellcheck source=/dev/null
  [[ -f "$VH_ESTADO" ]] && source "$VH_ESTADO"
  return 0
}

salvar_estado() {
  local chave="$1" valor="$2" tmp
  [[ "$DRY_RUN" == 1 ]] && return 0
  install -d -m 700 "$VH_ESTADO_DIR"
  touch "$VH_ESTADO"; chmod 600 "$VH_ESTADO"
  tmp="$(mktemp "$VH_ESTADO.XXXXXX")"
  { grep -v "^${chave}=" "$VH_ESTADO" || true; printf '%s=%q\n' "$chave" "$valor"; } > "$tmp"
  chmod 600 "$tmp"; mv -f "$tmp" "$VH_ESTADO"
}

registrar_porta() { # acao porta escopo motivo
  [[ "$DRY_RUN" == 1 ]] && return 0
  install -d -m 700 "$VH_ESTADO_DIR"
  printf '%s\t%s\t%s\t%s\t%s\n' "$(date -Is)" "$1" "$2" "$3" "$4" >> "$VH_PORTAS"
}

# ---------- VPN escolhida ----------
# VPN=wireguard (padrão) | tailscale | ambos
vpn_tem() { # wg|ts
  case "${VPN:-wireguard}:$1" in
    wireguard:wg|ambos:wg|tailscale:ts|ambos:ts) return 0 ;;
    *) return 1 ;;
  esac
}

# ---------- rede / ssh ----------

# Portas em que o SSH escuta (considera a ativação por socket do 24.04+).
portas_ssh() {
  local p=""
  if systemctl is-active --quiet ssh.socket 2>/dev/null; then
    p="$(systemctl show ssh.socket -p Listen --value | grep -oE ':[0-9]+ \(Stream\)' | grep -oE '[0-9]+' | sort -u || true)"
  fi
  [[ -z "$p" ]] && p="$(sshd -T 2>/dev/null | awk '$1=="port"{print $2}' | sort -u || true)"
  echo "${p:-22}"
}

# IPs de origem das sessões SSH estabelecidas agora.
origens_ssh() {
  local porta
  for porta in $(portas_ssh); do
    ss -Htn state established "( sport = :$porta )" 2>/dev/null | awk '{print $4}'
  done | sed -E 's/^\[?(::ffff:)?//; s/\]?:[0-9]+$//' | sort -u || true
}

ip_privado() {
  [[ "$1" =~ ^(10\.|192\.168\.|172\.(1[6-9]|2[0-9]|3[01])\.|100\.(6[4-9]|[7-9][0-9]|1[01][0-9]|12[0-7])\.|127\.) ]]
}

# ---------- chaves SSH ----------
# Fonte única dos algoritmos de assinatura aceitos para login. O módulo 40 grava
# esta lista em PubkeyAcceptedAlgorithms, e a validação das chaves (módulo 10 e
# trava do módulo 40) usa a mesma lista. Assim uma chave nunca é cadastrada
# para depois ser recusada no login.
VH_ALGS_LOGIN=(
  ssh-ed25519 ssh-ed25519-cert-v01@openssh.com sk-ssh-ed25519@openssh.com
  ecdsa-sha2-nistp256 ecdsa-sha2-nistp384 ecdsa-sha2-nistp521 sk-ecdsa-sha2-nistp256@openssh.com
  rsa-sha2-512 rsa-sha2-256
)
VH_RSA_MIN_BITS=3072

# Mantém só os algoritmos da lista que esta versão do OpenSSH suporta
# (o 24.04 e o 26.04 têm versões diferentes).
algs_suportados() { # tipo-do-ssh-Q alg...
  local tipo="$1" a suportados; shift
  local -a saida=()
  suportados="$(ssh -Q "$tipo")"
  for a in "$@"; do
    if grep -qxF "$a" <<<"$suportados"; then saida+=("$a"); fi
  done
  local IFS=,; echo "${saida[*]}"
}

algs_login() { algs_suportados key-sig "${VH_ALGS_LOGIN[@]}"; }

# motivo_recusa_chave <linha>  — vazio se a chave serve para login; senão, o motivo.
# Aceita linhas no formato do authorized_keys (com opções antes do tipo).
motivo_recusa_chave() {
  local linha="$1" tipo="" campo bits algs
  for campo in $linha; do
    case "$campo" in
      ssh-*|ecdsa-*|sk-*) tipo="$campo"; break ;;
    esac
  done
  if ! bits="$(ssh-keygen -l -f /dev/stdin <<<"$linha" 2>/dev/null | awk '{print $1}')" || [[ -z "$bits" ]]; then
    echo "não é uma chave pública válida"; return 0
  fi
  algs=",$(algs_login),"
  case "$tipo" in
    ssh-rsa)
      [[ "$algs" == *,rsa-sha2-* ]] || { echo "RSA não é aceita"; return 0; }
      (( bits >= VH_RSA_MIN_BITS )) || { echo "RSA de $bits bits (mínimo $VH_RSA_MIN_BITS)"; return 0; } ;;
    *)
      [[ "$algs" == *",$tipo,"* ]] || { echo "tipo $tipo não é aceito"; return 0; } ;;
  esac
  return 0
}
