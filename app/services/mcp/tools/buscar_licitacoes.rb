module Mcp
  module Tools
    # Lista do Radar de licitações (docs/specs/radar-licitacoes), com os mesmos filtros da tela.
    class BuscarLicitacoes < Base
      include TenderData

      tool_name "buscar_licitacoes"
      title "Buscar dispensas no Radar de licitações"
      description <<~TEXT.squish
        Dispensas eletrônicas do PNCP encontradas pelo Radar de licitações. aba para_validar (padrão): as que passaram no
        filtro e as que o usuário já tocou, pela maior nota (sem nota no fim, nunca escondidas pela nota mínima). aba
        descartadas: as que o filtro descartou, com o motivo. Filtros: status (new, analyzing, discarded, converted), uf,
        nota_minima (0 a 100), sem_nota, prazo (3, 7, 15, 30 dias ou encerrado). Para o detalhe, use ver_licitacao.
      TEXT
      read_only
      input_schema(
        properties: {
          aba: { type: "string", enum: %w[para_validar descartadas] },
          status: { type: "string", enum: Tender.statuses.keys },
          uf: { type: "string", description: "Sigla da UF, como MG" },
          nota_minima: { type: "integer", minimum: 0, maximum: 100, description: "Padrão: nenhuma. As sem nota continuam na lista" },
          sem_nota: { type: "boolean", description: "Só as que estão sem nota da IA" },
          prazo: { type: "string", enum: Tender::DEADLINE_FILTERS.keys, description: "Encerra em até N dias, ou encerrado" },
          **PAGINATION
        },
        additionalProperties: false
      )

      def execute(aba: "para_validar", status: nil, uf: nil, nota_minima: nil, sem_nota: false, prazo: nil, pagina: 1, por_pagina: nil)
        authorize(Tender, :index?)
        scope = aba == "descartadas" ? policy_scope(Tender).filter_discarded : policy_scope(Tender).to_validate
        scope = scope.where(status: status) if status
        scope = scope.where(state: uf.to_s.upcase) if uf.present?
        scope = scope.deadline_filter(prazo)
        scope = scope.without_score if sem_nota
        scope = scope.min_score_or_unscored(nota_minima) if nota_minima && !sem_nota
        tenders, paging = paginate(scope.by_score.includes(:opportunity), pagina, por_pagina)
        { licitacoes: tenders.map { |tender| tender_summary(tender) }, paginacao: paging, link: link(:tenders) }
      end
    end
  end
end
