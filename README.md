# vps-hardening

Configuração e proteção base de VPS **Ubuntu LTS (24.04, 26.04 e seguintes)** com um único comando.
Bash puro e idempotente: não depende de IA, de serviços pagos nem de terceiros.

**Princípio:** nenhuma porta fica aberta para a internet além do WireGuard (UDP), que descarta em silêncio
todo pacote sem chave válida, então para um scanner a VPS parece fechada. SSH só pela VPN. Qualquer outra porta
é aberta sob demanda, com motivo registrado.

## O que faz

| Módulo | Faz |
|---|---|
| `00-preflight` | Confere o Ubuntu LTS, mostra portas e sessões SSH e detecta o IP público |
| `10-usuario` | Cria o admin `hardened` (ou o nome de `--usuario`) no grupo `vps-admins`, com sudo, a sua chave SSH e uma senha aleatória para sudo e para o console de emergência |
| `20-wireguard` | Sobe o `wg0` (VPS = `10.66.0.1`) e gera a config + QR code do primeiro aparelho (perfil admin) |
| `25-tailscale` | Opcional (`--vpn tailscale` ou `ambos`): conecta a VPS ao Tailscale pelo repositório oficial, com o Tailscale SSH desligado e sem mexer no firewall |
| `30-firewall` | UFW nega toda entrada; libera o WireGuard e o SSH **dentro** da VPN (peers admin do WireGuard e/ou rede Tailscale). O SSH público fica temporário |
| `40-ssh` | Só chave, só o grupo `vps-admins`, sem root, algoritmos modernos, sem grupos DH fracos. Valida com `sshd -t` antes de aplicar |
| `85-docker` | Impede o Docker de furar o UFW: portas publicadas sem IP escutam só em `127.0.0.1`, e o tráfego de fora para containers só passa com `abrir-porta.sh --docker`. Vale também se o Docker for instalado depois |

## Uso

