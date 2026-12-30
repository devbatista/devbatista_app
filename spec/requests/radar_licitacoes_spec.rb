require "rails_helper"

RSpec.describe "Radar de licitações" do
  let(:admin) { create(:user, :admin) }

  describe "lista para validar" do
    before { sign_in admin }

    it "mostra objeto, órgão, município/UF, valor, prazo e status; valor ausente como não informado" do
      create(:tender, subject: "Sistema web de protocolo", proposals_close_at: 5.days.from_now.change(hour: 10), estimated_value_cents: 4_800_000)
      create(:tender, subject: "Portal da transparência", estimated_value_cents: nil, status: "analyzing")
      create(:tender, :filtered, subject: "Aplicativo com prazo curto")

      get tenders_path

      body = response.body
      expect(body).to include("Dispensas para validar", "Sistema web de protocolo", "MUNICIPIO DE EXEMPLO", "Exemplo/MG", "R$ 48.000",
                              "faltam 5 dias", "Nova", "Portal da transparência", "Não informado", "Em análise")
      expect(body).not_to include("R$ 0", "Aplicativo com prazo curto")
      expect(body.index("Sistema web de protocolo")).to be < body.index("Portal da transparência") # prazo mais próximo primeiro
    end

    it "o que já foi tocado continua na lista mesmo se a triagem mudou" do
      create(:tender, :filtered, subject: "Em análise e agora com prazo curto", status: "analyzing")
      get tenders_path
      expect(response.body).to include("Em análise e agora com prazo curto")
    end

    it "prazo encerrado é calculado pela data" do
      create(:tender, subject: "Já encerrou", proposals_close_at: 1.hour.ago)
      get tenders_path
      expect(response.body).to include("Prazo encerrado", "encerrado")
    end

    it "filtra por status" do
      create(:tender, subject: "Nova aqui")
      create(:tender, subject: "Em análise aqui", status: "analyzing")
      get tenders_path(status: "analyzing")
      expect(response.body).to include("Em análise aqui")
      expect(response.body).not_to include("Nova aqui")
    end

    it "menu próprio, fora do Comercial" do
      get tenders_path
      menu = response.body[/<aside class="side".*?<\/aside>/m]
      expect(menu).to include("Radar de licitações", %(href="#{tenders_path}"))
    end
  end

  describe "resultado da última rodada" do
    before { sign_in admin }

    it "mostra os números da rodada completa" do
      create(:tender_run, fetched_count: 877, keyword_count: 34, passed_count: 26, new_count: 5)
      get tenders_path
      expect(response.body).to include("Última rodada", "Completa", "877", "34", "26")
      expect(response.body).not_to include("ficou incompleta", "falhou")
    end

    it "alerta quando ficou incompleta, com as páginas que faltaram" do
      create(:tender_run, status: "incomplete", total_pages: 18, pages_read: 16, failed_pages: [ 10, 16 ])
      get tenders_path
      expect(response.body).to include("A última rodada ficou incompleta", "2 páginas não responderam", "10 e 16", "Incompleta")
    end

    it "alerta quando falhou" do
      create(:tender_run, status: "failed", pages_read: 0, total_pages: nil, error_message: "O PNCP não respondeu a 1ª página: HTTP 500")
      get tenders_path
      expect(response.body).to include("A última rodada falhou", "HTTP 500")
    end

    it "mostra a busca em andamento e desliga o Buscar agora" do
      create(:tender_run, status: "running", finished_at: nil, started_at: 5.minutes.ago, total_pages: 18, pages_read: 3)
      get tenders_path
      expect(response.body).to include("Busca em andamento", "3 de 18 páginas")
      expect(response.body).to match(/<button[^>]*disabled[^>]*>.*Buscando…/m)
      expect(response.body).not_to include(%(action="#{tender_runs_path}"))
    end
  end

  describe "descartadas pelo filtro" do
    before { sign_in admin }

    it "lista com o motivo e filtra por motivo" do
      create(:tender, :filtered, subject: "Aplicativo com prazo curto")
      create(:tender, screening: "discarded", discard_reason: "excluded_term", discard_detail: "sistema de ar-condicionado", subject: "Manutenção do ar", matched_keywords: [])
      create(:tender, subject: "Passou no filtro")

      get discarded_tenders_path
      expect(response.body).to include("Aplicativo com prazo curto", "Menos de 2 dias úteis para propor", "1 dia útil",
                                       "Manutenção do ar", "Termo que exclui", "sistema de ar-condicionado")
      expect(response.body).not_to include("Passou no filtro")

      get discarded_tenders_path(motivo: "excluded_term")
      expect(response.body).to include("Manutenção do ar")
      expect(response.body).not_to include("Aplicativo com prazo curto")
    end
  end

  describe "detalhe" do
    before { sign_in admin }

    it "mostra os dados, o link do edital no PNCP e o aviso do atestado" do
      tender = create(:tender, agency_cnpj: "01218643000179", year: 2024, sequence_number: 134, additional_info: "Pagamento mensal",
                               raw: { "numeroControlePNCP" => "01218643000179-1-000134/2024" })

      get tender_path(tender)

      expect(response.body).to include("https://pncp.gov.br/app/editais/01218643000179/2024/134", "Abrir no PNCP", "Pagamento mensal",
                                       "Exigência de atestado técnico e de documentos só se confirma no edital", "01.218.643/0001-79",
                                       "Dados originais do PNCP")
    end
  end

  describe "Buscar agora" do
    before { sign_in admin }

    it "reserva a rodada no clique e enfileira o job com ela; a tela já volta com a busca em andamento" do
      expect { post tender_runs_path }.to change(TenderRun, :count).by(1)

      run = TenderRun.sole
      expect(run).to have_attributes(status: "running", trigger: "manual", user: admin)
      expect(TenderRadarJob).to have_been_enqueued.with("manual", admin.id, run.id)
      expect(response).to redirect_to(tenders_path)

      follow_redirect!
      expect(response.body).to include("Busca iniciada", "Busca em andamento", "lendo a 1ª página", "Buscando…")
      expect(response.body).not_to include(%(action="#{tender_runs_path}"))
    end

    it "clique duplo não cria duas rodadas nem enfileira dois jobs" do
      2.times { post tender_runs_path }
      expect(TenderRun.count).to eq(1)
      expect(TenderRadarJob).to have_been_enqueued.exactly(:once)
      expect(flash[:alert]).to include("Já há uma busca em andamento")
    end

    it "se não conseguir enfileirar, a rodada não fica presa em andamento" do
      allow(TenderRadarJob).to receive(:perform_later).and_raise(RedisClient::CannotConnectError)
      post tender_runs_path
      expect(TenderRun.sole).to have_attributes(status: "failed", error_message: /enfileirar/)
      expect(flash[:alert]).to include("Não foi possível iniciar a busca")
    end

    it "o botão mostra Buscando… enquanto envia e a página assina as atualizações ao vivo" do
      get tenders_path
      expect(response.body).to include(%(data-turbo-submits-with="Buscando…"), %(<turbo-cable-stream-source channel="TenderRadarStreamsChannel"),
                                       %(name="turbo-refresh-method" content="morph"))
    end
  end

  describe "permissões" do
    it "quem não tem a área não vê o radar nem busca" do
      sign_in create(:user, :comercial)
      get tenders_path
      expect(response).to have_http_status(:forbidden)
      post tender_runs_path
      expect(response).to have_http_status(:forbidden)
    end

    it "leitura vê a lista, mas não busca" do
      sign_in create(:user, role: create(:role, permissions: { "licitacoes" => "read" }))
      get tenders_path
      expect(response).to have_http_status(:ok)
      expect(response.body).not_to include(%(action="#{tender_runs_path}"))
      post tender_runs_path
      expect(response).to have_http_status(:forbidden)
    end
  end

  describe "configurações" do
    before { sign_in admin }

    it "palavras-chave e termos que excluem são editáveis, uma por linha" do
      patch admin_settings_path, params: { aba: "radar", settings: { tender_keywords: "software\r\nportal\r\n\r\nsoftware", tender_exclusion_terms: "Portal de Compras Públicas", tender_deadline_days: "45" } }

      expect(Setting[:tender_keywords]).to eq(%w[software portal])
      expect(Setting[:tender_exclusion_terms]).to eq([ "Portal de Compras Públicas" ])
      expect(Setting[:tender_deadline_days]).to eq(45)
      get admin_settings_path(aba: "radar")
      expect(response.body).to include("Palavras-chave", "Termos que excluem", "software\nportal")
    end

    it "não aceita a lista de palavras-chave vazia" do
      patch admin_settings_path, params: { aba: "radar", settings: { tender_keywords: " \r\n" } }
      expect(flash[:alert]).to include("ao menos uma palavra-chave")
      expect(Setting[:tender_keywords]).to include("software")
    end
  end
end
