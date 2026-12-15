#!/usr/bin/env bash
# Fecha o SSH para a internet. Depois disso, SSH só pela VPN WireGuard.
# Trava: só roda se houver uma sessão SSH ativa vinda da VPN (prova de que ela funciona).
# Uso: sudo ./ferramentas/fechar-ssh-publico.sh [--forcar]
# shellcheck source=_base.sh
source "$(dirname "${BASH_SOURCE[0]}")/_base.sh"
vpn_tem wg || vpn_tem ts || morrer "Nenhuma VPN configurada. Rode o harden.sh primeiro."
if vpn_tem wg; then
  systemctl is-active --quiet "wg-quick@$WG_IF" || aviso "WireGuard (wg-quick@$WG_IF) não está ativo."
fi

# Prova de que a VPN funciona: uma sessão SSH aberta agora vindo dela
# (peer admin do WireGuard, ou qualquer aparelho da rede Tailscale).
sessao_admin_vpn() {
  local o
  for o in $(origens_ssh); do
    if vpn_tem wg && [[ "$o" == "${WG_REDE:-x}".* && "$(wg_perfil_do_ip "$o")" == admin ]]; then return 0; fi
    if vpn_tem ts && [[ "$o" =~ ^100\.(6[4-9]|[7-9][0-9]|1[01][0-9]|12[0-7])\. ]]; then return 0; fi
  done
  return 1
}
if ! sessao_admin_vpn; then
  if [[ "${1:-}" == "--forcar" ]]; then
    aviso "Nenhuma sessão SSH pela VPN, mas --forcar foi usado."
  else
    morrer "Nenhuma sessão SSH ativa vinda da VPN (peer admin do WireGuard ou rede Tailscale). Conecte pela VPN como ${ADMIN_USER:-administrador} e rode isto DE DENTRO dessa sessão."
  fi
fi

definir_backup
for f in /etc/ufw/user.rules /etc/ufw/user6.rules; do salvar_original "$f"; done
for p in $(portas_ssh); do
  ufw delete limit "$p/tcp" >/dev/null 2>&1 || true
  ufw delete allow "$p/tcp" >/dev/null 2>&1 || true
  registrar_porta FECHADA "$p/tcp" publica "ssh agora so pela VPN"
done
ufw delete allow OpenSSH >/dev/null 2>&1 || true
salvar_estado SSH_PUBLICO_FECHADO 1
ok "SSH público fechado. Acesso agora só pela VPN."
if vpn_tem wg; then
  aviso "Se o provedor tiver firewall próprio, libere lá só ${WG_PORTA:-51820}/udp."
else
  aviso "Se o provedor tiver firewall próprio, pode fechar tudo de entrada: o Tailscale só usa conexões de saída."
fi
ufw status verbose
