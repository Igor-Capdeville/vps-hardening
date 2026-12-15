#!/usr/bin/env bash
# Adiciona outro administrador: conta própria, chave própria, senha própria.
# Uso: sudo ./ferramentas/novo-admin.sh <nome> '<chave pública ssh-ed25519 AAAA...>'
# Depois, crie o acesso VPN da pessoa: sudo ./ferramentas/novo-peer-wg.sh <nome>
# shellcheck source=_base.sh
source "$(dirname "${BASH_SOURCE[0]}")/_base.sh"
[[ $# -eq 2 ]] || morrer "Uso: $0 <nome> '<chave pública>'"
chaves="$(chaves_validas "$2")"
[[ -n "$chaves" ]] || morrer "Nenhuma chave SSH aceita. $MSG_CHAVE_RECUSADA"
SENHA_GERADA=""
criar_admin "$1" "$chaves"
if [[ -n "$SENHA_GERADA" ]]; then
  printf '\n%sSenha de %s (sudo e console de emergência): %s%s\n' "$C_NEGRITO" "$1" "$SENHA_GERADA" "$C_FIM"
  echo "Entregue à pessoa por um canal seguro. Ela troca com: passwd"
fi
info "Acesso VPN da pessoa: sudo $RAIZ/ferramentas/novo-peer-wg.sh $1"
