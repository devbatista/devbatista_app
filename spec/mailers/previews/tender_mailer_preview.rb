# Pré-visualização em /rails/mailers (desenvolvimento): o aviso do Radar de licitações com as
# dispensas com nota do banco local. Sem nenhuma com nota, aparece só o alerta da rodada.
class TenderMailerPreview < ActionMailer::Preview
  def summary
    run = TenderRun.new(status: "complete", started_at: Time.current.change(hour: 6, min: 40))
    tenders = Tender.where.not(score: nil).by_score.limit(5)
    TenderMailer.with(run: run, tender_ids: tenders.ids, total: tenders.size + 2, min_score: Setting[:tender_min_score].to_i).summary([ "voce@exemplo.com" ])
  end

  def incomplete
    run = TenderRun.new(status: "incomplete", total_pages: 18, failed_pages: [ 4, 11 ], started_at: Time.current.change(hour: 6, min: 40))
    tenders = Tender.where.not(score: nil).by_score.limit(2)
    TenderMailer.with(run: run, tender_ids: tenders.ids, total: tenders.size, min_score: Setting[:tender_min_score].to_i).summary([ "voce@exemplo.com" ])
  end

  def failed
    run = TenderRun.new(status: "failed", error_message: "O PNCP não respondeu a 1ª página: HTTP 500", started_at: Time.current.change(hour: 6, min: 40))
    TenderMailer.with(run: run, tender_ids: [], total: 0, min_score: Setting[:tender_min_score].to_i).summary([ "voce@exemplo.com" ])
  end
end
