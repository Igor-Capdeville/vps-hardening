#!/usr/bin/env bash
# Abre uma porta no firewall e registra o motivo.
# Uso: sudo ./ferramentas/abrir-porta.sh <porta>/<tcp|udp> "<motivo>" [--somente-vpn]
#   ex.: sudo ./ferramentas/abrir-porta.sh 443/tcp "site em producao"
#        sudo ./ferramentas/abrir-porta.sh 5432/tcp "postgres pelo laptop" --somente-vpn
# shellcheck source=_base.sh
source "$(dirname "${BASH_SOURCE[0]}")/_base.sh"
[[ $# -ge 2 ]] || morrer "Uso: $0 <porta>/<tcp|udp> \"<motivo>\" [--somente-vpn]"
regra="$1"; motivo="$2"; escopo="publica"
[[ "${3:-}" == "--somente-vpn" ]] && escopo="vpn"
[[ "$regra" =~ ^([0-9]{1,5})/(tcp|udp)$ ]] || morrer "Formato inválido: '$regra'. Use ex.: 443/tcp"
porta="${BASH_REMATCH[1]}"; proto="${BASH_REMATCH[2]}"
(( porta >= 1 && porta <= 65535 )) || morrer "Porta fora do intervalo."

if [[ "$escopo" == vpn ]]; then
  ufw allow in on "$WG_IF" to any port "$porta" proto "$proto" comment "$motivo"
else
  aviso "Abrindo $regra para a INTERNET inteira."
  ufw allow "$regra" comment "$motivo"
fi
registrar_porta ABERTA "$regra" "$escopo" "$motivo"
ok "$regra aberta ($escopo). Histórico em $VH_PORTAS"
