#!/usr/bin/env bash
# vps-hardening — configuração e proteção base de VPS Ubuntu LTS.
# Uso: sudo ./harden.sh [opções]   (veja --ajuda)
set -Eeuo pipefail

RAIZ="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/comum.sh
source "$RAIZ/lib/comum.sh"
# shellcheck source=lib/wg.sh
source "$RAIZ/lib/wg.sh"
# shellcheck source=lib/admin.sh
source "$RAIZ/lib/admin.sh"
for m in "$RAIZ"/modulos/[0-9][0-9]-*.sh; do
  # shellcheck source=/dev/null
  source "$m"
done

uso() {
  cat <<'EOF'
Uso: sudo ./harden.sh [opções]

Opções:
  --usuario <nome>        Administrador principal (sudo). Padrão: hardened.
                          Outros administradores depois: ferramentas/novo-admin.sh.
  --chave-ssh <arq|texto> Chave(s) pública(s) SSH. Padrão: as que o usuário ou o root já têm.
  --endpoint <ip|dominio> Endereço público da VPS para o WireGuard. Padrão: detectado.
  --wg-porta <porta>      Porta UDP do WireGuard. Padrão: 51820.
  --wg-rede <a.b.c>       Rede /24 da VPN. Padrão: 10.66.0 (VPS = 10.66.0.1).
  --peer <nome>           Nome do primeiro aparelho na VPN. Padrão: laptop.
  --vpn <tipo>            wireguard (padrão), tailscale ou ambos. Com Tailscale,
                          a auth key é pedida na hora (ou login pelo navegador).
  --modulos <lista>       Só estes módulos, ex.: 00,30. Padrão: todos.
  --sudo-sem-senha        sudo sem senha (padrão: com senha aleatória).
  --dry-run               Mostra tudo o que faria, sem alterar nada.
  --sim                   Não pergunta nada (para automação e para o Claude).
  -h, --ajuda             Esta ajuda.

Depois de rodar:
  1. Importe a config do WireGuard no seu aparelho e conecte.
  2. Teste:  ssh hardened@10.66.0.1
  3. Conectado pela VPN, rode:  sudo /opt/vps-hardening/ferramentas/fechar-ssh-publico.sh
EOF
}

carregar_estado   # reaproveita escolhas de execuções anteriores
WG_PORTA="${WG_PORTA:-51820}"
WG_REDE="${WG_REDE:-10.66.0}"
ENDPOINT="${ENDPOINT:-}"
PEER_NOME="laptop"
CHAVE_SSH=""
MODULOS=""
SUDO_SEM_SENHA=0
SENHA_GERADA=""
VH_SIM=0
USUARIO_ARG=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --usuario)        USUARIO_ARG="${2:?}"; shift 2 ;;
    --chave-ssh)      CHAVE_SSH="${2:?}"; shift 2 ;;
    --endpoint)       ENDPOINT="${2:?}"; shift 2 ;;
    --wg-porta)       WG_PORTA="${2:?}"; shift 2 ;;
    --wg-rede)        WG_REDE="${2:?}"; shift 2 ;;
    --peer)           PEER_NOME="${2:?}"; shift 2 ;;
    --vpn)            VPN="${2:?}"; shift 2 ;;
    --modulos)        MODULOS="${2:?}"; shift 2 ;;
    --sudo-sem-senha) SUDO_SEM_SENHA=1; shift ;;
    --dry-run)        DRY_RUN=1; shift ;;
    --sim)            VH_SIM=1; shift ;;
    -h|--ajuda)       uso; exit 0 ;;
    *) uso; morrer "Opção desconhecida: $1" ;;
  esac
done

if [[ -n "$USUARIO_ARG" ]]; then
  [[ -n "${ADMIN_USER:-}" && "$ADMIN_USER" != "$USUARIO_ARG" ]] \
    && aviso "Trocando o administrador de '$ADMIN_USER' para '$USUARIO_ARG'."
  ADMIN_USER="$USUARIO_ARG"
