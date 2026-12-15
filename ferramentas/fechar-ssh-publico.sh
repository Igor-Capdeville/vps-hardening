#!/usr/bin/env bash
# Fecha o SSH para a internet. Depois disso, SSH só pela VPN WireGuard.
# Trava: só roda se houver uma sessão SSH ativa vinda da VPN (prova de que ela funciona).
# Uso: sudo ./ferramentas/fechar-ssh-publico.sh [--forcar]
# shellcheck source=_base.sh
source "$(dirname "${BASH_SOURCE[0]}")/_base.sh"
[[ -n "${WG_REDE:-}" ]] || morrer "WireGuard não configurado. Rode o harden.sh primeiro."
systemctl is-active --quiet "wg-quick@$WG_IF" || morrer "WireGuard (wg-quick@$WG_IF) não está ativo."

sessao_admin_vpn() {
  local o
  for o in $(origens_ssh); do
    [[ "$o" == "${WG_REDE}".* && "$(wg_perfil_do_ip "$o")" == admin ]] && return 0
  done
  return 1
}
if ! sessao_admin_vpn; then
  if [[ "${1:-}" == "--forcar" ]]; then
    aviso "Nenhuma sessão SSH pela VPN, mas --forcar foi usado."
  else
    morrer "Nenhuma sessão SSH ativa vinda de um peer admin da VPN ($(wg_rede_admin)). Conecte com 'ssh ${ADMIN_USER:-usuario}@$(wg_ip_servidor)' e rode isto DE DENTRO dessa sessão."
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
ok "SSH público fechado. Acesso agora: VPN + ssh ${ADMIN_USER:-usuario}@$(wg_ip_servidor)"
aviso "Se o provedor tiver firewall próprio, libere lá só ${WG_PORTA:-51820}/udp."
ufw status verbose
