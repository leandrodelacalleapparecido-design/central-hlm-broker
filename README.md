# Central HLM Broker

Sistema interno de gestão da HLM Broker: vendas e comissões, caixa, equipes, check-in nos stands, agenda e notas para a contabilidade.

- **No ar:** https://centralhlm.com.br (Hostinger, arquivo `public_html/index.html`)
- **Dados e login:** Supabase. Este repositório tem só o código; nenhum dado e nenhuma senha.

## Arquivos

| Caminho | O que é |
|---|---|
| `index.html` | A Central inteira (tela e lógica em um arquivo só) |
| `banco/0-estrutura-completa.sql` | Estrutura completa do banco: tabelas, funções, regras de acesso e agendamentos |
| `banco/1` a `5` | Histórico das mudanças de dezembro de 2026, já incluídas no arquivo 0 |
| `supabase/functions/checkin-sync/` | Função que copia o app Check-in Stands às 10h15, 12h e 16h |

## Como funciona

- A maior parte dos dados fica na tabela `docs` (`colecao`, `id`, `dados` em JSON). A tabela `colecoes` diz qual perfil lê e grava cada coleção; com `por_equipe`, gerentes e superintendentes só recebem o que é das próprias equipes.
- Perfis em `perfis`: `socio`, `administrativo`, `superintendente` e `gestor`. Quem vê o quê é decidido no banco (RLS), pelas funções `posso`, `meu_nivel` e `vejo_equipe`.
- Os formatos de cada coleção estão no comentário “Para o Claude que for lançar por conversa”, dentro do `index.html`.
- Arquivos de notas ficam no bucket privado `anexos`. A pasta `socios/` é só da Diretoria.
- Caixa: tudo em `lancamentos`; `conta: true` indica que passou pela conta da empresa. `caixa_empresa` só vale pelo saldo inicial.
- Imposto: previsão fixa de 20% (constante `IMPOSTO`), a rever no fim do primeiro trimestre de 2027.

## Publicar

Trocar o `index.html` da `public_html` na Hostinger.

## O que não está aqui

- Os dados: vendas, caixa, corretores, notas, perfis e equipes. Ficam só no Supabase.
- Os segredos `CHECKIN_EMAIL` e `CHECKIN_SENHA`, guardados no Supabase.
