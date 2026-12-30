# Radar de licitações (docs/specs/radar-licitacoes): a rodada agendada (sidekiq-cron, dias úteis às
# 06:40, config/schedule.yml) e o "Buscar agora". A agendada não roda em feriado nacional.
# Sem retry do Sidekiq: o TenderRadar já repete cada página e registra a rodada como Incompleta ou
# Falhou; repetir o job inteiro duplicaria a espera e as chamadas ao PNCP.
class TenderRadarJob < ApplicationJob
  queue_as :default
  sidekiq_options retry: false

  # run_id: a rodada reservada no clique do "Buscar agora" (TenderRun.reserve!).
  def perform(trigger = "schedule", user_id = nil, run_id = nil)
    return if trigger == "schedule" && !BusinessCalendar.business_day?(Date.current)

    run = run_id && TenderRun.find_by(id: run_id)
    return if run_id && !run

    TenderRadar.new(trigger: trigger, user: user_id && User.find_by(id: user_id), run: run).run
  end
end