fi
ADMIN_USER="${ADMIN_USER:-hardened}"
if ! [[ "$WG_PORTA" =~ ^[0-9]+$ ]] || (( WG_PORTA < 1 || WG_PORTA > 65535 )); then morrer "--wg-porta inválida."; fi
[[ "$WG_REDE" =~ ^(10|172|192)\.[0-9]{1,3}\.[0-9]{1,3}$ ]] || morrer "--wg-rede deve ser privada, ex.: 10.66.0"
VPN="${VPN:-wireguard}"
case "$VPN" in wireguard|tailscale|ambos) ;; *) morrer "--vpn deve ser wireguard, tailscale ou ambos." ;; esac
export DRY_RUN VH_SIM VPN

TODOS=(00 10 20 25 30 40 85)
declare -A FUNCAO=([00]=mod_00_preflight [10]=mod_10_usuario [20]=mod_20_wireguard [25]=mod_25_tailscale [30]=mod_30_firewall [40]=mod_40_ssh [85]=mod_85_docker)
if [[ -n "$MODULOS" ]]; then
  IFS=, read -r -a SELECIONADOS <<<"$MODULOS"
  [[ " ${SELECIONADOS[*]} " == *" 00 "* ]] || SELECIONADOS=(00 "${SELECIONADOS[@]}")  # preflight sempre roda
else
  SELECIONADOS=("${TODOS[@]}")
fi
for m in "${SELECIONADOS[@]}"; do [[ -n "${FUNCAO[$m]:-}" ]] || morrer "Módulo desconhecido: $m"; done
_filtrados=()
for m in "${SELECIONADOS[@]}"; do
  [[ "$m" == 20 ]] && ! vpn_tem wg && continue
  [[ "$m" == 25 ]] && ! vpn_tem ts && continue
  _filtrados+=("$m")
done
SELECIONADOS=("${_filtrados[@]}")

[[ "$DRY_RUN" == 1 ]] && info "Modo --dry-run: nada será alterado."
exigir_root
definir_backup
mod_00_preflight

[[ "$DRY_RUN" == 1 ]] || confirmar "Aplicar os módulos ${SELECIONADOS[*]} nesta VPS?" || morrer "Cancelado."
[[ "$DRY_RUN" == 1 ]] || run apt-get update -qq
salvar_estado VPN "$VPN"

# Só o shell principal avisa (sem isso, subshells repetem a mensagem).
trap '[[ $BASHPID == "$$" ]] && erro "Falhou em ${BASH_SOURCE[0]##*/}, linha $LINENO. Para desfazer: sudo ./ferramentas/rollback.sh"' ERR
for m in "${SELECIONADOS[@]}"; do
  [[ "$m" == 00 ]] && continue
  "${FUNCAO[$m]}"
done
trap - ERR

titulo "Resumo"
if [[ "$DRY_RUN" == 1 ]]; then
  ok "Dry-run concluído. Rode de novo sem --dry-run para aplicar."
  exit 0
fi
if [[ -s "$VH_BACKUP_DIR/manifesto" ]]; then
  ok "Concluído. Backups em $VH_BACKUP_DIR"
else
  ok "Concluído. Nenhum arquivo precisou ser alterado."
fi
if [[ -n "$SENHA_GERADA" ]]; then
  printf '\n%sSenha de %s (sudo e console de emergência): %s%s\n' "$C_NEGRITO" "$ADMIN_USER" "$SENHA_GERADA" "$C_FIM"
  echo "Guarde num gerenciador de senhas agora. Ela não fica salva em lugar nenhum. Para trocar: passwd"
fi
carregar_estado
echo
echo "Próximos passos (nesta ordem, sem fechar esta sessão):"
[[ -n "${ENDPOINT:-}" ]] && echo "  - Em OUTRO terminal, teste o acesso direto:   ssh $ADMIN_USER@$ENDPOINT"
if vpn_tem wg; then
  echo "  - WireGuard: importe a config no seu aparelho, conecte e teste:  ssh $ADMIN_USER@$(wg_ip_servidor)"
fi
if vpn_tem ts; then
  echo "  - Tailscale: com o app do Tailscale conectado no seu aparelho, teste:  ssh $ADMIN_USER@${TS_IP:-<ip-tailscale-da-vps>}"
fi
echo "  - Conectado pela VPN, feche o SSH público:    sudo $RAIZ/ferramentas/fechar-ssh-publico.sh"
vpn_tem wg && echo "  - Apague a cópia da config do WireGuard:     sudo shred -u $WG_CLIENTES_DIR/$PEER_NOME.conf"
echo "  - Confira tudo:                               sudo $RAIZ/testes/verificar.sh"
