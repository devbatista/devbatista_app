# Radar de licitações (docs/specs/radar-licitacoes): a lista de validação, as descartadas pelo filtro
# (para conferir se ele está errando), o detalhe com a análise e o painel do teste. O radar nunca cria
# oportunidade sozinho: só o "Virar oportunidade", com confirmação.
class TendersController < ApplicationController
  DEADLINE_FILTERS = { "3" => "Encerra em até 3 dias", "7" => "Encerra em até 7 dias", "15" => "Encerra em até 15 dias",
                       "30" => "Encerra em até 30 dias", "encerrado" => "Prazo encerrado" }.freeze
  SCORE_FILTERS = { "0" => "Qualquer nota", "40" => "Nota 40 ou mais", "60" => "Nota 60 ou mais", "70" => "Nota 70 ou mais", "80" => "Nota 80 ou mais" }.freeze
  PANEL_PERIODS = { "7d" => "Últimos 7 dias", "30d" => "Últimos 30 dias", "mes" => "Este mês", "tudo" => "Desde a 1ª rodada" }.freeze

  before_action :set_runs, only: %i[index discarded panel]
  before_action :set_tender, only: %i[show update discard reopen convert]

  # Filtros: status, UF, nota mínima (padrão: a de Configurações, 60), prazo e "sem nota". A nota
  # mínima nunca esconde quem está sem nota: elas continuam na lista, no fim.
  def index
    authorize Tender
    scope = policy_scope(Tender).to_validate
    @counts = scope.group(:status).count
    @states = scope.where.not(state: nil).distinct.order(:state).pluck(:state)
    scope = scope.where(status: params[:status]) if Tender.statuses.key?(params[:status])
    scope = scope.where(state: params[:uf]) if params[:uf].present?
    scope = deadline_filter(scope)
    @without_score = scope.without_score.count
    @min_score = (params[:nota_minima].presence || Setting[:tender_min_score]).to_i.clamp(0, 100)
    scope = params[:nota] == "sem" ? scope.without_score : scope.where(score: @min_score..).or(scope.without_score)
    @tenders, @pager = paginate(scope.by_score)
  end

  def discarded
    authorize Tender
    scope = policy_scope(Tender).filter_discarded
    @counts = scope.group(:discard_reason).count
    scope = scope.where(discard_reason: params[:motivo]) if Tender::DISCARD_REASONS.key?(params[:motivo])
    @tenders, @pager = paginate(scope.order(last_seen_at: :desc, proposals_close_at: :asc))
  end

  def panel
    authorize Tender
    @period = if custom_period? then "custom"
    elsif PANEL_PERIODS.key?(params[:periodo]) then params[:periodo]
    else "tudo"
    end
    @dates = panel_dates
    @numbers = TenderTestPanel.new(@dates).numbers
  end

  def show; end

  def update
    @tender.record_analysis!(analysis_params)
    redirect_to @tender, notice: "Análise salva."
  rescue ActiveRecord::RecordInvalid
    redirect_to @tender, alert: @tender.errors.full_messages.to_sentence
  end

  def discard
    if @tender.discard!(params[:motivo])
      redirect_to @tender, notice: "Dispensa descartada."
    else
      redirect_to @tender, alert: @tender.status_converted? ? "Esta dispensa já virou oportunidade." : "Informe o motivo do descarte."
    end
  end

  def reopen
    @tender.reopen!
    redirect_to @tender, notice: "Dispensa reaberta, em análise."
  end

  def convert
    authorize Opportunity, :create?
    result = TenderConversion.new(@tender, user: current_user, create_company: policy(Company).create?).call
    if result.success?
      notice = result.created ? "Oportunidade criada no Comercial#{' com o órgão cadastrado como empresa Prospect' if result.company.previously_new_record?}." : "Esta dispensa já tinha virado oportunidade."
      redirect_to @tender, notice: notice
    else
      redirect_to @tender, alert: result.error
    end
  end

  private

  def set_runs
    @current_run = TenderRun.current
    @last_run = TenderRun.finished.recent.first
  end

  def set_tender
    @tender = authorize policy_scope(Tender).find(params[:id])
  end

  def analysis_params
    attrs = params.require(:tender).permit(:notes, :would_bid, :requires_certificate).to_h.symbolize_keys
    attrs[:would_bid] = { "1" => true, "0" => false }[attrs[:would_bid]] if attrs.key?(:would_bid)
    attrs[:requires_certificate] = attrs[:requires_certificate].presence if attrs.key?(:requires_certificate)
    attrs[:notes] = attrs[:notes].to_s.strip.presence if attrs.key?(:notes)
    attrs
  end

  def deadline_filter(scope)
    case params[:prazo]
    when "encerrado" then scope.where(proposals_close_at: ..Time.current)
    when *DEADLINE_FILTERS.keys then scope.where(proposals_close_at: Time.current..params[:prazo].to_i.days.from_now.end_of_day)
    else scope
    end
  end

  def custom_period?
    params[:de].present? || params[:ate].present?
  end

  def panel_dates
    today = Date.current
    first = TenderRun.minimum(:started_at)&.in_time_zone(Tender::BRASILIA)&.to_date || today
    case @period
    when "7d" then (today - 6)..today
    when "30d" then (today - 29)..today
    when "mes" then today.beginning_of_month..today
    when "custom" then (parse_date(params[:de]) || first)..(parse_date(params[:ate]) || today)
    else first..today
    end
  end

  def parse_date(value)
    Date.iso8601(value.to_s)
  rescue Date::Error
    nil
  end
end
