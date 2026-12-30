# Uma rodada do Radar de licitações (docs/specs/radar-licitacoes): a busca diária ou o "Buscar agora".
# Só há uma em andamento por vez (índice único parcial). Se uma página falhar de vez, a rodada segue e
# termina Incompleta, com as páginas que faltaram; se não ler nem a primeira, Falhou.
class TenderRun < ApplicationRecord
  include LabeledEnums

  # Rodada sem fim registrado depois disso (processo morto no deploy, por exemplo) vira Falhou.
  STALE_AFTER = 2.hours

  labeled_enum :status, { running: "Em andamento", complete: "Completa", incomplete: "Incompleta", failed: "Falhou" }, prefix: :status
  labeled_enum :trigger, { schedule: "Agendada", manual: "Buscar agora" }, prefix: :trigger

  belongs_to :user, optional: true

  scope :recent, -> { order(started_at: :desc) }
  scope :finished, -> { where.not(status: "running") }

  def self.current
    status_running.recent.first
  end

  def self.expire_stale!(now = Time.current)
    status_running.where(started_at: ...(now - STALE_AFTER)).find_each do |run|
      run.update!(status: "failed", finished_at: now, error_message: "Interrompida sem terminar (o processo parou no meio da rodada).")
    end
  end

  def problem?
    status_incomplete? || status_failed?
  end

  def duration_seconds
    finished_at && (finished_at - started_at).round
  end
end
