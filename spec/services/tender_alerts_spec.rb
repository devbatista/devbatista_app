require "rails_helper"

RSpec.describe TenderAlerts do
  include ActionMailer::TestHelper

  let(:now) { Time.zone.parse("2027-01-04 07:10") }
  let(:run) { create(:tender_run, status: "complete", started_at: now - 30.minutes, finished_at: now) }

  def high(score, **attrs)
    create(:tender, { score: score, ai_status: "scored", proposals_close_at: now + 10.days }.merge(attrs))
  end

  def alert(target = run) = described_class.new(target, now: now).deliver

  before { Setting[:tender_alert_emails] = [ "rafael@exemplo.com" ] }

  it "avisa por e-mail uma vez, com até 5 pela nota e o total, e marca as dispensas como avisadas" do
    tenders = [ 61, 95, 70, 88, 64, 77 ].map { |score| high(score) }
    high(59)
    high(90, proposals_close_at: now - 1.hour)
    high(80, status: "discarded", user_discard_reason: "Fora do perfil")
    high(85, screening: "discarded", discard_reason: "ai_discard")

    expect { alert }.to have_enqueued_mail(TenderMailer, :summary)
      .with(params: { run: run, tender_ids: tenders.sort_by { -_1.score }.first(5).map(&:id), total: 6, min_score: 60 }, args: [ [ "rafael@exemplo.com" ] ])

    expect(Tender.where.not(alerted_at: nil)).to match_array(tenders)
    expect(run.reload).to have_attributes(alerted_at: now)
    expect(run.alert_report).to include("dispensas" => 6, "email" => { "enviado" => true, "para" => "rafael@exemplo.com" },
                                        "whatsapp" => { "enviado" => false, "motivo" => "sem WhatsApp configurado" })
  end

  it "avisa uma vez por rodada" do
    high(80)
    alert
    expect { alert }.not_to have_enqueued_mail(TenderMailer, :summary)
  end

  it "nunca avisa a mesma dispensa duas vezes" do
    high(80)
    alert
    second = create(:tender_run, status: "complete", started_at: now + 1.day, finished_at: now + 1.day)
    expect { alert(second) }.not_to have_enqueued_mail(TenderMailer, :summary)
    expect(second.reload.alert_report).to eq("silencio" => true)
  end

  it "sem nada novo com nota alta e rodada completa: silêncio" do
    high(40)
    expect { alert }.not_to have_enqueued_mail
    expect(run.reload).to have_attributes(alerted_at: now, alert_report: { "silencio" => true })
  end

  it "avisa a rodada incompleta ou com falha, mesmo sem dispensa nova" do
    incomplete = create(:tender_run, status: "incomplete", total_pages: 18, failed_pages: [ 3, 9 ], started_at: now - 1.hour, finished_at: now)
    expect { alert(incomplete) }.to have_enqueued_mail(TenderMailer, :summary)

    failed = create(:tender_run, status: "failed", error_message: "O PNCP não respondeu a 1ª página: HTTP 500", started_at: now - 2.hours, finished_at: now)
    expect { alert(failed) }.to have_enqueued_mail(TenderMailer, :summary)
  end

  it "rodada ainda em andamento não avisa" do
    running = create(:tender_run, status: "running", finished_at: nil)
    high(90)
    expect { alert(running) }.not_to have_enqueued_mail
    expect(running.reload.alerted_at).to be_nil
  end

  it "sem nenhum canal, não marca as dispensas: entram no próximo aviso" do
    Setting[:tender_alert_emails] = []
    tender = high(90)
    alert
    expect(tender.reload.alerted_at).to be_nil
    expect(run.reload.alert_report).to include("email" => { "enviado" => false, "motivo" => "sem e-mail configurado" })
  end

  it "e-mail desligado em Configurações não envia" do
    Setting[:email_enabled] = false
    high(90)
    expect { alert }.not_to have_enqueued_mail
    expect(run.reload.alert_report["email"]).to eq("enviado" => false, "motivo" => "e-mail desligado em Configurações")
  end

  describe "WhatsApp" do
    let!(:account) { create(:whatsapp_account) }

    before { Setting[:tender_alert_whatsapp] = "11987654321" }

    it "sem template aprovado, o e-mail segue sozinho e a rodada registra o motivo" do
      create(:whatsapp_template, account: account, name: "radar_licitacoes_resumo", status: "pending")
      tender = high(90)

      expect { alert }.to have_enqueued_mail(TenderMailer, :summary)
      expect(run.reload.alert_report["whatsapp"]).to eq("enviado" => false, "motivo" => "template radar_licitacoes_resumo não aprovado na Meta")
      expect(tender.reload.alerted_at).to eq(now)
      expect(WhatsappMessage.count).to eq(0)
    end

    it "com o template aprovado, envia pelo número conectado, com as variáveis nomeadas" do
      create(:whatsapp_template, account: account, name: "radar_licitacoes_resumo",
                                 components: [ { "type" => "BODY", "text" => "Radar de licitações: a busca de {{data}} encontrou {{quantidade}} dispensa(s) nova(s) com nota {{nota_minima}} ou mais. A de maior nota é {{maior}}, com {{pontos}} pontos. Veja a lista no Admin." } ])
      # (o editor do Admin cria com variáveis posicionais; nomeadas também funcionam, para template criado na Meta)
      high(70)
      high(92, subject: "Sistema web\nde protocolo", agency_name: "MUNICIPIO DE EXEMPLO")

      expect { alert }.to have_enqueued_job(WhatsappSendJob)

      message = WhatsappMessage.sole
      expect(message).to have_attributes(kind: "template", template_name: "radar_licitacoes_resumo", direction: "outbound", origin: "admin", user: nil)
      expect(message.conversation).to have_attributes(account: account, wa_id: "5511987654321")
      expect(message.template_params["body"]).to eq([ "04/01/2027", "2", "60", "Sistema web de protocolo (MUNICIPIO DE EXEMPLO, Exemplo/MG)", "92" ])
      expect(run.reload.alert_report["whatsapp"]).to eq("enviado" => true, "para" => "(11) 98765-4321")
    end

    it "rodada incompleta manda o template de falha, com variáveis posicionais" do
      create(:whatsapp_template, account: account, name: "radar_licitacoes_falha",
                                 components: [ { "type" => "BODY", "text" => "Radar de licitações: a busca de {{1}} terminou {{2}}. Motivo: {{3}} Confira o detalhe no Admin." } ])
      incomplete = create(:tender_run, status: "incomplete", total_pages: 18, failed_pages: [ 3, 9 ], started_at: now - 1.hour, finished_at: now)

      alert(incomplete)

      expect(WhatsappMessage.sole.template_params["body"]).to eq([ "04/01/2027", "incompleta", "2 de 18 páginas do PNCP não responderam, mesmo depois de repetir." ])
    end

    it "rodada com falha manda o motivo terminado em ponto" do
      create(:whatsapp_template, account: account, name: "radar_licitacoes_falha",
                                 components: [ { "type" => "BODY", "text" => "Radar de licitações: a busca de {{1}} terminou {{2}}. Motivo: {{3}} Confira o detalhe no Admin." } ])
      failed = create(:tender_run, status: "failed", error_message: "O PNCP não respondeu a 1ª página: HTTP 500", started_at: now - 1.hour, finished_at: now)

      alert(failed)

      expect(WhatsappMessage.sole.template_params["body"]).to eq([ "04/01/2027", "com falha", "O PNCP não respondeu a 1ª página: HTTP 500." ])
    end

    it "sem número conectado, registra o motivo" do
      account.update!(status: "disconnected")
      high(90)
      alert
      expect(run.reload.alert_report["whatsapp"]).to eq("enviado" => false, "motivo" => "nenhum número do WhatsApp conectado")
    end
  end
end
