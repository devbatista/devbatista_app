module Mcp
  module Tools
    # A análise da tela (Tender#record_analysis!): "disputaria?", "exige atestado?" e anotação.
    class AnalisarLicitacao < Base
      include TenderData

      tool_name "analisar_licitacao"
      title "Registrar análise de dispensa"
      description <<~TEXT.squish
        Registra a análise de uma dispensa do Radar de licitações: disputaria (true/false), exige_atestado (sim, nao,
        nao_sei; só se confirma no edital) e anotacao (substitui a atual; vazia apaga). Informe só o que for mudar. Uma
        dispensa Nova passa a Em análise. Registre o que o usuário decidiu ou pediu, não uma suposição sua.
      TEXT
      writes
      input_schema(
        properties: {
          id: { type: "string" },
          disputaria: { type: "boolean" },
          exige_atestado: { type: "string", enum: CERTIFICATE_KEYS.keys },
          anotacao: { type: "string", maxLength: 5_000 }
        },
        required: [ "id" ], additionalProperties: false
      )

      def execute(id:, **changes)
        tender = find_tender(id, :update?)
        fail!("Informe disputaria, exige_atestado ou anotacao.") if changes.empty?

        attrs = {}
        attrs[:would_bid] = changes[:disputaria] if changes.key?(:disputaria)
        attrs[:requires_certificate] = CERTIFICATE_KEYS.fetch(changes[:exige_atestado]) if changes.key?(:exige_atestado)
        attrs[:notes] = changes[:anotacao].to_s.strip.presence if changes.key?(:anotacao)
        tender.record_analysis!(attrs)
        tender_details(tender)
      end
    end
  end
end
