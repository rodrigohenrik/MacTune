# MacTune

[English](README.md) | **Português (BR)** | [Español](README.es.md)

Aplicativo nativo para macOS que monitora, diagnostica e faz a manutenção do Mac em uma interface escura. Escrito em SwiftUI, sem dependências externas, pensado para uso pessoal.

O MacTune mostra o que está acontecendo com CPU, memória, rede e disco, limpa o que o macOS recria sozinho, desinstala apps sem deixar lixo, gerencia itens de inicialização e avisa quando algo sai do normal. Cada ação que apaga arquivos tem simulação prévia, e nada é removido de forma definitiva sem confirmação.

## Capturas de tela

A interface do app (aqui em inglês; também existe em português e espanhol). Dados da rede foram ocultados.

![Visão geral](docs/overview.png)

![Desempenho](docs/performance.png)

![Rede](docs/network.png)

![Disco](docs/disk.png)

![Limpeza](docs/cleaning.png)

## Recursos

**Monitor**

- **Visão geral:** anéis de CPU, memória e disco, saúde do sistema, gráficos ao vivo e ficha do Mac (modelo, processador, memória, vídeo, resolução, SSD).
- **Desempenho:** histórico de CPU, memória e swap (ao vivo, 1 hora, 24 horas, 7 dias) e carga por núcleo.
- **Rede:** velocidade em tempo real, latência, IP local e público, Wi-Fi, e teste de velocidade (Apple ou Ookla).
- **Disco:** espaço livre, leitura e escrita ao vivo e mapa de uso por categoria.
- **Barra de menus:** percentual de memória no ícone e popup com relógio, CPU, memória, swap, disco, rede e atalhos.

**Ferramentas**

- **Otimizar:** botão na Visão geral que executa as funções marcadas com animação por etapas e mostra uma tabela antes e depois (swap, RAM, processos, disco). Salva um relatório em texto.
- **Limpeza:** caches de apps, logs, `~/.cache`, Lixeira, npm, Xcode DerivedData, Homebrew, Docker/Colima, purge de memória, DNS e redução de animações. Tem modo Simular.
- **Processos:** memória agrupada por aplicativo (todos os helpers de um app somados) e opção de encerrar o app inteiro.
- **Inicialização:** itens de login, agentes de usuário, agentes do sistema e itens registrados por apps, com chave para ligar e desligar.
- **Desinstalar:** move o app e os restos da Biblioteca para a Lixeira, com seleção dos arquivos.
- **Arquivos grandes:** procura em Downloads, Desktop, Documents e Movies e abre no Finder. Não apaga nada.
- **Alertas:** notificações para swap alto, pouco espaço em disco, CPU alta por 3 minutos e pressão de memória crítica.

## Requisitos

- macOS 13 ou mais recente.
- Para compilar: Xcode Command Line Tools (`xcode-select --install`). Não precisa do Xcode completo.
- O `build.sh` gera um app universal (Apple Silicon e Intel) por padrão. Para uma só arquitetura, rode `ARCHS=arm64 ./build.sh` ou `ARCHS=x86_64 ./build.sh`.

## Instalação

