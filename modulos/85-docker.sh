# shellcheck shell=bash
# Docker: impede que containers furem o UFW.
#
# O Docker publica portas com regras próprias no iptables, que passam por cima
# do UFW: um "-p 5432:5432" fica aberto para a internet mesmo com o firewall
# negando tudo. Duas camadas:
#   1. /etc/docker/daemon.json com "ip": "127.0.0.1": portas publicadas sem IP
#      passam a escutar só na própria VPS. Vale também se o Docker for
#      instalado depois.
#   2. Regras na chain DOCKER-USER (no after.rules do UFW, mesma técnica do
#      projeto ufw-docker): tráfego vindo de fora para um container só passa
#      se houver regra "ufw route allow" (abrir-porta.sh --docker), ou se vier
#      da VPN (wg0/tailscale0) ou das redes internas.

DOCKER_DAEMON_JSON="/etc/docker/daemon.json"
UFW_AFTER_RULES="/etc/ufw/after.rules"
# Só ASCII aqui: o UFW recusa arquivos de regras com acentos.
VH_DOCKER_INICIO="# BEGIN vps-hardening docker (nao edite: gerado pelo modulo 85)"
VH_DOCKER_FIM="# END vps-hardening docker"

_bloco_docker_user() {
  cat <<EOF
$VH_DOCKER_INICIO
*filter
:ufw-user-forward - [0:0]
:vh-docker-deny - [0:0]
:DOCKER-USER - [0:0]
-A DOCKER-USER -m conntrack --ctstate RELATED,ESTABLISHED -j RETURN
-A DOCKER-USER -i $WG_IF -j RETURN
-A DOCKER-USER -i tailscale0 -j RETURN
-A DOCKER-USER -j ufw-user-forward
-A DOCKER-USER -s 10.0.0.0/8 -j RETURN
-A DOCKER-USER -s 172.16.0.0/12 -j RETURN
-A DOCKER-USER -s 192.168.0.0/16 -j RETURN
-A DOCKER-USER -p udp -m udp --sport 53 --dport 1024:65535 -j RETURN
-A DOCKER-USER -p tcp -m tcp --tcp-flags FIN,SYN,RST,ACK SYN -d 10.0.0.0/8 -j vh-docker-deny
-A DOCKER-USER -p tcp -m tcp --tcp-flags FIN,SYN,RST,ACK SYN -d 172.16.0.0/12 -j vh-docker-deny
-A DOCKER-USER -p tcp -m tcp --tcp-flags FIN,SYN,RST,ACK SYN -d 192.168.0.0/16 -j vh-docker-deny
-A DOCKER-USER -p udp -m udp --dport 0:32767 -d 10.0.0.0/8 -j vh-docker-deny
-A DOCKER-USER -p udp -m udp --dport 0:32767 -d 172.16.0.0/12 -j vh-docker-deny
-A DOCKER-USER -p udp -m udp --dport 0:32767 -d 192.168.0.0/16 -j vh-docker-deny
-A DOCKER-USER -j RETURN
-A vh-docker-deny -m limit --limit 3/min --limit-burst 10 -j LOG --log-prefix "[UFW DOCKER BLOCK] "
-A vh-docker-deny -j DROP
COMMIT
$VH_DOCKER_FIM
EOF
}

# Grava "ip": "127.0.0.1" no daemon.json preservando o resto do arquivo.
_daemon_json_novo() {
  python3 - "$DOCKER_DAEMON_JSON" <<'PY'
import json, sys, os
caminho = sys.argv[1]
dados = {}
if os.path.exists(caminho) and os.path.getsize(caminho) > 0:
    with open(caminho) as f:
        dados = json.load(f)
dados["ip"] = "127.0.0.1"
print(json.dumps(dados, indent=2, ensure_ascii=False))
PY
}

mod_85_docker() {
  titulo "85 · Docker"

  # Camada 1: bind padrão em 127.0.0.1.
  local atual="" novo
  [[ -f "$DOCKER_DAEMON_JSON" ]] && atual="$(cat "$DOCKER_DAEMON_JSON")"
  novo="$(_daemon_json_novo)" || morrer "$DOCKER_DAEMON_JSON existe mas não é um JSON válido. Corrija e rode de novo."
  local mudou_daemon=0
  if [[ "$novo" != "$atual" ]]; then
    run install -d -m 755 /etc/docker
    printf '%s\n' "$novo" | escrever_arquivo "$DOCKER_DAEMON_JSON" 644
    mudou_daemon=1
  fi

  # Camada 2: DOCKER-USER no after.rules do UFW (bloco entre marcadores).
  [[ -f "$UFW_AFTER_RULES" ]] || morrer "$UFW_AFTER_RULES não existe. Rode o módulo 30 (firewall) antes."
  local sem_bloco tmp
  sem_bloco="$(awk -v ini="$VH_DOCKER_INICIO" -v fim="$VH_DOCKER_FIM" '
    $0 == ini { pular=1; next }  $0 == fim { pular=0; next }  !pular' "$UFW_AFTER_RULES")"
  tmp="$(printf '%s\n\n%s\n' "$sem_bloco" "$(_bloco_docker_user)" | cat -s)"
  if [[ "$tmp" != "$(cat "$UFW_AFTER_RULES")" ]]; then
    printf '%s\n' "$tmp" | escrever_arquivo "$UFW_AFTER_RULES" 640
    if [[ "$DRY_RUN" != 1 ]] && ufw status 2>/dev/null | grep -q 'Status: active'; then
      ufw reload >/dev/null || { erro "UFW recusou as regras do Docker. Desfaça com rollback.sh."; return 1; }
    fi
  fi

  if command -v docker >/dev/null 2>&1; then
    if (( mudou_daemon )) && systemctl is-active --quiet docker 2>/dev/null; then
      aviso "Reiniciando o Docker para aplicar o bind em 127.0.0.1 (containers param por alguns segundos)."
      run systemctl restart docker
    fi
    aviso "Containers já criados mantêm as portas antigas. Recrie-os (docker compose up -d --force-recreate) para valer o novo padrão."
  else
    info "Docker não está instalado; a proteção já fica pronta para quando ele for."
  fi
  ok "Docker contido: portas sem IP escutam só em 127.0.0.1, e o tráfego de fora para containers só passa com abrir-porta.sh --docker."
}
