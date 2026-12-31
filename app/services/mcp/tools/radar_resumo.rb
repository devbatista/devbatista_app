module Mcp
  module Tools
    # Última rodada e números do painel do teste (TenderTestPanel), como na tela.
    class RadarResumo < Base
      include TenderData

      tool_name "radar_resumo"
      title "Resumo do Radar de licitações"
      description <<~TEXT.squish
        A rodada em andamento, a última terminada (completa, incompleta ou com falha, com os números) e o painel do teste num
        período (de/ate, AAAA-MM-DD; padrão: desde a 1ª rodada até hoje): total lido (soma das rodadas), passaram nas
        palavras-chave, nota mínima ou mais, marcadas "disputaria" e, dessas, sem exigência de atestado. Só números, sem conclusão.
      TEXT
      read_only
      input_schema(
        properties: { de: { type: "string", format: "date" }, ate: { type: "string", format: "date" } },
        additionalProperties: false
      )

      def execute(de: nil, ate: nil)
        authorize(Tender, :panel?)
        first = TenderRun.minimum(:started_at)&.in_time_zone(Tender::BRASILIA)&.to_date || Date.current
        dates = (date(de) || first)..(date(ate) || Date.current)
        numbers = TenderTestPanel.new(dates).numbers
        {
          rodada_em_andamento: run_data(TenderRun.current),
          ultima_rodada: run_data(TenderRun.finished.recent.first),
          painel: { de: dates.first.iso8601, ate: dates.last.iso8601, rodadas: numbers.runs, rodadas_com_problema: numbers.problem_runs,
                    total_lido: numbers.read, passaram_nas_palavras_chave: numbers.keyword, nota_minima: numbers.min_score,
                    nota_minima_ou_mais: numbers.high_score, disputaria: numbers.would_bid, disputaria_sem_atestado: numbers.would_bid_without_certificate },
          link: link(:panel_tenders)
        }
      end

      private

      def date(value)
        value.present? ? Date.iso8601(value) : nil
      rescue Date::Error
        fail!("Data inválida: #{value}. Use AAAA-MM-DD.")
      end
    end
  end
end
