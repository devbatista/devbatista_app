# Configurações editáveis sem deploy (RF 42). Cada chave tem um valor padrão;
# o banco só guarda o que foi alterado.
#
#   Setting[:contract_alert_days]  # => [60, 30, 15]
class Setting < ApplicationRecord
  include Auditable

  audited area: "administracao", activity: false

  DEFAULTS = {
    "company_name" => "DevBatista",
    "company_legal_name" => "DevBatista Tecnologia Ltda.",
    "company_cnpj" => "",
    "company_whatsapp" => "",
    "company_site" => "https://devbatista.com",
    "mailer_sender" => "nao-responda@devbatista.com",
    "email_enabled" => true,
    "daily_run_time" => "07:00",
    "session_timeout_minutes" => 30,
    "contract_alert_days" => [ 60, 30, 15 ],
    "domain_alert_days" => [ 60, 30, 7 ],
    "proposal_alert_days" => 3,
    "loss_reasons" => [ "Preço", "Prazo", "Sem retorno", "Optou por concorrente", "Sem orçamento", "Fora do perfil", "Outro" ],
    "expense_categories" => [ "Infraestrutura", "Software", "Marketing", "Comercial", "Contabilidade", "Impostos", "Colaboradores", "Administrativo", "Outros" ],
    "cost_centers" => [ "Administrativo", "Comercial e marketing", "Operação", "Infraestrutura interna", "Produtos próprios" ],
    "recurrence_months" => 3,
    "invoice_draft_days" => 10,
    "pix_key" => "",
    "pix_receiver_name" => "",
    "pix_receiver_city" => "",
    "bank_details" => "",
    # Radar de licitações (docs/specs/radar-licitacoes)
    "tender_keywords" => [ "software", "sistema", "site", "website", "portal", "aplicativo", "plataforma", "integração", "API",
                           "automação", "chatbot", "inteligência artificial", "hospedagem", "desenvolvimento web", "WhatsApp",
                           "manutenção de sistema", "suporte de software" ],
    # Trechos que não contam como palavra-chave (ruído de "sistema", "portal", "site"…), tirados de dispensas reais.
    "tender_exclusion_terms" => [ "Portal de Compras Públicas", "sistema Comprasnet", "sistema Compras", "sistema eletrônico", "neste sistema",
                                  "nesse sistema", "pelo sistema", "no site", "on-site", "Sistema de Registro de Preços", "Sistema Registro de Preços", "Sistema Único de Saúde", "sistema prisional",
                                  "sistema de ar-condicionado", "sistema de climatização", "sistema de refrigeração", "sistema de aquecimento",
                                  "sistema de irrigação", "sistema elétrico", "sistema de energia solar", "sistema fotovoltaico",
                                  "sistema hidráulico", "sistema de esgoto", "sistema de abastecimento", "sistema de drenagem",
                                  "sistema de combate a incêndio", "sistema de alarme", "sistema de som", "sistema de iluminação",
                                  "sistema de videomonitoramento", "sistema de CFTV", "sistema de travamento", "sistema de freio",
                                  "sistema de exaustão", "sistema de proteção", "sistema de aspiração", "sistema de filtragem", "sistema de captação",
                                  "sistema pluvial", "sistema diesel",
                                  "plataforma elevatória", "hospedagem em estabelecimento hoteleiro", "hospedagem em hotel", "hospedagem hoteleira" ],
    "tender_deadline_days" => 60,
    "tender_ai_daily_limit" => 100,
    "tender_min_score" => 60,
    # Avisos do radar (só para o administrador): e-mails, um por linha, e o WhatsApp (DDD + número).
    "tender_alert_emails" => [],
    "tender_alert_whatsapp" => ""
  }.freeze

  validates :key, presence: true, uniqueness: true, inclusion: { in: DEFAULTS.keys }
  validate :valid_cnpj, if: -> { key == "company_cnpj" && value.present? }
  validate :valid_whatsapp, if: -> { key.in?(%w[company_whatsapp tender_alert_whatsapp]) && value.present? }
  validate :valid_tender_alert_emails, if: -> { key == "tender_alert_emails" }
  validate :valid_pix_key, if: -> { key == "pix_key" && value.present? }
  validate :valid_invoice_draft_days, if: -> { key == "invoice_draft_days" }
  validate :valid_pix_lengths, if: -> { key.in?(%w[pix_receiver_name pix_receiver_city]) && value.present? }
  validate :valid_tender_keywords, if: -> { key == "tender_keywords" }
  validate :valid_tender_deadline_days, if: -> { key == "tender_deadline_days" }
  validate :valid_tender_ai_daily_limit, if: -> { key == "tender_ai_daily_limit" }
  validate :valid_tender_min_score, if: -> { key == "tender_min_score" }

  def self.[](key)
    key = key.to_s
    Rails.cache.fetch("setting/#{key}") { find_by(key: key)&.value }.then { |value| value.nil? ? DEFAULTS.fetch(key) : value }
  end

  def to_s
    key
  end

  def self.[]=(key, value)
    record = find_or_initialize_by(key: key.to_s)
    record.update!(value: value)
    Rails.cache.delete("setting/#{key}")
  end

  #   Setting.format_phone("11987654321")  # => "(11) 98765-4321"
  def self.format_phone(digits)
    digits.to_s.sub(/\A(\d{2})(\d{4,5})(\d{4})\z/, '(\1) \2-\3')
  end

  private

  def valid_cnpj
    errors.add(:base, "CNPJ da empresa não é válido") unless CnpjValidator.valid?(value)
  end

  # Chave Pix no formato do banco (PixKey): com dígito errado, o app do banco diz "chave inexistente".
  def valid_pix_key
    error = PixKey.error(value)
    errors.add(:base, "Chave Pix: #{error}") if error
  end

  # Limites do BR Code do Pix: nome até 25 e cidade até 15 caracteres.
  def valid_pix_lengths
    limit = key == "pix_receiver_name" ? 25 : 15
    errors.add(:base, "#{key == 'pix_receiver_name' ? 'Nome' : 'Cidade'} do recebedor do Pix: até #{limit} caracteres") if value.to_s.length > limit
  end

  def valid_invoice_draft_days
    errors.add(:base, "Antecedência do rascunho automático: de 1 a 30 dias") unless value.to_i.between?(1, 30)
  end

  # Sem palavra-chave, nada passaria no filtro do radar.
  def valid_tender_keywords
    errors.add(:base, "Radar de licitações: informe ao menos uma palavra-chave") if Array(value).compact_blank.empty?
  end

  def valid_tender_deadline_days
    errors.add(:base, "Radar de licitações: dias à frente de 1 a 180") unless value.to_i.between?(1, 180)
  end

  def valid_tender_alert_emails
    invalid = Array(value).reject { |email| email.to_s.match?(URI::MailTo::EMAIL_REGEXP) }
    errors.add(:base, "Radar de licitações: e-mail inválido nos avisos (#{invalid.join(', ')})") if invalid.any?
  end

  def valid_tender_ai_daily_limit
    errors.add(:base, "Radar de licitações: limite diário da IA de 0 a 1.000 chamadas") unless value.to_i.between?(0, 1_000)
  end

  def valid_tender_min_score
    errors.add(:base, "Radar de licitações: nota mínima de 0 a 100") unless value.to_i.between?(0, 100)
  end

  # DDD + número, sem o 55: 10 dígitos (fixo) ou 11 (celular).
  def valid_whatsapp
    errors.add(:base, "WhatsApp deve ter DDD e número, como (11) 98765-4321") unless value.to_s.match?(/\A\d{10,11}\z/)
  end
end
