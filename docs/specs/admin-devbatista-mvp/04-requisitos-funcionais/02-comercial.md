# Requisitos funcionais — Comercial

[← Requisitos funcionais](README.md) · [Índice geral](../README.md)

6. **Leads.** Como comercial, quero registrar leads com origem e serviço de interesse.
   - Origem obrigatória entre: WhatsApp, Indicação, Site, Diagnóstico, Meta Ads, Google Ads, LinkedIn, Outbound, Outros.
   - Data de entrada preenchida automaticamente.
   - Os formulários do site (Diagnóstico Tecnológico, e-book e contato) chegam como leads pelo webhook `/webhooks/site-leads`. Ver [Leads do site](../../leads-do-site/README.md).
   - Qualificação pelos sinais de dor, quatro marcações editáveis na ficha (card "Sinais de dor") e no formulário:
     - **Responde devagar**: demora para responder no WhatsApp ou atende só em horário comercial.
     - **Perguntas repetidas**: recebe muitas perguntas iguais (preço, horário, documentos, status).
     - **Tarefa manual**: a equipe gasta horas por semana com planilha, e-mail ou digitação.
     - **Processo manual**: faz agendamento, orçamento ou cobrança manual.
   - A nota de dor é a quantidade de sinais marcados (0 a 4). Aparece na ficha e na listagem, que filtra por nota mínima e ordena por "Maior dor". Na ficha, os sinais são editáveis enquanto o lead está em aberto.
7. **Pipeline.** Como comercial, quero um quadro kanban com 7 etapas para arrastar os negócios entre elas.
   - Etapas: Novo Lead, Contato Realizado, Qualificado, Reunião, Proposta, Negociação, Fechado.
   - Perdido pode ser marcado em qualquer etapa aberta e exige motivo da perda.
   - Cada coluna mostra a quantidade e o valor somado.
   - Novo Lead, Contato Realizado e Qualificado mostram leads. De Reunião em diante o cartão é a oportunidade criada na conversão do lead.
8. **Converter lead.** Como comercial, quero converter um lead qualificado em empresa, contato e oportunidade sem redigitar dados.
   - A conversão preenche os campos a partir do lead e avisa se já existe empresa com o mesmo CNPJ.
9. **Oportunidades.** Como comercial, quero registrar valor estimado, probabilidade e previsão de fechamento.
   - Previsão ponderada = valor estimado × probabilidade, exibida no pipeline e nos relatórios.
10. **Propostas.** Como comercial, quero montar uma proposta com um ou mais serviços do catálogo.
    - O total é a soma dos itens; o preço de cada item vem do preço padrão e pode ser alterado.
    - Status: Rascunho, Enviada, Visualizada, Aprovada, Recusada, Expirada.
    - Proposta Enviada ou Visualizada vira Expirada ao fim da validade; o responsável é avisado 3 dias antes.
    - O sistema gera o PDF da proposta e envia por e-mail ao cliente, com o PDF anexado e a resposta indo para o responsável. O envio passa Rascunho a Enviada, guarda o PDF enviado em Documentos e registra a interação; dá para reenviar enquanto a proposta estiver Enviada ou Visualizada.
    - O e-mail traz o link "Ver proposta", sem login; a primeira abertura pelo cliente passa Enviada a Visualizada. Proposta mandada por fora do sistema continua com as marcações manuais.
11. **Fechar negócio.** Como comercial, quero gerar contrato e serviços contratados a partir de uma proposta aprovada.
    - Cliente, serviços, valores e prazos vêm da proposta; a empresa passa a Ativo.
