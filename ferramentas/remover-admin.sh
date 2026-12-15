#!/usr/bin/env bash
# Remove o acesso de um administrador na hora: trava a conta, tira dos grupos
# sudo e vps-admins, apaga as chaves e encerra as sessões abertas.
# A conta e a pasta pessoal ficam, para auditoria.
# Uso: sudo ./ferramentas/remover-admin.sh <nome>
# Lembre de revogar também o acesso VPN: sudo ./ferramentas/revogar-peer-wg.sh <peer>
# shellcheck source=_base.sh
source "$(dirname "${BASH_SOURCE[0]}")/_base.sh"
[[ $# -eq 1 ]] || morrer "Uso: $0 <nome>"
definir_backup
remover_admin "$1"
info "Não esqueça a VPN: sudo $RAIZ/ferramentas/listar-peers-wg.sh e revogar-peer-wg.sh <peer>"
