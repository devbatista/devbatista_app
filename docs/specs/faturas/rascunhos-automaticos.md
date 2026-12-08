# Faturas — rascunhos automáticos

Dezembro de 2026 · Continuação da [v1 das faturas](README.md), que deixou "geração automática de rascunhos" fora do escopo. Hoje a rotina de recorrências gera as receitas dos serviços contratados todo mês, mas a fatura que cobra essas receitas é montada à mão: abrir Faturas, escolher o cliente, marcar as receitas, conferir o vencimento. Para os clientes recorrentes, isso é sempre igual.

Aqui a rotina passa a **montar o rascunho** perto do vencimento. A emissão e o envio continuam comigo: o rascunho é uma sugestão pronta, não uma cobrança.

## Decisões

| Tema | Decisão |
| --- | --- |
| Quem entra | **Opt-in por cliente.** Novo campo no cadastro do cliente: "Gerar rascunho de fatura automaticamente" (`companies.auto_invoice`, desligado por padrão). Quem não usa fatura continua como está |
| Quando | **N dias antes do vencimento** da receita recorrente. `invoice_draft_days` em Configurações → Financeiro, card "Faturas"; padrão **10** |
| O que entra | As receitas em aberto do cliente (prevista, pendente ou vencida), sem fatura ativa, fora de qualquer rascunho, que nunca entraram num rascunho automático e que vencem até hoje + N dias. Basta uma receita recorrente na janela para gerar; as avulsas do mesmo cliente que vencem até lá vão junto |
| Um ou vários | **Um rascunho automático por cliente.** Se o cliente já tem um rascunho automático aberto, as receitas novas entram nele em vez de abrir outro (dois serviços com dias de vencimento próximos viram uma fatura só). Rascunho criado à mão não é mexido |
| Vencimento | O da receita que vence primeiro, mas nunca antes de hoje + 3 dias (a mesma regra do "Nova fatura") |
| Contato | O contato principal do cliente, como no rascunho manual |
| Emissão e envio | **Manuais.** A rotina não emite nem envia. Emissão automática fica para depois |
| Aviso | Novo alerta "Rascunhos de fatura" para admin e financeiro, um por rascunho: "Rascunho de fatura pronto: Filóo Saúde · R$ 8.000 · vence 06/01. Confira e emita." |
| Rascunho excluído | As receitas dele **não voltam** para a rotina: ficam na lista "Receitas sem fatura" para eu faturar à mão. Assim, excluir um rascunho não faz a rotina recriá-lo no dia seguinte |

Exemplo: o serviço de Desenvolvimento de Software da Filóo é pós-pago, com vencimento no dia 6. A receita de dezembro/2026 vence em 06/01/2027. Com N = 10, o rascunho aparece em **27/12/2026**, com vencimento em 06/01/2027.

## Na rotina de recorrências

Um passo novo no `RecurrenceRoutine#run!`, depois de `promote_forecasts` e antes de `mark_overdue`. Ele também roda no botão "Executar rotina agora".

1. **Limpeza dos rascunhos automáticos abertos:** tira os itens cuja receita não está mais em aberto (paga ou cancelada desde então) e exclui o rascunho que ficar vazio.
2. **Para cada cliente com `auto_invoice`**, separa as receitas faturáveis que vencem até `today + invoice_draft_days`. Se nenhuma for recorrente, passa para o próximo cliente.
3. Acrescenta as receitas ao rascunho automático aberto do cliente ou cria um novo (`automatic: true`), recalcula o vencimento e marca `receivables.auto_invoiced_on = today` em cada receita.
4. Avisa o financeiro (`dedup_key: "invoice-<id>-draft"`). Se a rotina acrescentar receitas a um rascunho que já foi avisado, não sai um segundo aviso.

O passo é **idempotente**: rodar duas vezes no mesmo dia não duplica rascunho, item nem aviso. Se o lote de um cliente der erro, os outros clientes seguem e o erro vai para os avisos da execução (`RecurrenceRun#warnings`).

`RecurrenceRun` ganha `drafted_count` (rascunhos criados ou com receitas acrescentadas). A tela de recorrências mostra esse número junto de "títulos gerados".

## Itens acompanham a receita até a emissão

Hoje os itens copiam descrição, competência e valor da receita **quando o rascunho é montado**. Com o rascunho criado dias antes, um reajuste no serviço contratado (`reprice_future_receivables`) deixaria o rascunho com o valor antigo.

Por isso o `Invoice#issue!` passa a **copiar de novo** descrição, competência e valor de cada receita no momento da emissão, para qualquer rascunho, manual ou automático. Depois de emitida, a fatura continua travada como na v1.

## Na tela

- **Cadastro do cliente:** checkbox "Gerar rascunho de fatura automaticamente", com a ajuda "Monta o rascunho N dias antes do vencimento das receitas recorrentes. A emissão continua manual."
- **Configurações → Financeiro → Faturas:** "Antecedência do rascunho automático" (dias, de 1 a 30).
- **Faturas:** os rascunhos automáticos levam a etiqueta "automático" na lista e na tela da fatura. O KPI "Rascunhos" continua contando todos.
- **Receitas sem fatura** (topo de Faturas): sem mudança. Receitas que estão num rascunho, automático ou não, já ficam fora dessa lista.

## Dados

```
companies.auto_invoice          boolean, default false, null false
invoices.automatic              boolean, default false, null false
receivables.auto_invoiced_on    date (data em que entrou num rascunho automático; não volta a nulo)
recurrence_runs.drafted_count   integer, default 0, null false
settings: invoice_draft_days    padrão 10
notifications: kind "invoice_draft_ready" (roles admin e financeiro, área financeiro, nível info)
```

## Testes

- Cliente sem `auto_invoice` não ganha rascunho.
- Receita recorrente fora da janela não gera; dentro da janela gera, com o vencimento certo (pré-pago e pós-pago).
- Avulsa do mesmo cliente na janela entra junto; avulsa sozinha não gera.
- Segunda execução no mesmo dia não duplica nada.
- Segunda receita recorrente na janela entra no rascunho automático aberto; rascunho manual do cliente não é tocado.
- Rascunho excluído: as receitas dele não voltam no dia seguinte e aparecem em "Receitas sem fatura".
- Receita paga ou cancelada depois do rascunho sai dele; o rascunho vazio é excluído.
- Reajuste do serviço depois do rascunho: a fatura emitida sai com o valor novo.
- Erro num cliente não interrompe os outros e aparece nos avisos da execução.

## Fora desta entrega

Emissão e envio automáticos, regra por serviço contratado em vez de por cliente, lembretes ao cliente antes do vencimento e geração de rascunho para clientes sem serviço recorrente.
