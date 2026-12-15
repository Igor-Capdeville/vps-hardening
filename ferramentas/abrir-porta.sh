#!/usr/bin/env bash
# Abre uma porta no firewall e registra o motivo.
# Uso: sudo ./ferramentas/abrir-porta.sh <porta>/<tcp|udp> "<motivo>" [--somente-vpn|--somente-admin|--docker]
#   --somente-vpn:   todos os peers da VPN (admin e usuario) e toda a rede Tailscale
#   --somente-admin: só os peers admin do WireGuard e a rede Tailscale
#   --docker:        porta de um container para a internet. Use a porta de DENTRO
#                    do container (o "80" de -p 0.0.0.0:8080:80) e publique o
#                    container com IP explícito (-p 0.0.0.0:8080:80).
#   ex.: sudo ./ferramentas/abrir-porta.sh 443/tcp "site em producao"
#        sudo ./ferramentas/abrir-porta.sh 5432/tcp "postgres pelo laptop" --somente-vpn
# shellcheck source=_base.sh
source "$(dirname "${BASH_SOURCE[0]}")/_base.sh"
[[ $# -ge 2 ]] || morrer "Uso: $0 <porta>/<tcp|udp> \"<motivo>\" [--somente-vpn|--somente-admin|--docker]"
regra="$1"; motivo="$2"; escopo="publica"
case "${3:-}" in
  "") ;;
  --somente-vpn)   escopo="vpn" ;;
  --somente-admin) escopo="vpn-admin" ;;
  --docker)        escopo="docker" ;;
  *) morrer "Opção desconhecida: $3" ;;
esac
[[ "$regra" =~ ^([0-9]{1,5})/(tcp|udp)$ ]] || morrer "Formato inválido: '$regra'. Use ex.: 443/tcp"
porta="${BASH_REMATCH[1]}"; proto="${BASH_REMATCH[2]}"
(( porta >= 1 && porta <= 65535 )) || morrer "Porta fora do intervalo."

# Na rede Tailscale não há perfis: quem entra nela é tratado como admin.
if [[ "$escopo" == vpn || "$escopo" == vpn-admin ]] && vpn_tem ts; then
  ufw allow in on tailscale0 to any port "$porta" proto "$proto" comment "$motivo"
fi
if [[ "$escopo" == vpn || "$escopo" == vpn-admin ]] && ! vpn_tem wg; then
  :  # só Tailscale: regra acima já basta
elif [[ "$escopo" == vpn ]]; then
  ufw allow in on "$WG_IF" to any port "$porta" proto "$proto" comment "$motivo"
elif [[ "$escopo" == docker ]]; then
  aviso "Abrindo a porta $regra do container para a INTERNET inteira."
  ufw route allow proto "$proto" from any to any port "$porta" comment "$motivo"
elif [[ "$escopo" == vpn-admin ]]; then
  ufw allow in on "$WG_IF" from "$(wg_rede_admin)" to any port "$porta" proto "$proto" comment "$motivo"
else
  aviso "Abrindo $regra para a INTERNET inteira."
  ufw allow "$regra" comment "$motivo"
fi
registrar_porta ABERTA "$regra" "$escopo" "$motivo"
ok "$regra aberta ($escopo). Histórico em $VH_PORTAS"
