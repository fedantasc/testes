#!/bin/bash
echo "Baixando a versão mais recente do Terraria Ajustado..."
echo
curl -fsSL "https://raw.githubusercontent.com/fedantasc/testes/main/terraria-ajustado/instalar.sh?v=$(date +%s)" | bash
echo
echo "Pode fechar esta janela."
