# "Buscar agora" do Radar de licitações: reserva a rodada no clique (a tela já volta com a busca em
# andamento) e enfileira o job. Com uma rodada em andamento, não reserva outra.
class TenderRunsController < ApplicationController
  def create
    authorize TenderRun
    run = TenderRun.reserve!(trigger: "manual", user: current_user)
    unless run
      running = TenderRun.current
      return redirect_to tenders_path, alert: "Já há uma busca em andamento#{", desde #{l(running.started_at, format: '%H:%M')}" if running}."
    end

    enqueue(run)
  end

  private

  def enqueue(run)
    TenderRadarJob.perform_later("manual", current_user.id, run.id)
    redirect_to tenders_path, notice: "Busca iniciada. A tela se atualiza sozinha a cada página lida no PNCP."
  rescue StandardError => e
    run.update!(status: "failed", finished_at: Time.current, error_message: "Não foi possível enfileirar a busca (#{e.class}). Confira o Redis e o Sidekiq.")
    redirect_to tenders_path, alert: "Não foi possível iniciar a busca. Confira se o Sidekiq e o Redis estão no ar."
  end
end
