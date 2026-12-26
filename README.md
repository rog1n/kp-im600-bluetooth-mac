<div align="center">

# KP-IM600 por Bluetooth no Mac

**Imprima etiquetas na impressora térmica Knup KP-IM600 sem cabo, com o `Cmd+P` de qualquer aplicativo.**

<img src="imagens/impressora.svg" alt="Ilustração de um MacBook enviando uma etiqueta por Bluetooth para uma impressora térmica" width="820">

### [⬇️ Baixar o instalador](https://github.com/rog1n/kp-im600-bluetooth-mac/releases/latest)

macOS 12 ou mais recente · Apple Silicon e Intel · Código aberto

</div>

> Unofficial macOS driver that prints to the Knup KP-IM600 thermal label printer over Bluetooth LE.

## Por que existe

No Windows a KP-IM600 imprime por Bluetooth, mas no Mac ela só funcionava pelo cabo USB.
Este driver cria uma impressora chamada **KP-IM600 Bluetooth** no macOS e cuida da conexão sozinho.

- Funciona com `Cmd+P`, como qualquer impressora
- Não precisa parear: conecta na hora de imprimir e desconecta em seguida
- Tamanhos de etiqueta prontos e personalizados
- Não interfere na impressora instalada por cabo
- Não acessa a internet

## Instalar

1. Baixe o arquivo `.pkg` em [Releases](https://github.com/rog1n/kp-im600-bluetooth-mac/releases/latest) e abra-o.
2. O macOS vai avisar que não pôde verificar o arquivo, porque ele não é assinado com uma conta paga da Apple.
   Feche o aviso, abra **Ajustes do Sistema → Privacidade e Segurança** e clique em **Abrir Mesmo Assim**.
3. Conclua a instalação com a senha do Mac.
4. Clique em **Permitir** quando o Mac pedir acesso ao Bluetooth.

## Imprimir

1. Ligue a impressora e desconecte-a de outros aparelhos (celular ou PC).
2. Aperte `Cmd+P` e escolha **KP-IM600 Bluetooth**.
3. Selecione o tamanho da etiqueta e imprima.

Quer testar? Use a [etiqueta de 100 x 150 mm](testes/etiqueta-teste-100x150.pdf).

## Tamanhos e opções

| Opção | Valores |
|---|---|
| Tamanho | 100 x 150, 100 x 100, 50 x 100 mm ou personalizado (até 108 mm de largura) |
| Tipo de papel | Atual da impressora, com espaço, com marca preta ou contínuo |
| Espaço entre etiquetas | 1 a 10 mm |
| Escurecimento | 0 a 15 |
| Velocidade | Atual da impressora ou 2 a 6 |
| Tons de cinza | Preto e branco (texto e códigos) ou pontilhado (fotos) |
| Orientação | Normal ou girada em 180 graus |

Para criar um tamanho: `Cmd+P` → **Tamanho do Papel** → **Gerenciar Tamanhos Personalizados**. Deixe as margens em 0.

## Problemas comuns

| Problema | O que fazer |
|---|---|
| Impressora não encontrada | Confira se está ligada, perto do Mac e livre de outros aparelhos. O trabalho fica esperando. |
| Bluetooth sem permissão | **Ajustes do Sistema → Privacidade e Segurança → Bluetooth** e ative **KP-IM600 Bluetooth**. |
| Impressão parou no meio | Desligue e ligue a impressora e imprima de novo. |
| Sai deslocada ou pula etiquetas | Escolha **Etiqueta com espaço** e informe o espaço entre elas. |
| Demora para imprimir | Etiquetas cheias demoram mais: uma de 100 x 150 mm com borda levou cerca de 25 s nos testes. |
| Há mais de uma KP-IM600 por perto | O driver usa a primeira que encontrar. |

## Como funciona

```mermaid
flowchart LR
  A["Cmd+P"] --> B["Filtro CUPS<br>converte para TSPL"]
  B --> C["App KP-IM600 Bluetooth<br>127.0.0.1:19600"]
  C -->|"Bluetooth LE"| D["Impressora"]
```

O envio usa o serviço BLE `18F0`, característica `2AF1`. O app só aceita conexões do próprio Mac.

| Pasta | Conteúdo |
|---|---|
| `src` | Filtro em C, app em Swift e definição da impressora (PPD) |
| `instalador` | Geração do `.pkg` e desinstalador |
| `testes` | Etiqueta de teste |

## Compilar

Com as Command Line Tools da Apple instaladas:

```bash
./instalador/gerar.sh
```

O instalador é gerado na pasta `dist`.

## Desinstalar

Baixe o código do projeto e abra `instalador/desinstalar.command`.

## Estado do projeto

Testado com uma KP-IM600 em um Mac com Apple Silicon. Relatos de outros modelos e versões do macOS são bem-vindos nas
[issues](https://github.com/rog1n/kp-im600-bluetooth-mac/issues).

## Licença

[MIT](LICENSE). Projeto independente, sem vínculo com a Knup. A imagem é uma ilustração, não uma foto do produto.
