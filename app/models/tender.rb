# Dispensa eletrônica do PNCP encontrada pelo Radar de licitações (docs/specs/radar-licitacoes).
# Única pelo número de controle do PNCP. Só fica guardada a que tem alguma palavra-chave; a busca
# atualiza prazo, valor e situação a cada rodada e refaz a triagem quando o texto muda, mas nunca
# mexe no que o usuário decidiu (status e, nas próximas fases, anotação e marcações).
class Tender < ApplicationRecord
  include Auditable
  include LabeledEnums

  # Situação da contratação no PNCP: 1 Divulgada no PNCP, 2 Revogada, 3 Anulada, 4 Suspensa.
  CLOSED_SITUATIONS = { 2 => "Revogada", 3 => "Anulada", 4 => "Suspensa" }.freeze
  DISCARD_REASONS = {
    "no_keyword" => "Sem palavra-chave",
    "excluded_term" => "Termo que exclui",
    "situation" => "Situação no PNCP",
    "awarded" => "Valor homologado preenchido",
    "no_deadline" => "Sem data de encerramento",
    "closed" => "Encerramento já passou",
    "short_deadline" => "Menos de 2 dias úteis para propor",
    "ai_discard" => "A IA sugeriu descartar"
  }.freeze
  AI_STATUSES = { "pending" => "Aguardando a IA", "scored" => "Com nota", "failed" => "A IA falhou",
                  "limit" => "Limite diário da IA", "unconfigured" => "IA não configurada" }.freeze
  # Campos da nota da IA, zerados quando o texto muda (a triagem é refeita).
  AI_FIELDS = %i[ai_error score score_adherence score_recurrence score_feasibility score_deadline score_value
                 ai_justification ai_attention ai_discard_reason ai_model ai_scored_at ai_cost_usd ai_content_digest].freeze
  # Campos que definem a triagem por texto: mudou, a triagem é refeita do zero.
  CONTENT_FIELDS = %i[subject additional_info].freeze
  BRASILIA = ActiveSupport::TimeZone["America/Sao_Paulo"]

  audited area: "licitacoes", activity: false,
                ignore: %w[raw content_digest last_seen_at last_run_id ai_status ai_error ai_scored_at ai_cost_usd ai_content_digest ai_model]
  labeled_enum :status, { new: "Nova", analyzing: "Em análise", discarded: "Descartada", converted: "Virou oportunidade" }, prefix: :status
  labeled_enum :screening, { passed: "Passou no filtro", discarded: "Descartada pelo filtro" }, prefix: :screening
  labeled_enum :requires_certificate, { yes: "Sim", no: "Não", unknown: "Não sei" }, prefix: :certificate, validate: { allow_nil: true }

  # Sugestões do motivo ao descartar (texto livre na tela).
  USER_DISCARD_REASONS = [ "Fora do perfil", "Exige atestado", "Prazo curto", "Valor baixo", "Serviço presencial", "Já encerrada" ].freeze

  belongs_to :first_run, class_name: "TenderRun", optional: true
  belongs_to :last_run, class_name: "TenderRun", optional: true
  belongs_to :opportunity, optional: true

  validates :pncp_control_number, :subject, :content_digest, presence: true
  validates :discard_reason, inclusion: { in: DISCARD_REASONS.keys }, if: :screening_discarded?
  validates :discard_reason, absence: true, if: :screening_passed?
  validates :user_discard_reason, presence: { message: "é obrigatório ao descartar" }, if: :status_discarded?
  validates :opportunity, presence: true, if: :status_converted?
  validates :notes, length: { maximum: 5_000 }

  # Lista de validação: o que passou no filtro, mais o que o usuário já tocou (mesmo que a triagem
  # tenha mudado depois).
  scope :to_validate, -> { where(screening: "passed").or(where.not(status: "new")) }
  scope :filter_discarded, -> { where(screening: "discarded", status: "new") }
  scope :by_deadline, -> { order(Arel.sql("proposals_close_at ASC NULLS LAST"), :created_at) }
  # Maior nota primeiro; sem nota no fim, pelo prazo.
  scope :by_score, -> { order(Arel.sql("tenders.score DESC NULLS LAST, tenders.proposals_close_at ASC NULLS LAST"), :created_at) }
  scope :without_score, -> { where.not(ai_status: "scored") }
  # Nota mínima sem esconder quem está sem nota (lista da tela e buscar_licitacoes do MCP).
  scope :min_score_or_unscored, ->(min) { where(score: min.to_i..).or(where.not(ai_status: "scored")) }
  # Prazo: "encerrado" ou encerra em até N dias (3, 7, 15, 30). Outro valor não filtra.
  DEADLINE_FILTERS = { "3" => "Encerra em até 3 dias", "7" => "Encerra em até 7 dias", "15" => "Encerra em até 15 dias",
                       "30" => "Encerra em até 30 dias", "encerrado" => "Prazo encerrado" }.freeze
  scope :deadline_filter, lambda { |key, now = Time.current|
    case key.to_s
    when "encerrado" then where(proposals_close_at: ..now)
    when *DEADLINE_FILTERS.keys then where(proposals_close_at: now..(now + key.to_i.days).end_of_day)
    else all
    end
  }
  # Para a IA avaliar: passou no filtro, ainda recebe proposta, o usuário não descartou nem
  # converteu, e não tem nota para o texto atual (nova, falhou, limite, sem chave ou texto mudou).
  scope :needing_score, lambda { |now = Time.current|
    where(screening: "passed", status: %w[new analyzing]).where("proposals_close_at > ?", now)
      .where("tenders.ai_status <> 'scored' OR tenders.ai_content_digest IS DISTINCT FROM tenders.content_digest")
  }

  # Atributos a partir de uma contratação da API de consulta. Datas sem fuso, em horário de
  # Brasília (premissa: a documentação não diz; o servidor responde em -03:00). Valor zero ou
  # ausente vira nil ("não informado").
  def self.attributes_from_pncp(item)
    agency = item["orgaoEntidade"] || {}
    unit = item["unidadeOrgao"] || {}
    attrs = {
      pncp_control_number: item["numeroControlePNCP"].to_s.strip,
      subject: item["objetoCompra"].to_s.strip,
      additional_info: item["informacaoComplementar"].to_s.strip.presence,
      agency_name: agency["razaoSocial"].to_s.strip.presence,
      agency_cnpj: agency["cnpj"].to_s.gsub(/\D/, "").presence,
      unit_name: unit["nomeUnidade"].to_s.strip.presence,
      city: unit["municipioNome"].to_s.strip.presence,
      state: unit["ufSigla"].to_s.strip.upcase.presence,
      estimated_value_cents: cents(item["valorTotalEstimado"]),
      awarded_value_cents: cents(item["valorTotalHomologado"]),
      proposals_open_at: brasilia_time(item["dataAberturaProposta"]),
      proposals_close_at: brasilia_time(item["dataEncerramentoProposta"]),
      published_at: brasilia_time(item["dataPublicacaoPncp"]),
      situation_id: item["situacaoCompraId"]&.to_i,
      situation_name: item["situacaoCompraNome"].to_s.strip.presence,
      instrument_type: item["tipoInstrumentoConvocatorioNome"].to_s.strip.presence,
      legal_basis: item.dig("amparoLegal", "nome").to_s.strip.presence,
      year: item["anoCompra"]&.to_i,
      sequence_number: item["sequencialCompra"]&.to_i,
      source_url: item["linkSistemaOrigem"].to_s.strip.presence,
      raw: item
    }
    attrs.merge(content_digest: digest(attrs))
  end

  def self.cents(value)
    return if value.blank?

    cents = (BigDecimal(value.to_s) * 100).round
    cents.positive? ? cents : nil
  rescue ArgumentError
    nil
  end

  def self.brasilia_time(value)
    value.present? ? BRASILIA.parse(value.to_s) : nil
  rescue ArgumentError
    nil
  end

  def self.digest(attrs)
    Digest::SHA256.hexdigest(CONTENT_FIELDS.map { |field| attrs[field].to_s }.join("\u0000"))
  end

  def discard_reason_label
    DISCARD_REASONS[discard_reason]
  end

  # Aplica o resultado da triagem por palavra-chave e regra. Mudou o texto: a nota da IA é zerada e
  # a licitação volta para a fila da IA. Passou nas regras e a IA já sugeriu descartar este texto:
  # continua descartada, com o motivo da IA.
  def apply_screening(result)
    reset_ai! if ai_content_digest.present? && ai_content_digest != content_digest
    if result.passed? && ai_discard? && ai_content_digest == content_digest
      assign_attributes(screening: "discarded", discard_reason: "ai_discard", discard_detail: ai_discard_label, matched_keywords: result.matched_keywords)
    else
      assign_attributes(screening: result.passed? ? "passed" : "discarded", discard_reason: result.reason,
                        discard_detail: result.detail, matched_keywords: result.matched_keywords)
    end
  end

  # A IA sugeriu descartar: vai para Descartadas pelo filtro (se ainda estava aprovada). Reavaliada sem
  # descarte (nota pelo MCP com substituir), volta para a lista.
  def apply_ai_discard!
    if ai_discard? && screening_passed?
      update!(screening: "discarded", discard_reason: "ai_discard", discard_detail: ai_discard_label)
    elsif !ai_discard? && discard_reason == "ai_discard"
      update!(screening: "passed", discard_reason: nil, discard_detail: nil)
    end
  end

  def ai_discard_label
    TenderScoring::DISCARD_REASONS[ai_discard_reason]
  end

  # "Disputaria?" e "exige atestado?" e a anotação. Marcar uma nova a põe Em análise.
  def record_analysis!(attrs, now: Time.current)
    assign_attributes(attrs.slice(:notes, :would_bid, :requires_certificate))
    self.status = "analyzing" if status_new? && (would_bid_changed? || requires_certificate_changed? || notes_changed?)
    self.analyzed_at = now if would_bid_changed? || requires_certificate_changed?
    save!
  end

  def discard!(reason)
    return false if status_converted?

    update(status: "discarded", user_discard_reason: reason.to_s.strip.presence)
  end

  def reopen!
    return false unless status_discarded?

    update(status: "analyzing", user_discard_reason: nil)
  end

  # Chamado pela oportunidade antes de ser apagada: a licitação volta para Em análise.
  def unlink_opportunity!
    update!(status: "analyzing", opportunity: nil, converted_at: nil)
  end

  def would_bid_label
    { true => "Disputaria", false => "Não disputaria" }[would_bid]
  end

  def ai_status_label
    AI_STATUSES[ai_status]
  end

  def scored?
    ai_status == "scored" && score.present?
  end

  def reset_ai!
    assign_attributes(AI_FIELDS.index_with(nil).merge(ai_status: "pending", ai_discard: false))
  end

  def deadline_passed?(now = Time.current)
    proposals_close_at.present? && proposals_close_at <= now
  end

  # Dias corridos até o encerramento (0 = hoje); nil sem data.
  def days_left(today = Date.current)
    proposals_close_at && (proposals_close_at.in_time_zone(BRASILIA).to_date - today).to_i
  end

  # Página do edital no portal do PNCP: CNPJ só com dígitos, sequencial sem zeros à esquerda.
  def pncp_url
    return if agency_cnpj.blank? || year.blank? || sequence_number.blank?

    "https://pncp.gov.br/app/editais/#{agency_cnpj.gsub(/\D/, '')}/#{year}/#{sequence_number.to_i}"
  end

  def location
    [ city, state ].compact_blank.join("/").presence
  end

  def activity_name
    "a licitação #{pncp_control_number}"
  end

  def to_s
    subject.truncate(80)
  end
end
