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

  describe "nota por IA na lista e no detalhe" do
    before { sign_in admin }

    it "ordena pela nota; sem nota aparece no fim, com o motivo, e tem filtro próprio" do
      create(:tender, subject: "Nota média", score: 62, ai_status: "scored", ai_justification: "Combina em parte.")
      create(:tender, subject: "Nota alta", score: 91, ai_status: "scored", ai_justification: "Sistema sob medida e recorrente.")
      create(:tender, subject: "Ainda sem nota", ai_status: "failed", ai_error: "Resposta inválida da IA: JSON malformado")

      get tenders_path
      body = response.body
      expect(body.index("Nota alta")).to be < body.index("Nota média")
      expect(body.index("Nota média")).to be < body.index("Ainda sem nota")
      expect(body).to include("91", "Sistema sob medida e recorrente.", "Sem nota", "Resposta inválida da IA")

      get tenders_path(nota: "sem")
      expect(response.body).to include("Ainda sem nota")
      expect(response.body).not_to include("Nota alta")
    end

    it "detalhe mostra as notas parciais, a justificativa, o ponto de atenção e o descarte sugerido" do
      tender = create(:tender, ai_status: "scored", score: 55, score_adherence: 5, score_recurrence: 15, score_feasibility: 16, score_deadline: 12,
                               score_value: 7, ai_justification: "Licença de software pronto.", ai_attention: "Não é desenvolvimento.",
                               ai_discard: true, ai_discard_reason: "licenca_terceiros", ai_model: "claude-haiku-5-5", ai_cost_usd: BigDecimal("0.00027"),
                               ai_scored_at: Time.current, screening: "discarded", discard_reason: "ai_discard", discard_detail: "Licença de software de terceiros")

      get tender_path(tender)
      expect(response.body).to include("Nota da IA", "5 de 35", "15 de 20", "16 de 20", "12 de 15", "7 de 10", "Licença de software pronto.",
                                       "Não é desenvolvimento.", "A IA sugeriu descartar", "Licença de software de terceiros", "claude-haiku-5-5",
                                       "US$ 0,0003", "O total é somado pelo Admin")
    end

    it "sem nota no detalhe, com o motivo" do
      tender = create(:tender, ai_status: "limit", ai_error: "Limite diário de 100 chamadas atingido")
      get tender_path(tender)
      expect(response.body).to include("Limite diário da IA", "Limite diário de 100 chamadas atingido", "A IA avalia na próxima rodada")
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

    it "mostra o que aconteceu com o aviso da rodada" do
      create(:tender_run, alerted_at: Time.current, alert_report: { "dispensas" => 2, "email" => { "enviado" => true, "para" => "rafael@exemplo.com" },
                                                                   "whatsapp" => { "enviado" => false, "motivo" => "template radar_licitacoes_resumo não aprovado na Meta" } })
      get tenders_path
      expect(response.body).to include("Aviso:", "2 dispensas no aviso", "e-mail para rafael@exemplo.com", "WhatsApp: template radar_licitacoes_resumo não aprovado na Meta")
    end

    it "mostra os números da IA e avisa quando ela falhou ou não está configurada" do
      create(:tender_run, ai_count: 26, ai_failed_count: 2, high_score_count: 7, ai_cost_usd: BigDecimal("0.4211"))
      get tenders_path
      expect(response.body).to include("Avaliadas pela IA", "26 (2 com falha)", "Nota 60 ou mais", "7", "US$ 0,42",
                                       "A IA falhou em 2 dispensas", "IA não configurada")

      configure_ai
      get tenders_path
      expect(response.body).not_to include("IA não configurada")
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

  describe "validação" do
    before { sign_in admin }

    let(:tender) { create(:tender, agency_cnpj: CnpjHelper.generate(55_667_788)) }

    it "marca disputaria, exige atestado e a anotação; a nova passa a Em análise" do
      patch tender_path(tender), params: { tender: { would_bid: "1", requires_certificate: "unknown", notes: "  Ver item 5 do edital  " } }

      expect(tender.reload).to have_attributes(status: "analyzing", would_bid: true, requires_certificate: "unknown", notes: "Ver item 5 do edital", analyzed_at: be_present)
      follow_redirect!
      expect(response.body).to include("Análise salva", "Ver item 5 do edital", "Em análise")

      patch tender_path(tender), params: { tender: { would_bid: "0", requires_certificate: "yes" } }
      expect(tender.reload).to have_attributes(would_bid: false, requires_certificate: "yes")
    end

    it "descartar exige motivo; reabrir volta para Em análise" do
      patch discard_tender_path(tender), params: { motivo: " " }
      expect(flash[:alert]).to include("motivo")
      expect(tender.reload.status).to eq("new")

      patch discard_tender_path(tender), params: { motivo: "Exige atestado" }
      expect(tender.reload).to have_attributes(status: "discarded", user_discard_reason: "Exige atestado")
      get tender_path(tender)
      expect(response.body).to include("Descartada por você:", "Exige atestado", "Reabrir")
      expect(response.body).not_to include("Virar oportunidade")

      patch reopen_tender_path(tender)
      expect(tender.reload).to have_attributes(status: "analyzing", user_discard_reason: nil)
    end

    it "Virar oportunidade com confirmação; clique duplo não duplica; as duas ficam ligadas" do
      get tender_path(tender)
      expect(response.body).to include("Virar oportunidade", "data-turbo-confirm=\"Criar a oportunidade no Comercial")

      2.times { post opportunity_tender_path(tender) }

      expect(Opportunity.count).to eq(1)
      opportunity = Opportunity.sole
      expect(tender.reload).to have_attributes(status: "converted", opportunity: opportunity)
      expect(flash[:notice]).to include("já tinha virado oportunidade")

      get tender_path(tender)
      expect(response.body).to include("Virou oportunidade", "Ver oportunidade", edit_opportunity_path(opportunity))
      expect(response.body).not_to include(%(action="#{opportunity_tender_path(tender)}"))

      get edit_opportunity_path(opportunity)
      expect(response.body).to include("Radar de licitações", tender_path(tender))
    end

    it "a primeira conversão avisa que o órgão virou empresa Prospect" do
      post opportunity_tender_path(tender)
      expect(flash[:notice]).to include("Oportunidade criada no Comercial com o órgão cadastrado como empresa Prospect")
    end

    it "quem só lê o radar não analisa nem converte; sem acesso ao Comercial não converte" do
      sign_in create(:user, role: create(:role, permissions: { "licitacoes" => "read" }))
      patch tender_path(tender), params: { tender: { would_bid: "1" } }
      expect(response).to have_http_status(:forbidden)
      post opportunity_tender_path(tender)
      expect(response).to have_http_status(:forbidden)

      sign_in create(:user, role: create(:role, permissions: { "licitacoes" => "edit" }))
      post opportunity_tender_path(tender)
      expect(response).to have_http_status(:forbidden)
      expect(Opportunity.count).to eq(0)

      get tender_path(tender)
      expect(response.body).not_to include("Virar oportunidade")
    end

    it "sem permissão de cadastrar empresa, avisa que o órgão precisa existir" do
      sign_in create(:user, role: create(:role, permissions: { "licitacoes" => "edit", "comercial" => "edit", "clientes" => "read" }))
      post opportunity_tender_path(tender)
      expect(flash[:alert]).to include("seu perfil não cadastra empresas")
      expect(Opportunity.count).to eq(0)
    end
  end

  describe "filtros da lista" do
    before { sign_in admin }

    it "nota mínima padrão 60, sem esconder quem está sem nota" do
      create(:tender, subject: "Nota 85", score: 85, ai_status: "scored")
      create(:tender, subject: "Nota 45", score: 45, ai_status: "scored")
      create(:tender, subject: "Sem nota ainda", ai_status: "pending")

      get tenders_path
      expect(response.body).to include("Nota 85", "Sem nota ainda", "Nota 60 ou mais, e as que estão sem nota")
      expect(response.body).not_to include("Nota 45")

      get tenders_path(nota_minima: "40")
      expect(response.body).to include("Nota 85", "Nota 45", "Sem nota ainda")
    end

    it "por UF e por prazo" do
      create(:tender, subject: "Em Minas", state: "MG", proposals_close_at: 2.days.from_now)
      create(:tender, subject: "Na Bahia", state: "BA", proposals_close_at: 20.days.from_now)
      create(:tender, subject: "Já encerrou", state: "SP", proposals_close_at: 2.hours.ago)

      get tenders_path(uf: "BA", nota_minima: "0")
      expect(response.body).to include("Na Bahia")
      expect(response.body).not_to include("Em Minas")

      get tenders_path(prazo: "7", nota_minima: "0")
      expect(response.body).to include("Em Minas")
      expect(response.body).not_to include("Na Bahia", "Já encerrou")

      get tenders_path(prazo: "encerrado", nota_minima: "0")
      expect(response.body).to include("Já encerrou")
      expect(response.body).not_to include("Em Minas")
    end
  end

  describe "painel do teste" do
    before { sign_in admin }

    it "mostra os números do período, sem concluir" do
      travel_to(Time.zone.parse("2027-01-20 12:00")) do
        create(:tender_run, started_at: Time.zone.parse("2027-01-18 06:40"), finished_at: Time.zone.parse("2027-01-18 06:50"), fetched_count: 877)
        create(:tender_run, started_at: Time.zone.parse("2027-01-19 06:40"), finished_at: Time.zone.parse("2027-01-19 06:50"), fetched_count: 870, status: "incomplete")
        create(:tender_run, started_at: Time.zone.parse("2026-12-01 06:40"), finished_at: Time.zone.parse("2026-12-01 06:50"), fetched_count: 999)
        within = { created_at: Time.zone.parse("2027-01-18 06:45") }
        create(:tender, within.merge(score: 80, ai_status: "scored", would_bid: true, requires_certificate: "no"))
        create(:tender, within.merge(score: 75, ai_status: "scored", would_bid: true, requires_certificate: "unknown"))
        create(:tender, within.merge(score: 30, ai_status: "scored", would_bid: false))
        create(:tender, within.merge(screening: "discarded", discard_reason: "excluded_term", matched_keywords: []))
        create(:tender, created_at: Time.zone.parse("2026-12-01 06:45"), score: 90, ai_status: "scored", would_bid: true, requires_certificate: "no")

        get panel_tenders_path(periodo: "7d")

        body = response.body
        expect(body).to include("Painel do teste", "14/01/2027 a 20/01/2027", "2 rodadas", "1 incompleta(s) ou com falha")
        numbers = body[/aria-label="Números do teste".*?<\/section>/m].scan(%r{<dt>(.*?)</dt><dd class="mono">(\d+)</dd>}).to_h
        expect(numbers).to eq("Total lido" => "1747", "Passaram nas palavras-chave" => "3", "Nota 60 ou mais" => "2",
                              "Marquei \"disputaria\"" => "2", "Disputaria e não exige atestado" => "1")
        expect(body).not_to match(/aprovad|reprovad|atingiu|critério/i)

        get panel_tenders_path
        expect(response.body).to include("01/12/2026 a 20/01/2027")
        get panel_tenders_path(de: "2026-12-01", ate: "2026-12-01")
        expect(response.body[/aria-label="Números do teste".*?<\/section>/m]).to include(%(<dt>Disputaria e não exige atestado</dt><dd class="mono">1</dd>))
      end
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

  describe "inteligência artificial em Configurações" do
    before { sign_in admin }

    it "o padrão é o Claude Haiku 5.5, com o preço dele" do
      expect(AiSetting.current).to have_attributes(model: "claude-haiku-5-5", input_usd_per_mtok: BigDecimal("0.1"), output_usd_per_mtok: BigDecimal("0.5"))
      get admin_settings_path(aba: "ia")
      expect(response.body).to include(%(value="claude-haiku-5-5"), %(value="0,1"), %(value="0,5"))
    end

    it "salva modelo, preços e a chave criptografada; a chave nunca volta para a tela" do
      patch admin_ai_setting_path, params: { ai_setting: { model: " claude-sonnet-5-5 ", api_key: " sk-ant-api03-segredo-a1b2 ", input_usd_per_mtok: "2", output_usd_per_mtok: "10,5" } }

      setting = AiSetting.current
      expect(setting).to have_attributes(model: "claude-sonnet-5-5", api_key: "sk-ant-api03-segredo-a1b2", api_key_hint: "…a1b2",
                                         input_usd_per_mtok: BigDecimal("2"), output_usd_per_mtok: BigDecimal("10.5"))
      raw = ActiveRecord::Base.connection.select_value("SELECT api_key FROM ai_settings")
      expect(raw).not_to include("segredo")

      get admin_settings_path(aba: "ia")
      expect(response.body).to include("Inteligência artificial", "Configurada", "Termina em …a1b2", "claude-sonnet-5-5", %(value="10,5"))
      expect(response.body).not_to include("segredo")
      logs = AuditLog.where(auditable: setting).map { |log| log.attributes.to_json }.join
      expect(logs).to include("…a1b2")
      expect(logs).not_to include("segredo")
    end

    it "chave em branco mantém a atual; apagar desliga a IA" do
      configure_ai(api_key: "sk-ant-original-9999")
      patch admin_ai_setting_path, params: { ai_setting: { model: "claude-haiku-5-5", api_key: "" } }
      expect(AiSetting.current.api_key).to eq("sk-ant-original-9999")

      delete api_key_admin_ai_setting_path
      expect(AiSetting.current).to have_attributes(api_key: nil, api_key_hint: nil, configured?: false)
    end

    it "modelo inválido não salva" do
      patch admin_ai_setting_path, params: { ai_setting: { model: "Opus 5.5!" } }
      expect(flash[:alert]).to include("ID do modelo")
    end

    it "limite diário e nota mínima ficam na aba do radar" do
      patch admin_settings_path, params: { aba: "radar", settings: { tender_ai_daily_limit: "40", tender_min_score: "70" } }
      expect([ Setting[:tender_ai_daily_limit], Setting[:tender_min_score] ]).to eq([ 40, 70 ])
    end

    it "só quem tem nível total em Administração troca a chave" do
      sign_in create(:user, role: create(:role, permissions: { "administracao" => "edit" }))
      patch admin_ai_setting_path, params: { ai_setting: { api_key: "sk-ant-intruso" } }
      expect(response).to have_http_status(:forbidden)
      expect(AiSetting.current.api_key).to be_nil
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

    it "destinatários dos avisos: e-mails e WhatsApp" do
      patch admin_settings_path, params: { aba: "radar", settings: { tender_alert_emails: "Rafael@Exemplo.com\r\noutro@exemplo.com, rafael@exemplo.com", tender_alert_whatsapp: "+55 (11) 98765-4321" } }
      expect(Setting[:tender_alert_emails]).to eq(%w[rafael@exemplo.com outro@exemplo.com])
      expect(Setting[:tender_alert_whatsapp]).to eq("11987654321")

      patch admin_settings_path, params: { aba: "radar", settings: { tender_alert_emails: "não-é-email" } }
      expect(flash[:alert]).to include("e-mail inválido nos avisos")
    end

    it "não aceita a lista de palavras-chave vazia" do
      patch admin_settings_path, params: { aba: "radar", settings: { tender_keywords: " \r\n" } }
      expect(flash[:alert]).to include("ao menos uma palavra-chave")
      expect(Setting[:tender_keywords]).to include("software")
    end
  end
end
