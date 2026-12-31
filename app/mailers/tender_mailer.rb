# Aviso do Radar de licitações por e-mail (TenderAlerts): o resumo da rodada, com até 5 dispensas
# novas com nota alta, e o alerta de rodada incompleta ou com falha.
class TenderMailer < ApplicationMailer
  helper :tenders, :application

  def summary(recipients)
    @run = params[:run]
    @tenders = Tender.where(id: params[:tender_ids]).by_score.to_a
    @total = params[:total].to_i
    @min_score = params[:min_score].to_i
    @url = tenders_url

    mail(to: recipients, subject: "[#{Setting[:company_name]}] #{subject_line}")
  end

  private

  def subject_line
    parts = []
    parts << "#{@total} #{@total == 1 ? 'dispensa nova' : 'dispensas novas'} com nota #{@min_score}+" if @total.positive?
    parts << "a busca de #{I18n.l(@run.started_at, format: '%d/%m')} #{@run.status_failed? ? 'falhou' : 'ficou incompleta'}" if @run.problem?
    "Radar de licitações: #{parts.join(' · ')}"
  end
end
