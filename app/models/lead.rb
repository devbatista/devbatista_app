# Lead: contato com potencial de negócio, antes de virar cliente (RF 6).
# Anda no pipeline até Qualificado; daí em diante quem anda é a oportunidade (RF 7).
class Lead < ApplicationRecord
  include Auditable
  include LabeledEnums
  include Losable
  include NextStepSchedulable
  include WhatsappLinkable

  audited area: "comercial"
  labeled_enum :origin, whatsapp: "WhatsApp", referral: "Indicação", site: "Site", diagnosis: "Diagnóstico",
                        meta_ads: "Meta Ads", google_ads: "Google Ads", linkedin: "LinkedIn", outbound: "Outbound", other: "Outros"
  labeled_enum :status, { new: "Novo Lead", contacted: "Contato Realizado", qualified: "Qualificado",
                          converted: "Convertido", lost: "Perdido" }, prefix: :status

  OPEN_STATUSES = %w[new contacted qualified].freeze

  # Sinais de dor (RF 6): o que qualifica o lead para atendimento e automação com IA.
  # Rótulo na locale (human_attribute_name); aqui, a explicação mostrada na ficha.
  PAIN_SIGNALS = {
    "slow_response" => "Demora para responder no WhatsApp ou atende só em horário comercial",
    "repeated_questions" => "Recebe muitas perguntas iguais: preço, horário, documentos, status",
    "manual_tasks" => "A equipe gasta horas por semana com planilha, e-mail ou digitação",
    "manual_process" => "Faz agendamento, orçamento ou cobrança manual"
  }.freeze
  # Nota de dor em SQL (0 a 4), para filtrar e ordenar a listagem.
  PAIN_SCORE_SQL = PAIN_SIGNALS.keys.map { |signal| "leads.#{signal}::int" }.join(" + ").freeze

  belongs_to :service, optional: true
  belongs_to :user
  belongs_to :company, optional: true
  has_many :opportunities, dependent: :nullify
  has_many :proposals, dependent: :restrict_with_error
  has_many :interactions, as: :subject, dependent: :destroy

  normalizes :email, with: ->(value) { value.to_s.strip.downcase.presence }

  validates :name, :origin, :entered_on, presence: true
  validates :email, format: { with: URI::MailTo::EMAIL_REGEXP }, allow_blank: true

  before_validation { self.entered_on ||= Date.current }
  before_save { self.lost_at = (status_lost? ? (lost_at || Time.current) : nil) }

  scope :open, -> { where(status: OPEN_STATUSES) }
  scope :search, lambda { |term|
    like = "%#{sanitize_sql_like(term.to_s.strip)}%"
    where("unaccent(leads.name) ILIKE unaccent(:q) OR unaccent(leads.company_name) ILIKE unaccent(:q) OR leads.email ILIKE :q", q: like)
  }
  scope :min_pain_score, ->(score) { where("#{PAIN_SCORE_SQL} >= ?", score.to_i) }
  scope :by_pain_score, -> { order(Arel.sql("#{PAIN_SCORE_SQL} DESC")) }
  # Busca do WhatsApp (Vincular e Iniciar conversa): a de cima e, a partir de 4 dígitos, o telefone.
  scope :whatsapp_search, lambda { |term|
    digits = term.to_s.gsub(/\D/, "")
    found = search(term)
    digits.length >= 4 ? found.or(where("leads.whatsapp_digits LIKE :d OR leads.phone_digits LIKE :d", d: "%#{digits}%")) : found
  }

  def lost? = status_lost?
  def open? = status.in?(OPEN_STATUSES)

  # Quantos sinais de dor estão marcados (0 a 4).
  def pain_score
    PAIN_SIGNALS.keys.count { |signal| self[signal] }
  end

  def display_name
    company_name.presence || name
  end

  def initials
    name.to_s.split.values_at(0, -1).compact.uniq.map { |part| part[0] }.join.upcase
  end

  def activity_name
    "o lead #{display_name}"
  end

  def to_s
    company_name.present? ? "#{company_name} · #{name}" : name
  end

  private

  def status_attribute = :status
end
