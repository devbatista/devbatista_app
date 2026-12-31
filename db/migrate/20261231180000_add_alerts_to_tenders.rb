# Radar de licitações, PR 4 (docs/specs/radar-licitacoes): avisos por e-mail e WhatsApp.
# - tenders.alerted_at: a dispensa já entrou num aviso; nunca é avisada de novo.
# - tender_runs.alerted_at e alert_report: o aviso da rodada (uma vez por rodada) e o que aconteceu
#   em cada canal, para a tela.
class AddAlertsToTenders < ActiveRecord::Migration[8.1]
  def change
    add_column :tenders, :alerted_at, :datetime
    add_index :tenders, :alerted_at
    add_column :tender_runs, :alerted_at, :datetime
    add_column :tender_runs, :alert_report, :jsonb, null: false, default: {}
  end
end
