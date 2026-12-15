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
  if vpn_tem wg; then
    run ufw allow "$WG_PORTA/udp" comment 'wireguard'
    registrar_porta ABERTA "$WG_PORTA/udp" publica "wireguard"
  fi
  # O Tailscale não precisa de porta de entrada: ele só abre conexões de saída.

  local p
  for p in $(portas_ssh); do
    if vpn_tem wg; then
      # Versões até a 0.1.x liberavam o SSH para a VPN inteira; troca pela faixa admin.
      run ufw delete allow in on "$WG_IF" to any port "$p" proto tcp >/dev/null 2>&1 || true
      run ufw allow in on "$WG_IF" from "$(wg_rede_admin)" to any port "$p" proto tcp comment 'ssh via wireguard (admin)'
      registrar_porta ABERTA "$p/tcp" vpn-admin "ssh"
    fi
    if vpn_tem ts; then
      run ufw allow in on tailscale0 to any port "$p" proto tcp comment 'ssh via tailscale'
      registrar_porta ABERTA "$p/tcp" tailscale "ssh"
    fi
    if [[ "${SSH_PUBLICO_FECHADO:-0}" != 1 ]]; then
      run ufw limit "$p/tcp" comment 'ssh publico TEMPORARIO'
      registrar_porta ABERTA "$p/tcp" publica "ssh temporario ate fechar-ssh-publico.sh"
    fi
  done

  # Trocou de VPN (ex.: ambos -> tailscale): tira do firewall a que saiu.
  if ! vpn_tem wg && [[ -f "$WG_CONF" ]]; then
    run ufw delete allow "$WG_PORTA/udp" >/dev/null 2>&1 || true
    for p in $(portas_ssh); do
      run ufw delete allow in on "$WG_IF" from "$(wg_rede_admin)" to any port "$p" proto tcp >/dev/null 2>&1 || true
    done
    aviso "WireGuard fora do firewall. Para parar o serviço: sudo systemctl disable --now wg-quick@$WG_IF"
  fi
  if ! vpn_tem ts; then
    for p in $(portas_ssh); do
      run ufw delete allow in on tailscale0 to any port "$p" proto tcp >/dev/null 2>&1 || true
    done
  fi

  run ufw logging low
  run ufw --force enable
  ok "Firewall ativo: entrada negada por padrão."
  [[ "${SSH_PUBLICO_FECHADO:-0}" == 1 ]] || aviso "SSH público ainda aberto (com limite de tentativas). Feche depois de testar o acesso pela VPN."
}