**Você vai precisar de:** a sua chave SSH pública (a linha `ssh-ed25519 AAAA...`) e o app [WireGuard](https://www.wireguard.com/install/)
(ou o [Tailscale](https://tailscale.com/download), se usar `--vpn tailscale`).

| Onde está a sua chave | Como obter a linha pública |
|---|---|
| Arquivo no Windows | `Get-Content $env:USERPROFILE\.ssh\id_ed25519.pub` |
| Arquivo no Linux/macOS | `cat ~/.ssh/id_ed25519.pub` |
| Bitwarden | Botão de copiar do campo "chave pública" (e ative o agente SSH do app desktop) |
| Não tem | `ssh-keygen -t ed25519` e depois um dos comandos acima |

Tipos aceitos: ed25519, ECDSA (inclusive chaves físicas como YubiKey e Secure Enclave) e RSA a partir de 3072 bits.
A VPS não precisa ter chave nenhuma: pode entrar como root com a senha do provedor.

**1. Na VPS, como root** (tire um snapshot antes e mantenha esta sessão aberta até o fim):

```bash
git clone --branch v0.2.0 https://github.com/Igor-Capdeville/vps-hardening.git /opt/vps-hardening
cd /opt/vps-hardening
./harden.sh --chave-ssh 'ssh-ed25519 AAAA...' --dry-run   # mostra o que vai fazer
./harden.sh --chave-ssh 'ssh-ed25519 AAAA...'             # aplica
```

Guarde a senha que aparece no fim. Ela serve para o `sudo` e para o console de emergência do provedor.

**2. Importe a VPN:** no app WireGuard, cole a config que o script mostrou (ou leia o QR code) e ative o túnel.

**3. Teste, num novo terminal:** `ssh hardened@10.66.0.1`

> **Com Tailscale** (`--vpn tailscale`, ou `--vpn ambos` para ter os dois): o script pede uma
> [auth key](https://login.tailscale.com/admin/settings/keys) na hora, sem mostrar na tela, ou mostra um link para
> você aprovar a VPS pelo navegador. No passo 2, basta o app do Tailscale conectado; no passo 3, use o IP Tailscale
> da VPS que aparece no fim (`100.x.y.z`). Para revogar um aparelho, use o painel do Tailscale.

**4. Dentro dessa sessão, feche o SSH público:**

```bash
sudo /opt/vps-hardening/ferramentas/fechar-ssh-publico.sh
sudo shred -u /root/wg-clientes/laptop.conf
sudo /opt/vps-hardening/testes/verificar.sh
```

Quando aparecer "Tudo certo", pode fechar a sessão root.

> Use sempre uma tag fixa (`--branch v0.2.0`), nunca a `main`. O Tailscale (`--vpn`) e o módulo `85-docker` chegam
> na `v0.3.0`, publicada como pré-lançamento até ser validada numa VPS real.

## Problemas comuns

| Sintoma | Solução |
|---|---|
| `Nenhuma chave SSH aceita` | A chave ficou incompleta ao copiar (copie de novo pelo botão de copiar) ou é de um tipo não aceito, como RSA de 2048 bits. O script mostra o motivo |
| `Too many authentication failures` | O agente (Bitwarden, 1Password) ofereceu outras chaves antes da certa. Veja o ajuste abaixo |
| `Permission denied (publickey)` | O seu terminal não está usando a chave cadastrada. No Windows, o WSL e o PowerShell têm chaves separadas; com Bitwarden, o agente precisa estar ativo |
| `Connection timed out` no `10.66.0.1` | Túnel do WireGuard desligado |
| `REMOTE HOST IDENTIFICATION HAS CHANGED` | VPS reinstalada: `ssh-keygen -R 10.66.0.1` e apague o túnel antigo no WireGuard |
| Perdeu o acesso | Console web do provedor, como `hardened` com a senha gerada |

**Agente com muitas chaves:** salve a linha da chave pública da VPS num arquivo (ex.: `~/.ssh/vps.pub`) e
adicione ao `~/.ssh/config` do seu computador. Assim o SSH oferece só essa chave, e o agente continua guardando a privada:

```
Host 10.66.0.1
    User hardened
    IdentityFile ~/.ssh/vps.pub
    IdentitiesOnly yes
```

## Ferramentas do dia a dia

Conectado pela VPN como administrador, dentro de `/opt/vps-hardening`:

```bash
# VPN: aparelhos (peers)
sudo ./ferramentas/novo-peer-wg.sh celular                         # perfil admin: alcança o SSH
sudo ./ferramentas/novo-peer-wg.sh cliente --perfil usuario        # não alcança o SSH
sudo ./ferramentas/listar-peers-wg.sh                              # nome, perfil, IP, último contato
sudo ./ferramentas/revogar-peer-wg.sh celular                      # corta na hora (aparelho perdido)

# Administradores: uma conta por pessoa
sudo ./ferramentas/novo-admin.sh maria 'ssh-ed25519 AAAA...'
sudo ./ferramentas/remover-admin.sh maria                          # trava a conta e encerra as sessões

# Portas
sudo ./ferramentas/abrir-porta.sh 443/tcp "site em producao"       # internet
sudo ./ferramentas/abrir-porta.sh 3000/tcp "app" --somente-vpn     # todos os peers
sudo ./ferramentas/abrir-porta.sh 5432/tcp "banco" --somente-admin # só peers admin
sudo ./ferramentas/fechar-porta.sh 443/tcp

sudo ./ferramentas/rollback.sh                                     # desfaz a última execução
sudo ./testes/verificar.sh                                         # confere o estado
```

Peers admin ficam em `.2–.63` e peers usuario em `.64–.254`. Estado e históricos (portas, peers, admins):
`/etc/vps-hardening/`. Backups: `/var/backups/vps-hardening/<data>/`.

## Publicando uma aplicação

Faça a aplicação escutar no IP da VPN (`10.66.0.1`) ou em `127.0.0.1`, nunca em `0.0.0.0`, e libere a porta
com `abrir-porta.sh ... --somente-vpn`.

**Docker:** sem proteção, um `-p 3000:3000` fica aberto para a internet mesmo com o UFW negando tudo. O módulo
`85-docker` fecha isso: portas sem IP passam a escutar em `127.0.0.1`, e um container publicado de propósito em
`0.0.0.0` só recebe tráfego de fora depois de `abrir-porta.sh <porta-do-container>/tcp "motivo" --docker`
(a porta de dentro do container: o `80` de `-p 0.0.0.0:8080:80`). A VPN sempre alcança os containers.
Containers criados antes do módulo precisam ser recriados (`docker compose up -d --force-recreate`).

## Opções do `harden.sh`

`--usuario` (hardened) · `--chave-ssh` · `--endpoint` · `--wg-porta` (51820) · `--wg-rede` (10.66.0) ·
`--peer` (laptop) · `--vpn` (wireguard, tailscale ou ambos) · `--modulos 00,30` · `--sudo-sem-senha` · `--dry-run` · `--sim` · `--ajuda`

## Decisões que valem saber

- **`AllowTcpForwarding no`**: túneis SSH (`ssh -L`) ficam desligados. Para acessar um serviço da VPS, use a VPN
  (`abrir-porta.sh ... --somente-vpn`).
- **Split tunnel**: o laptop só manda pela VPN o tráfego para `10.66.0.1`. A sua internet continua saindo normal.
- **Ubuntu 24.04+ usa `ssh.socket`**: o script detecta a porta do SSH pelo socket, não só pelo `sshd_config`.
- **Algoritmos SSH** são filtrados pelo que a versão instalada suporta, então a mesma config serve no 24.04 e no 26.04.
- **Rollback** restaura os arquivos alterados, mas não remove o usuário criado nem os pacotes instalados.
- **Administradores removidos** ficam com a conta travada (não apagada), para auditoria.
- **Tailscale com `--netfilter-mode=off`**: ele não cria regras próprias de firewall, que poderiam liberar portas
  por fora do UFW. O SSH continua sendo o OpenSSH endurecido; o "Tailscale SSH" fica desligado.
- **Na rede Tailscale não há perfis**: quem está nela é tratado como admin. Controle quem entra pelo painel do Tailscale.

## Testar localmente (grátis)

```bash
sudo snap install multipass
./testes/multipass.sh 24.04
./testes/multipass.sh 26.04
```

Cria uma VM, roda dry-run, aplica, roda de novo (idempotência), verifica e confere que o root é recusado.

## Roadmap

- [ ] `50-updates`: unattended-upgrades e needrestart
- [ ] `60-fail2ban` (ou CrowdSec)
- [ ] `70-kernel`: sysctl de rede e kernel, módulos desnecessários bloqueados
- [ ] `80-auditoria`: auditd, journald persistente, AIDE
- [ ] Nota do Lynis antes e depois
- [ ] Perfis `basico` / `padrao` / `maximo`
- [ ] Skill do Claude como camada opcional sobre os scripts

## Licença

MIT