1. Baixe o `MacTune.dmg` na [última release](https://github.com/rodrigohenrik/MacTune/releases/latest), ou gere o instalador (veja Compilar) e abra `dist/MacTune.dmg`.
2. Arraste o MacTune para a pasta Aplicativos, como indica a janela do instalador.
3. Na primeira abertura, o macOS bloqueia o app, porque a assinatura é local (ad-hoc), sem certificado da Apple. Isso é esperado. Clique em **OK** (não em Mover para o Lixo) e depois:
   - **macOS 15 ou mais novo:** abra Ajustes do Sistema, Privacidade e Segurança, role até Segurança, clique em **Abrir Mesmo Assim** ao lado da mensagem do MacTune e confirme com Touch ID ou senha. Botão direito, Abrir não funciona mais no macOS 15.
   - **macOS 14 ou anterior:** clique com o botão direito no app, escolha Abrir e confirme.
   - **Alternativa pelo Terminal:** `xattr -dr com.apple.quarantine /Applications/MacTune.app`

   Essa aprovação é pedida uma única vez.

## Compilar

```bash
git clone https://github.com/rodrigohenrik/MacTune.git
cd MacTune
chmod +x build.sh
./build.sh
```

O script compila com `swiftc`, monta o `.app`, gera o ícone, assina localmente e cria o DMG com janela de instalação. A saída fica em `dist/`.

Para checar só os tipos, sem gerar o app:

```bash
swiftc -swift-version 5 -parse-as-library -target x86_64-apple-macos13.0 -typecheck Sources/*.swift
```

O fundo do instalador (`Tools/background.png` e `Tools/background@2x.png`) é gerado por `Tools/make_bg.py`, que usa Pillow. O build usa os PNGs já versionados quando o Pillow não está instalado.

## Permissões

O macOS pede cada uma na hora em que a função é usada:

- **Automação (System Events):** ler e alterar itens de login na tela Inicialização.
- **Automação (Finder):** esvaziar a Lixeira.
- **Notificações:** alertas.
- **Administrador:** só para purge de memória e limpeza de DNS. O app usa o diálogo padrão do macOS e nunca vê a senha.
- **Acesso a pastas (Documentos, Downloads, Desktop):** análise de disco e Arquivos grandes.
- **Localização:** apenas para ler o nome da rede Wi-Fi, que o macOS vincula a essa permissão. Sua localização nunca é lida nem guardada. Se negar, a tela Rede mostra a conexão sem o nome.

## Segurança: o que o app apaga

- Só remove caches que o sistema ou o app recriam sozinhos, com mais de N dias (padrão 7, configurável).
- Pula caches de apps que estão abertos e uma lista de pastas protegidas (modelos de IA, Playwright, Colima, Homebrew e outras). Dá para adicionar pastas à lista na tela Limpeza.
- Nunca toca em `com.apple.*`, documentos, projetos ou volumes do Docker.
- Desinstalar move para a Lixeira, nunca apaga direto. Apps da Apple e do sistema são protegidos.
- Inicialização usa `launchctl enable/disable`. Nenhum arquivo é movido ou removido.
- Esvaziar a Lixeira é permanente e vem desligado por padrão.
- Funções marcadas por padrão: caches de apps, logs, `~/.cache`, npm, Xcode DerivedData e Homebrew.

## Teste de velocidade

Dois motores, escolhidos na tela Rede:

- **Apple:** usa o `networkQuality` nativo do macOS. Não precisa instalar nada.
- **Ookla:** usa o Speedtest CLI oficial, se estiver instalado. O app não embute o binário. Instalação:

  ```bash
  brew tap teamookla/speedtest
  brew trust --formula teamookla/speedtest/speedtest
  brew install speedtest
  ```

  Os termos da Ookla restringem o CLI a uso pessoal e não comercial, e redistribuí-lo exige licença própria. Confira os termos oficiais antes de usar de outra forma.

## Impacto real da otimização

Medido em um iMac de 2017 com 8 GB de RAM, comparando o estado antes e depois de uma rodada:

| Métrica | Limpeza sem purge | Limpeza com purge |
|---|---|---|
| Espaço liberado | 194 MB | 176 MB |
| RAM em uso | sem mudança | menos 0,54 GB |
| Swap | sem mudança | sem mudança |
| Pressão de memória | normal | normal |

Limpar caches libera disco, mas não deixa o Mac mais rápido. O macOS recria os caches, e logo após apagá-los o Spotlight pode reindexar por alguns minutos. O purge devolve memória de forma temporária, porque descarta o cache de arquivos que o sistema volta a montar. O ganho duradouro vem de encerrar apps pesados, desligar itens de inicialização que você não usa e, no limite, de mais RAM. O MacTune serve para enxergar isso com números, não para prometer milagre.

## Linha de comando

Mede, executa a limpeza segura (sem purge, DNS, Lixeira ou animações, que exigem senha ou são permanentes) e mede de novo, sem abrir a janela:

```bash
dist/MacTune.app/Contents/MacOS/MacTune --optimize-report ~/caminho/da/pasta
```

Gera `otimizacao-headless.txt` e `.json` na pasta indicada.

Mais dois diagnósticos: `MacTune --check-update` (verificação de atualização) e `MacTune --test-notification` (mostra o estado da permissão de notificações e envia uma notificação de teste).

## Onde ficam os dados

- Histórico de 7 dias: `~/Library/Application Support/MacTune/history.json`
- Relatórios de otimização: `~/Library/Application Support/MacTune/reports/`
- Preferências: `defaults read com.rodrigohenrik.mactune`

Nada é enviado para a internet, exceto três consultas: o IP público (`api.ipify.org`, só quando você clica), o teste de velocidade que você inicia e a verificação de atualização (abaixo). Nenhum dado seu ou do seu Mac é enviado.

## Atualizações

O MacTune consulta a página de Releases do GitHub deste repositório uma vez por dia (`api.github.com`, anônimo, nada sobre você é enviado). Quando existe uma versão mais nova, um cartão de atualização aparece na barra lateral e no popup da barra de menus, e você recebe uma notificação do sistema por versão. Nada é baixado nem instalado sozinho: o cartão abre a página da release. Desative ou verifique na hora em Limpeza, Ajustes. Pelo terminal: `MacTune --check-update`.

As versões seguem [Semantic Versioning](https://semver.org/). As mudanças ficam no [CHANGELOG.md](CHANGELOG.md). Quem mantém publica com `Tools/release.sh X.Y.Z`.

## Estrutura

```
Info.plist              Metadados do app (versão 1.0, bundle id)
build.sh                Compila, assina e gera o DMG
Tools/                  Geradores do ícone e do fundo do instalador, verificador de textos, script de release
CHANGELOG.md           Histórico de versões
Resources/              Traduções (en.lproj, pt-BR.lproj)
docs/                   Capturas de tela usadas neste README
Sources/
  MacTuneApp.swift      Entrada, janela, barra de menus, modo headless
  Monitor.swift         Amostragem (CPU, rede, disco) e histórico
  Stats.swift           Memória, swap, disco e pressão de memória
  SystemInfo.swift      Ficha do Mac, rede, Wi-Fi, teste de velocidade
  Engine.swift          Funções de limpeza e agrupamento de processos
  Model.swift           Estado da tela Limpeza
  Optimizer.swift       Medição antes e depois e relatório
  OptimizeView.swift    Tela animada de otimização
  Alerts.swift          Notificações
  I18n.swift            Localização e seletor de idioma
  LocationAccess.swift  Permissão de Localização (necessária para o nome do Wi-Fi)
  Startup.swift         Inicialização
  Uninstaller.swift     Desinstalador
  ViewsCore.swift       Tema, componentes, gráficos
  ViewsMain.swift       Visão geral, Desempenho, Rede, Disco
  Views.swift           Limpeza, Processos, Arquivos grandes, Desinstalar, popup
```

## Limitações conhecidas

- Assinatura local: o Gatekeeper pede a liberação manual na primeira abertura. Distribuir sem o aviso exige conta Apple Developer para assinar e notarizar.
- Temperatura e ventoinhas não são lidas, porque exigem um componente com privilégio de administrador.
- O app é um build universal (Apple Silicon e Intel). Foi desenvolvido em um Mac Intel com macOS 15, então o build para Apple Silicon teve menos testes. Relate qualquer problema.
- A interface está disponível em inglês, português (BR) e espanhol. O idioma muda em Limpeza, Ajustes.

## Ideias para o futuro

- Limpeza agendada com resumo semanal.
- Busca de instaladores esquecidos e arquivos duplicados.
- Assinatura e notarização.

## Licença

Sem licença definida. Todos os direitos reservados ao autor até que uma seja adicionada.
