require "rails_helper"

RSpec.describe "Comercial" do
  let(:comercial) { create(:user, :comercial) }

  it "monta o pipeline com leads e oportunidades" do
    create(:lead, company_name: "Transportes Lima", status: "new")
    create(:opportunity, title: "Portal de Pedidos", stage: "proposal")
    sign_in comercial
    get pipeline_path
    expect(response.body).to include("Transportes Lima", "Portal de Pedidos", "Novo Lead", "Negociação")
  end

  it "move o lead entre as etapas de lead pelo quadro" do
    lead = create(:lead)
    sign_in comercial
    patch move_lead_path(lead, to: "contacted", format: :json)
    expect(response.parsed_body["ok"]).to be(true)
    expect(lead.reload).to be_status_contacted
  end

  it "não deixa o lead pular para etapa de oportunidade sem converter" do
    lead = create(:lead)
    sign_in comercial
    patch move_lead_path(lead, to: "meeting", format: :json)
    expect(response).to have_http_status(:unprocessable_entity)
  end

  it "marca a oportunidade como perdida com motivo" do
    opp = create(:opportunity)
    sign_in comercial
    patch lose_opportunity_path(opp), params: { loss: { lost_reason: "Sem orçamento" } }
    expect(opp.reload).to be_stage_lost
  end

  it "converte o lead pela tela" do
    lead = create(:lead, status: "qualified")
    sign_in comercial
    post lead_conversion_path(lead), params: { conversion: { trade_name: "Nova Empresa", cnpj: "11.222.333/0001-81", contact_name: "Ana",
                                                             title: "Projeto", stage: "meeting", user_id: comercial.id, contact_primary: "1" } }
    company = Company.find_by!(trade_name: "Nova Empresa")
    expect(response).to redirect_to(company_path(company))
    expect(company.opportunities.count).to eq(1)
  end

  it "cria proposta com itens e calcula o total" do
    company = create(:company)
    service = create(:service, default_price_cents: 300_000)
    sign_in comercial
    post proposals_path, params: { proposal: { title: "Portal", company_id: company.id, user_id: comercial.id, valid_until: Date.current + 15,
                                               items_attributes: { "0" => { service_id: service.id, price: "2500", recurrence: "monthly" },
                                                                   "1" => { service_id: service.id, price: "1000", recurrence: "one_off" } } } }
    proposal = Proposal.last
    expect(response).to redirect_to(proposal_path(proposal))
    expect(proposal.total_cents).to eq(350_000)
  end

  it "salva item com valor em branco como 0 e mostra o 0 no formulário" do
    proposal = create(:proposal, company: create(:company))
    item = proposal.items.first
    sign_in comercial
    patch proposal_path(proposal), params: { proposal: { title: proposal.title,
                                                         items_attributes: { "0" => { id: item.id, service_id: item.service_id, price: "" } } } }
    expect(response).to redirect_to(proposal_path(proposal))
    expect([ item.reload.price_cents, proposal.reload.total_cents ]).to eq([ 0, 0 ])

    get edit_proposal_path(proposal)
    expect(response.body).to include('value="0.00"', "-100% do padrão")
  end

  it "envia, aprova e gera o contrato" do
    proposal = create(:proposal, company: create(:company))
    sign_in comercial
    patch mark_proposal_path(proposal, to: "sent")
    expect(proposal.reload).to be_sent
    post approve_proposal_path(proposal), params: { approval: { approved_on: Date.current, start_date: Date.current, end_date: Date.current + 1.year, due_day: 10, renewal: "manual" } }
    expect(proposal.reload).to be_approved
    expect(response).to redirect_to(contract_path(proposal.contract))
  end

  it "responde 403 para quem não acessa o Comercial" do
    sign_in create(:user, :suporte)
    get pipeline_path
    expect(response).to have_http_status(:forbidden)
  end

  it "deixa o financeiro consultar, mas não criar proposta" do
    sign_in create(:user, :financeiro)
    get proposals_path
    expect(response).to have_http_status(:ok)
    post proposals_path, params: { proposal: { title: "X" } }
    expect(response).to have_http_status(:forbidden)
  end

  describe "sinais de dor do lead" do
    let(:signals) { { slow_response: "1", repeated_questions: "0", manual_tasks: "1", manual_process: "0" } }

    it "marca e desmarca os sinais pela ficha e mostra a nota" do
      lead = create(:lead, repeated_questions: true)
      sign_in comercial
      get lead_path(lead)
      expect(response.body).to include("Sinais de dor", "1/4", "Salvar sinais", "Perguntas repetidas")

      patch lead_path(lead), params: { lead: signals }
      expect(response).to redirect_to(lead_path(lead))
      lead.reload
      expect([ lead.slow_response, lead.repeated_questions, lead.manual_tasks, lead.manual_process ]).to eq([ true, false, true, false ])
      expect(lead.pain_score).to eq(2)
      follow_redirect!
      expect(response.body).to include("2/4")
    end

    it "mostra os sinais só para leitura no lead fechado" do
      lead = create(:lead, slow_response: true)
      lead.mark_lost!(reason: "Preço")
      sign_in comercial
      get lead_path(lead)
      expect(response.body).to include("Sinais de dor", "1/4")
      expect(response.body).not_to include("Salvar sinais")
    end

    it "traz os sinais no formulário do lead" do
      sign_in comercial
      get new_lead_path
      expect(response.body).to include("lead[slow_response]", "lead[manual_process]", "Faz agendamento, orçamento ou cobrança manual")
    end

    it "mostra a nota na listagem, filtra por nota mínima e ordena pela maior dor" do
      create(:lead, name: "Sem Dor")
      create(:lead, name: "Dor Um", manual_tasks: true)
      create(:lead, name: "Dor Tres", slow_response: true, repeated_questions: true, manual_process: true)
      sign_in comercial

      get leads_path(dor_minima: 2)
      expect(response.body).to include("Dor Tres", "3/4")
      expect(response.body).not_to include("Dor Um", "Sem Dor")

      get leads_path(ordem: "dor")
      expect(response.body.index("Dor Tres")).to be < response.body.index("Dor Um")
      expect(response.body.index("Dor Um")).to be < response.body.index("Sem Dor")
    end

    it "não deixa quem só consulta o Comercial alterar os sinais" do
      lead = create(:lead)
      sign_in create(:user, :financeiro)
      get lead_path(lead)
      expect(response.body).to include("Sinais de dor")
      expect(response.body).not_to include("Salvar sinais")
      patch lead_path(lead), params: { lead: signals }
      expect(response).to have_http_status(:forbidden)
      expect(lead.reload.pain_score).to eq(0)
    end
  end
end
