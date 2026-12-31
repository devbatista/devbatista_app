module Mcp
  module Tools
    class DescartarLicitacao < Base
      include TenderData

      tool_name "descartar_licitacao"
      title "Descartar dispensa"
      description <<~TEXT.squish
        Descarta uma dispensa do Radar de licitações, com motivo obrigatório (texto livre, como Fora do perfil, Exige
        atestado, Prazo curto, Valor baixo, Serviço presencial). Só faça quando o usuário pedir. Para desfazer, reabrir_licitacao.
      TEXT
      writes
      input_schema(
        properties: { id: { type: "string" }, motivo: { type: "string", minLength: 1, maxLength: 200 } },
        required: %w[id motivo], additionalProperties: false
      )

      def execute(id:, motivo:)
        tender = find_tender(id, :discard?)
        fail!("Esta dispensa já virou oportunidade.") if tender.status_converted?
        fail!("Informe o motivo do descarte.") unless tender.discard!(motivo)

        tender_details(tender)
      end
    end
  end
end
