# Terraria Ajustado (macOS)

App com interface que deixa o Terraria maior em Macs com tela Retina, sem o
problema do mouse "preso" numa área pequena da tela.

Ele muda a resolução da tela do Mac **e** a do jogo para o mesmo valor
(de preferência a metade exata da resolução real da tela, que fica nítida),
abre o Terraria pela Steam e volta a tela ao normal quando o jogo fecha.

## Instalar (primeira vez)

Abra o Terminal e rode:

```bash
curl -fsSL https://raw.githubusercontent.com/fedantasc/testes/main/terraria-ajustado/instalar.sh | bash
```

Isso cria:
- o app **Terraria Ajustado** em `~/Applications`;
- o atalho **Atualizar Terraria Ajustado.command** na Mesa.

## Atualizar

Dê dois cliques em **Atualizar Terraria Ajustado.command** na Mesa.
Ele baixa a versão mais recente deste repositório e reinstala o app.

## Usar

1. No Terraria, desative a tela cheia e feche o jogo.
2. Abra o **Terraria Ajustado**, deixe marcada a resolução **Recomendada / Nítida**.
3. Clique em **Testar resolução** e depois em **Jogar Terraria**.
4. Deixe a janela do app aberta enquanto joga (pode minimizar).
