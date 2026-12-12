# vps-hardening

Configuração e proteção base de VPS **Ubuntu LTS (24.04, 26.04 e seguintes)** com um único comando.
Bash puro e idempotente: não depende de IA, de serviços pagos nem de terceiros.

**Princípio:** nenhuma porta fica aberta para a internet além do WireGuard (UDP), que descarta em silêncio
todo pacote sem chave válida, então para um scanner a VPS parece fechada. SSH só pela VPN. Qualquer outra porta
é aberta sob demanda, com motivo registrado.

## O que faz (v0.1)

| Módulo | Faz |
|---|---|
| `00-preflight` | Confere o Ubuntu LTS, mostra portas e sessões SSH, detecta o IP público e cria a pasta de backup |
| `10-usuario` | Cria o admin `hardened` (ou o nome de `--usuario`) com sudo, a sua chave SSH e uma senha aleatória para sudo e para o console de emergência |
| `20-wireguard` | Sobe o `wg0` (VPS = `10.66.0.1`) e gera a config + QR code do primeiro aparelho |
| `30-firewall` | UFW nega toda entrada; libera o WireGuard e o SSH **dentro** da VPN (SSH público fica temporário) |
| `40-ssh` | Só chave, só o admin, sem root, algoritmos modernos, sem grupos DH fracos. Valida com `sshd -t` antes de aplicar |

## Uso

Na VPS recém-criada, como root:

```bash
git clone --branch v0.1.2 https://github.com/Igor-Capdeville/vps-hardening.git
cd vps-hardening

# 1. Veja tudo o que será feito, sem alterar nada
sudo ./harden.sh --chave-ssh "ssh-ed25519 AAAA... voce@laptop" --dry-run

# 2. Aplique
sudo ./harden.sh --chave-ssh "ssh-ed25519 AAAA... voce@laptop"
```

Passe sempre a **sua** chave pública em `--chave-ssh`: a linha inteira, como `ssh-ed25519 AAAAC3Nza...`,
copiada do `.pub` ou do seu gerenciador de senhas, e não o caminho do arquivo. O texto depois da chave
(`voce@laptop` no exemplo) é só um comentário opcional para identificar o aparelho.
Para conferir a chave antes, rode `echo 'ssh-ed25519 AAAA...' | ssh-keygen -lf -`: deve aparecer `256 SHA256:... (ED25519)`.
Sem ela, o script usa as chaves que estão no root, e elas podem ter sido colocadas pelo provedor.
Se a sua chave fica num gerenciador (Bitwarden, 1Password), ative o agente SSH dele no seu computador.

Depois, **sem fechar a sessão atual**:

1. Em outro terminal, teste: `ssh hardened@IP_DA_VPS`
2. Importe no app WireGuard a config exibida (no celular, pelo QR code) e conecte.
3. Teste pela VPN: `ssh hardened@10.66.0.1`
4. **De dentro dessa sessão pela VPN**, feche o SSH público: `sudo ./ferramentas/fechar-ssh-publico.sh`
5. Se o provedor tiver firewall próprio, deixe aberto lá só `51820/udp`.

Antes de tudo, tire um **snapshot** no painel do provedor e confirme que o **console web** (VNC/serial)
funciona. Ele é o acesso de emergência, e é nele que você entra com a senha gerada.

Use sempre uma **tag fixa** (`--branch v0.1.2`) e não a `main`. Assim você sabe exatamente qual código está rodando como root.

## Ferramentas do dia a dia

```bash
sudo ./ferramentas/novo-peer-wg.sh celular                        # novo aparelho na VPN
sudo ./ferramentas/abrir-porta.sh 443/tcp "site em producao"      # aberta para a internet
sudo ./ferramentas/abrir-porta.sh 5432/tcp "postgres" --somente-vpn
sudo ./ferramentas/fechar-porta.sh 443/tcp
sudo ./ferramentas/fechar-ssh-publico.sh
sudo ./ferramentas/rollback.sh                                     # desfaz a última execução
sudo ./testes/verificar.sh                                         # confere o estado
```

Estado e histórico de portas: `/etc/vps-hardening/`. Backups: `/var/backups/vps-hardening/<data>/`.

## Opções do `harden.sh`

`--usuario` (hardened) · `--chave-ssh` · `--endpoint` · `--wg-porta` (51820) · `--wg-rede` (10.66.0) ·
`--peer` (laptop) · `--modulos 00,30` · `--sudo-sem-senha` · `--dry-run` · `--sim` · `--ajuda`

## Decisões que valem saber

- **`AllowTcpForwarding no`**: túneis SSH (`ssh -L`) ficam desligados. Para acessar um serviço da VPS, use a VPN
  (`abrir-porta.sh ... --somente-vpn`).
- **Split tunnel**: o laptop só manda pela VPN o tráfego para `10.66.0.1`. A sua internet continua saindo normal.
- **Ubuntu 24.04+ usa `ssh.socket`**: o script detecta a porta do SSH pelo socket, não só pelo `sshd_config`.
- **Algoritmos SSH** são filtrados pelo que a versão instalada suporta, então a mesma config serve no 24.04 e no 26.04.
- **Rollback** restaura os arquivos alterados, mas não remove o usuário criado nem os pacotes instalados.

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
- [ ] `85-docker`: impedir que o Docker fure o UFW
- [ ] Nota do Lynis antes e depois
- [ ] Perfis `basico` / `padrao` / `maximo`
- [ ] Skill do Claude como camada opcional sobre os scripts

## Licença

MIT
