module Mcp
  module Tools
    class ReabrirLicitacao < Base
      include TenderData

      tool_name "reabrir_licitacao"
      title "Reabrir dispensa descartada"
      description "Reabre uma dispensa que o usuário descartou no Radar de licitações: volta para Em análise."
      writes
      input_schema(properties: { id: { type: "string" } }, required: [ "id" ], additionalProperties: false)

      def execute(id:)
        tender = find_tender(id, :reopen?)
        fail!("Só uma dispensa descartada pode ser reaberta.") unless tender.reopen!

        tender_details(tender)
      end
    end
  end
end
