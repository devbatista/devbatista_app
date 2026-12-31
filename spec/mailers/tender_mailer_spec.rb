require "rails_helper"

RSpec.describe TenderMailer do
  let(:run) { create(:tender_run, status: "incomplete", total_pages: 18, failed_pages: [ 4, 11 ], started_at: Time.zone.parse("2027-01-04 06:40")) }

  it "resumo com nota, objeto, órgão, valor, prazo e link, o total e o alerta da rodada incompleta" do
    tender = create(:tender, subject: "Sistema web de protocolo", agency_name: "MUNICIPIO DE EXEMPLO", score: 88, ai_status: "scored",
                             estimated_value_cents: nil, proposals_close_at: 9.days.from_now.change(hour: 10, min: 0))

    mail = described_class.with(run: run, tender_ids: [ tender.id ], total: 3, min_score: 60).summary([ "rafael@exemplo.com" ])

    expect(mail.to).to eq([ "rafael@exemplo.com" ])
    expect(mail.subject).to eq("[DevBatista] Radar de licitações: 3 dispensas novas com nota 60+ · a busca de 04/01 ficou incompleta")
    html = mail.html_part.body.to_s
    expect(html).to include("88 de 100", "Sistema web de protocolo", "MUNICIPIO DE EXEMPLO · Exemplo/MG", "Não informado", "faltam 9 dias",
                            "http://example.com/tenders/#{tender.id}", "E mais 2 na lista do radar", "Busca incompleta", "4 e 11",
                            "só se confirmam no edital")
    expect(html).not_to include("R$ 0")
    expect(mail.text_part.body.to_s).to include("Nota 88 · Sistema web de protocolo", "http://example.com/tenders")
  end

  it "rodada com falha e nada novo" do
    failed = create(:tender_run, status: "failed", error_message: "O PNCP não respondeu a 1ª página: HTTP 500", started_at: Time.zone.parse("2027-01-04 06:40"))
    mail = described_class.with(run: failed, tender_ids: [], total: 0, min_score: 60).summary([ "rafael@exemplo.com" ])
    expect(mail.subject).to eq("[DevBatista] Radar de licitações: a busca de 04/01 falhou")
    expect(mail.html_part.body.to_s).to include("A busca falhou", "HTTP 500")
  end
end
