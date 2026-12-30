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

  # A tela do radar (TenderRadarStreamsChannel) se recarrega a cada página lida e no fim da rodada.
  after_commit :broadcast_refresh

  scope :recent, -> { order(started_at: :desc) }
  scope :finished, -> { where.not(status: "running") }

  def self.current
    status_running.recent.first
  end

  # Cria a rodada em andamento, ou devolve nil se já há outra. O "Buscar agora" reserva no clique,
  # para a tela já voltar com a busca em andamento e o clique duplo não enfileirar duas.
  def self.reserve!(trigger:, user: nil, now: Time.current)
    expire_stale!(now)
    create!(status: "running", trigger: trigger, user: user, started_at: now, deadline_until: now.to_date + Setting[:tender_deadline_days].to_i)
  rescue ActiveRecord::RecordNotUnique
    nil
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

  private

  def broadcast_refresh
    Turbo::StreamsChannel.broadcast_refresh_later_to(:tender_radar)
  end
end
