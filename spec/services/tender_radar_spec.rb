require "rails_helper"

RSpec.describe TenderRadar do
  let(:now) { Time.zone.parse("2027-01-04 06:40") }
  let(:waits) { [] }

  def radar(client, **options)
    described_class.new(client: client, now: now, sleeper: ->(seconds) { waits << seconds }, **options)
  end

  def irrelevant(overrides = {})
    pncp_item({ objetoCompra: "Aquisição de gêneros alimentícios", informacaoComplementar: "Merenda escolar" }.merge(overrides))
  end

  it "percorre todas as páginas, uma por vez, com pausa, e só guarda o que tem palavra-chave" do
    client = FakePncpClient.new([ pncp_item(seq: 1), irrelevant(seq: 2) ], [ irrelevant(seq: 3), pncp_item(seq: 4, "dataEncerramentoProposta" => "2027-01-05T10:00:00") ], [ irrelevant(seq: 5) ])

    run = radar(client).run

    expect(client.requested.map(&:first)).to eq([ 1, 2, 3 ])
    expect(client.requested.map(&:last).uniq).to eq([ Date.new(2027, 3, 5) ])
    expect(waits).to eq([ 2, 2 ])
    expect(run).to have_attributes(status: "complete", total_pages: 3, pages_read: 3, failed_pages: [], fetched_count: 5,
                                   keyword_count: 2, passed_count: 1, new_count: 1)
    expect(Tender.count).to eq(2)
    expect(Tender.find_by!(sequence_number: 1)).to have_attributes(screening: "passed", status: "new", first_run: run, last_run: run)
    expect(Tender.find_by!(sequence_number: 4)).to have_attributes(screening: "discarded", discard_reason: "short_deadline")
  end

  it "grava os dados da publicação, com datas em horário de Brasília e valor em centavos" do
    radar(FakePncpClient.new([ pncp_item(seq: 7) ])).run

    tender = Tender.sole
    expect(tender).to have_attributes(subject: /software de gestão/, agency_name: "MUNICIPIO DE EXEMPLO", agency_cnpj: "12345678000195",
                                      city: "Exemplo", state: "MG", estimated_value_cents: 4_800_050, awarded_value_cents: nil,
                                      situation_name: "Divulgada no PNCP", legal_basis: "Lei 14.133/2021, Art. 75, II", year: 2026, sequence_number: 7)
    expect(tender.proposals_close_at).to eq(Time.new(2027, 1, 15, 10, 0, 0, "-03:00"))
    expect(tender.raw["numeroControlePNCP"]).to eq(tender.pncp_control_number)
    expect(tender.pncp_url).to eq("https://pncp.gov.br/app/editais/12345678000195/2026/7")
  end

  it "valor estimado zero ou ausente fica como não informado" do
    radar(FakePncpClient.new([ pncp_item(seq: 1, "valorTotalEstimado" => 0), pncp_item(seq: 2, "valorTotalEstimado" => nil) ])).run
    expect(Tender.pluck(:estimated_value_cents)).to eq([ nil, nil ])
  end

  it "página que falha de vez fica marcada e a rodada segue, incompleta" do
    client = FakePncpClient.new([ pncp_item(seq: 1) ], Pncp::Error.new("HTTP 500", status: 500), [ pncp_item(seq: 3) ])

    run = radar(client).run

    expect(run).to have_attributes(status: "incomplete", pages_read: 2, failed_pages: [ 2 ], fetched_count: 2)
    expect(run).to be_problem
    expect(Tender.pluck(:sequence_number)).to contain_exactly(1, 3)
  end

  it "sem a 1ª página, a rodada falha" do
    run = radar(FakePncpClient.new(Pncp::Error.new("Net::ReadTimeout: timeout"))).run
    expect(run).to have_attributes(status: "failed", pages_read: 0, error_message: /1ª página: Net::ReadTimeout/)
    expect(run.finished_at).to be_present
  end

  it "erro inesperado no meio também termina a rodada como Falhou" do
    client = FakePncpClient.new([ pncp_item(seq: 1) ])
    allow(Tender).to receive(:attributes_from_pncp).and_raise(NoMethodError, "quebrou")

    run = radar(client).run
    expect(run).to have_attributes(status: "failed", error_message: /NoMethodError: quebrou/)
  end

  describe "rodada repetida" do
    it "não duplica nem mexe no status decidido" do
      radar(FakePncpClient.new([ pncp_item(seq: 1) ])).run
      Tender.sole.update!(status: "analyzing")

      second = radar(FakePncpClient.new([ pncp_item(seq: 1) ])).run

      expect(Tender.count).to eq(1)
      expect(Tender.sole).to have_attributes(status: "analyzing", last_run: second)
      expect(second.new_count).to eq(0)
    end

    it "atualiza prazo, valor e situação e reaplica as regras" do
      radar(FakePncpClient.new([ pncp_item(seq: 1) ])).run
      first_digest = Tender.sole.content_digest

      radar(FakePncpClient.new([ pncp_item(seq: 1, "dataEncerramentoProposta" => "2027-01-05T10:00:00", "valorTotalEstimado" => 30_000) ])).run
      expect(Tender.sole).to have_attributes(screening: "discarded", discard_reason: "short_deadline", estimated_value_cents: 3_000_000, content_digest: first_digest)

      radar(FakePncpClient.new([ pncp_item(seq: 1, "dataEncerramentoProposta" => "2027-01-20T10:00:00") ])).run
      expect(Tender.sole).to have_attributes(screening: "passed", discard_reason: nil, proposals_close_at: Time.zone.parse("2027-01-20 10:00"))

      radar(FakePncpClient.new([ pncp_item(seq: 1, "situacaoCompraId" => 4, "situacaoCompraNome" => "Suspensa") ])).run
      expect(Tender.sole).to have_attributes(screening: "discarded", discard_reason: "situation", situation_name: "Suspensa")
    end

    it "mudou o objeto, refaz a triagem" do
      radar(FakePncpClient.new([ pncp_item(seq: 1) ])).run
      digest = Tender.sole.content_digest

      radar(FakePncpClient.new([ pncp_item(seq: 1, objetoCompra: "Aquisição de gás de cozinha", informacaoComplementar: nil) ])).run

      expect(Tender.sole).to have_attributes(screening: "discarded", discard_reason: "no_keyword", matched_keywords: [])
      expect(Tender.sole.content_digest).not_to eq(digest)
    end
  end

  describe "uma rodada por vez" do
    it "não começa outra com uma em andamento" do
      create(:tender_run, status: "running", started_at: now - 10.minutes, finished_at: nil)
      client = FakePncpClient.new([ pncp_item ])

      expect(radar(client).run).to be_nil
      expect(client.requested).to be_empty
      expect(TenderRun.count).to eq(1)
    end

    it "rodada parada há mais de 2 horas vira Falhou e a nova começa" do
      stale = create(:tender_run, status: "running", started_at: now - 3.hours, finished_at: nil)

      run = radar(FakePncpClient.new([ pncp_item ])).run

      expect(run).to be_status_complete
      expect(stale.reload).to have_attributes(status: "failed", error_message: /Interrompida/)
    end
  end

  it "usa a rodada reservada no clique" do
    reserved = TenderRun.reserve!(trigger: "manual", now: now)
    run = radar(FakePncpClient.new([ pncp_item ]), run: reserved).run
    expect(run).to eq(reserved)
    expect(reserved.reload).to have_attributes(status: "complete", pages_read: 1)
    expect(TenderRun.count).to eq(1)
  end

  it "rodada reservada que já não está em andamento não roda" do
    reserved = create(:tender_run, status: "failed")
    client = FakePncpClient.new([ pncp_item ])
    expect(radar(client, run: reserved).run).to be_nil
    expect(client.requested).to be_empty
  end

  it "a tela recebe um refresh a cada página e no fim" do
    expect { radar(FakePncpClient.new([ pncp_item ], [ pncp_item ])).run }
      .to have_enqueued_job(Turbo::Streams::BroadcastStreamJob).at_least(4).times
  end

  describe "nota por IA" do
    before { configure_ai }

    it "depois de ler as páginas, a IA avalia o que passou e a rodada conta as chamadas, a nota alta e o custo" do
      ai = FakeAnthropicClient.new(ai_reply(aderencia: 35), ai_reply(aderencia: 2, recorrencia: 2, viabilidade: 2))
      scoring = ->(run) { TenderScoring.new(run: run, client: ai, now: now) }
      reserved = TenderRun.reserve!(trigger: "manual", now: now)
      pages = FakePncpClient.new([ pncp_item(seq: 1), pncp_item(seq: 2, "dataEncerramentoProposta" => "2027-01-20T10:00:00"), irrelevant(seq: 3) ])

      run = radar(pages, run: reserved, scoring: scoring.call(reserved)).run

      expect(ai.requests.size).to eq(2)
      expect(run).to have_attributes(status: "complete", ai_count: 2, high_score_count: 1, ai_failed_count: 0)
      expect(run.ai_cost_usd).to eq(BigDecimal("0.00054"))
      expect(Tender.order(:sequence_number).pluck(:score)).to eq([ 85, 25 ])
    end

    it "no fim da rodada, avisa por e-mail as novas com nota alta" do
      Setting[:tender_alert_emails] = [ "rafael@exemplo.com" ]
      reserved = TenderRun.reserve!(trigger: "manual", now: now)
      scoring = TenderScoring.new(run: reserved, client: FakeAnthropicClient.new(ai_reply(aderencia: 35)), now: now)

      expect { radar(FakePncpClient.new([ pncp_item(seq: 1) ]), run: reserved, scoring: scoring).run }
        .to have_enqueued_mail(TenderMailer, :summary)
      expect(reserved.reload).to have_attributes(alerted_at: be_present, alert_report: include("dispensas" => 1))
      expect(Tender.sole.alerted_at).to be_present
    end

    it "rodada repetida não chama a IA de novo para o mesmo texto" do
      ai = FakeAnthropicClient.new(ai_reply)
      first = TenderRun.reserve!(trigger: "manual", now: now)
      radar(FakePncpClient.new([ pncp_item(seq: 1) ]), run: first, scoring: TenderScoring.new(run: first, client: ai, now: now)).run

      second = TenderRun.reserve!(trigger: "manual", now: now + 1.minute)
      radar(FakePncpClient.new([ pncp_item(seq: 1, "valorTotalEstimado" => 30_000) ]), run: second,
                                scoring: TenderScoring.new(run: second, client: ai, now: now)).run

      expect(ai.requests.size).to eq(1)
      expect(Tender.sole).to have_attributes(ai_status: "scored", score: 80, estimated_value_cents: 3_000_000)
      expect(second.reload).to have_attributes(ai_count: 0, high_score_count: 1)
    end

    it "a IA falhou: a dispensa fica sem nota, na lista, e a rodada registra a falha" do
      reserved = TenderRun.reserve!(trigger: "manual", now: now)
      run = radar(FakePncpClient.new([ pncp_item(seq: 1) ]), run: reserved,
                                     scoring: TenderScoring.new(run: reserved, client: FakeAnthropicClient.new(ai_reply(text: "{}")), now: now)).run

      expect(run).to have_attributes(status: "complete", ai_count: 1, ai_failed_count: 1)
      expect(Tender.sole).to have_attributes(screening: "passed", ai_status: "failed", score: nil)
      expect(Tender.to_validate).to include(Tender.sole)
    end
  end

  it "registra quem pediu o Buscar agora" do
    user = create(:user)
    run = radar(FakePncpClient.new([]), trigger: "manual", user: user).run
    expect(run).to have_attributes(trigger: "manual", user: user, status: "complete", total_pages: 1)
  end
end
