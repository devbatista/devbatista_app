# Radar de licitações (docs/specs/radar-licitacoes): a rodada agendada (sidekiq-cron, dias úteis às
# 06:40, config/schedule.yml) e o "Buscar agora". A agendada não roda em feriado nacional.
# Sem retry do Sidekiq: o TenderRadar já repete cada página e registra a rodada como Incompleta ou
# Falhou; repetir o job inteiro duplicaria a espera e as chamadas ao PNCP.
class TenderRadarJob < ApplicationJob
  queue_as :default
  sidekiq_options retry: false

  def perform(trigger = "schedule", user_id = nil)
    return if trigger == "schedule" && !BusinessCalendar.business_day?(Date.current)

    TenderRadar.new(trigger: trigger, user: user_id && User.find_by(id: user_id)).run
  end
end
