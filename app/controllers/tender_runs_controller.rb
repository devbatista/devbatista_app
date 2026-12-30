# "Buscar agora" do Radar de licitações: enfileira uma rodada fora do horário agendado.
# Com uma rodada em andamento, não enfileira outra (o TenderRadar também recusa a segunda).
class TenderRunsController < ApplicationController
  def create
    authorize TenderRun
    if (running = TenderRun.current)
      redirect_to tenders_path, alert: "Já há uma busca em andamento, desde #{l(running.started_at, format: '%H:%M')}."
    else
      TenderRadarJob.perform_later("manual", current_user.id)
      redirect_to tenders_path, notice: "Busca iniciada. Ela leva alguns minutos, porque o PNCP é lido página por página; recarregue a página para ver o resultado."
    end
  end
end
