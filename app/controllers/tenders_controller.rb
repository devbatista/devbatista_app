# Radar de licitações (docs/specs/radar-licitacoes): a lista de validação, as descartadas pelo filtro
# (para conferir se ele está errando) e o detalhe. O radar nunca cria oportunidade sozinho.
class TendersController < ApplicationController
  before_action :set_runs, only: %i[index discarded]

  def index
    authorize Tender
    scope = policy_scope(Tender).to_validate
    @counts = scope.group(:status).count
    scope = scope.where(status: params[:status]) if Tender.statuses.key?(params[:status])
    @without_score = scope.without_score.count
    scope = scope.without_score if params[:nota] == "sem"
    @tenders, @pager = paginate(scope.by_score)
  end

  def discarded
    authorize Tender, :index?
    scope = policy_scope(Tender).filter_discarded
    @counts = scope.group(:discard_reason).count
    scope = scope.where(discard_reason: params[:motivo]) if Tender::DISCARD_REASONS.key?(params[:motivo])
    @tenders, @pager = paginate(scope.order(last_seen_at: :desc, proposals_close_at: :asc))
  end

  def show
    @tender = authorize policy_scope(Tender).find(params[:id])
  end

  private

  def set_runs
    @current_run = TenderRun.current
    @last_run = TenderRun.finished.recent.first
  end
end
