# shellcheck shell=bash
# UFW: nega toda entrada. Só fica aberto o WireGuard (UDP, invisível a
# scanners) e o SSH dentro do túnel, e só para os peers de perfil admin. O SSH público fica aberto
# TEMPORARIAMENTE até você rodar ferramentas/fechar-ssh-publico.sh.

mod_30_firewall() {
  titulo "30 · Firewall (UFW)"
  run apt-get install -y -qq ufw

  local f
  for f in /etc/default/ufw /etc/ufw/ufw.conf /etc/ufw/user.rules /etc/ufw/user6.rules; do
    salvar_original "$f"
  done

  run ufw default deny incoming
  run ufw default allow outgoing
  run ufw default deny routed
  run ufw allow "$WG_PORTA/udp" comment 'wireguard'
  registrar_porta ABERTA "$WG_PORTA/udp" publica "wireguard"

  local p
  for p in $(portas_ssh); do
    # Versões até a 0.1.x liberavam o SSH para a VPN inteira; troca pela faixa admin.
    run ufw delete allow in on "$WG_IF" to any port "$p" proto tcp >/dev/null 2>&1 || true
    run ufw allow in on "$WG_IF" from "$(wg_rede_admin)" to any port "$p" proto tcp comment 'ssh via wireguard (admin)'
    registrar_porta ABERTA "$p/tcp" vpn-admin "ssh"
    if [[ "${SSH_PUBLICO_FECHADO:-0}" != 1 ]]; then
      run ufw limit "$p/tcp" comment 'ssh publico TEMPORARIO'
      registrar_porta ABERTA "$p/tcp" publica "ssh temporario ate fechar-ssh-publico.sh"
    fi
  done

  run ufw logging low
  run ufw --force enable
  ok "Firewall ativo: entrada negada por padrão."
  [[ "${SSH_PUBLICO_FECHADO:-0}" == 1 ]] || aviso "SSH público ainda aberto (com limite de tentativas). Feche depois de testar o acesso pela VPN."
}
