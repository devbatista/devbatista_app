module Mcp
  module Tools
    # O "Virar oportunidade" da tela (TenderConversion): mesma regra, mesmo clique duplo sem duplicar.
    class VirarOportunidade < Base
      include TenderData

      tool_name "virar_oportunidade"
      title "Virar oportunidade no Comercial"
      description <<~TEXT.squish
        Cria a oportunidade no Comercial a partir de uma dispensa do Radar de licitações e liga as duas: o órgão vira empresa
        Prospect (achada pelo CNPJ ou cadastrada) e a oportunidade nasce na etapa Proposta, com o próximo passo "Enviar
        proposta" no encerramento. Só use quando o usuário pedir, depois de confirmar com ele qual dispensa. Chamar de novo
        devolve a mesma oportunidade, sem duplicar.
      TEXT
      writes
      input_schema(properties: { id: { type: "string" } }, required: [ "id" ], additionalProperties: false)

      def execute(id:)
        tender = find_tender(id, :convert?)
        authorize(Opportunity, :create?)
        result = TenderConversion.new(tender, user: user, create_company: Pundit.policy(user, Company).create?).call
        fail!(result.error) unless result.success?

        tender_details(tender.reload).merge(oportunidade_criada: result.created, empresa_nova: result.created && result.company.previously_new_record?)
      end
    end
  end
end
