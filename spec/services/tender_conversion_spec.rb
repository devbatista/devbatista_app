require "rails_helper"

RSpec.describe TenderConversion do
  let(:user) { create(:user) }
  let(:cnpj) { CnpjHelper.generate(12_345_678) }
  let(:tender) do
    create(:tender, subject: "Desenvolvimento de sistema web de protocolo", agency_name: "MUNICIPIO DE EXEMPLO", unit_name: "SECRETARIA DE ADMINISTRAÇÃO",
                    agency_cnpj: cnpj, city: "Exemplo", state: "MG", estimated_value_cents: 4_800_000, year: 2026, sequence_number: 7,
                    proposals_close_at: Time.zone.parse("2027-01-15 10:00"), ai_status: "scored", score: 82)
  end

  def convert(t = tender, **options) = described_class.new(t, user: user, **options).call

  it "cria o órgão como empresa Prospect e a oportunidade na etapa Proposta, e liga as duas" do
    result = convert

    expect(result).to be_success
    company = result.company
    expect(company).to have_attributes(legal_name: "MUNICIPIO DE EXEMPLO", trade_name: "MUNICIPIO DE EXEMPLO", cnpj: cnpj,
                                       status: "prospect", city: "Exemplo", state: "MG", notes: /Radar de licitações/)
    opportunity = result.opportunity
    expect(opportunity).to have_attributes(title: "Dispensa · Desenvolvimento de sistema web de protocolo", company: company, user: user, stage: "proposal",
                                           probability: 50, estimated_value_cents: 4_800_000, expected_close_on: Date.new(2027, 2, 14),
                                           next_step: "Enviar proposta da dispensa (encerra 15/01/2027 às 10:00)", next_step_on: Time.zone.parse("2027-01-15 10:00"))
    expect(opportunity.notes).to include("MUNICIPIO DE EXEMPLO · SECRETARIA DE ADMINISTRAÇÃO (Exemplo/MG)", "R$ 48.000,00", "Nota da IA: 82/100",
                                         "https://pncp.gov.br/app/editais/#{cnpj}/2026/7", "só se confirmam no edital")
    expect(tender.reload).to have_attributes(status: "converted", opportunity: opportunity, converted_at: be_present)
    expect(opportunity.tender).to eq(tender)
  end

  it "usa a empresa que já tem o CNPJ do órgão" do
    existing = create(:company, cnpj: cnpj, trade_name: "Prefeitura de Exemplo")
    expect { convert }.not_to change(Company, :count)
    expect(tender.reload.opportunity.company).to eq(existing)
  end

  it "clique duplo não duplica: devolve a mesma oportunidade" do
    first = convert
    second = convert(Tender.find(tender.id))

    expect(second).to have_attributes(success?: true, created: false, opportunity: first.opportunity)
    expect(Opportunity.count).to eq(1)
    expect(Company.count).to eq(1)
  end

  it "o banco também impede duas oportunidades na mesma licitação" do
    convert
    other = create(:tender)
    expect { other.update_columns(opportunity_id: tender.reload.opportunity_id, status: "converted") }.to raise_error(ActiveRecord::RecordNotUnique)
  end

  it "valor não informado vira 0 na oportunidade, como no Comercial" do
    tender.update!(estimated_value_cents: nil)
    expect(convert.opportunity.estimated_value_cents).to eq(0)
    expect(tender.opportunity.notes).to include("Valor estimado: não informado")
  end

  it "recusa a descartada, o órgão sem CNPJ e quem não cadastra empresa" do
    tender.update!(status: "discarded", user_discard_reason: "Fora do perfil")
    expect(convert.error).to match(/descartada não vira oportunidade/)

    tender.update!(status: "new", user_discard_reason: nil, agency_cnpj: nil)
    expect(convert.error).to match(/não tem CNPJ/)

    tender.update!(agency_cnpj: cnpj)
    expect(convert(create_company: false).error).to match(/seu perfil não cadastra empresas/)
    expect([ Opportunity.count, Company.count, tender.reload.status ]).to eq([ 0, 0, "new" ])
  end

  it "CNPJ inválido do órgão não cria nada pela metade" do
    tender.update!(agency_cnpj: "11111111111111")
    result = convert
    expect(result.error).to match(/Não foi possível criar a oportunidade: .*CNPJ/)
    expect([ Opportunity.count, Company.count, tender.reload.status ]).to eq([ 0, 0, "new" ])
  end

  it "apagar a oportunidade desfaz a ligação e a licitação volta para Em análise" do
    opportunity = convert.opportunity
    opportunity.destroy!
    expect(tender.reload).to have_attributes(status: "analyzing", opportunity: nil, converted_at: nil)
  end
end
