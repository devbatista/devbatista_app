# Provedor de IA do Admin (docs/specs/radar-licitacoes): a API da Anthropic, com o modelo (padrão
# Claude Haiku 5.5), os preços por milhão de tokens (para o custo estimado) e a chave configurados em
# Administração → Configurações → Inteligência artificial, não por ENV. Uma linha só (AiSetting.current).
#
# A chave fica criptografada (Active Record Encryption) e nunca volta para a tela: só os 4 últimos
# caracteres (api_key_hint). Fora da auditoria com o valor; o histórico registra a troca pelo
# api_key_hint e pelo api_key_updated_at.
class AiSetting < ApplicationRecord
  include Auditable

  DEFAULT_MODEL = "claude-haiku-5-5".freeze
  # Modelos sugeridos na tela, com o preço por milhão de tokens (entrada, saída) em US$.
  MODELS = {
    "claude-haiku-5-5" => { label: "Claude Haiku 5.5", input: 0.10, output: 0.50 },
    "claude-sonnet-5-5" => { label: "Claude Sonnet 5.5", input: 2, output: 10 },
    "claude-opus-5-5" => { label: "Claude Opus 5.5", input: 4, output: 20 }
  }.freeze
  # Modelos que aceitam o fallback do servidor numa recusa (fallbacks: :default). O Haiku 5.5 não tem.
  FALLBACK_MODELS = %w[claude-fable-5-2 claude-fable-5-1 claude-opus-5-5 claude-opus-5 claude-sonnet-5-5].freeze

  audited area: "administracao", activity: false, ignore: %w[api_key]
  encrypts :api_key

  validates :model, presence: true, format: { with: /\A[a-z0-9][a-z0-9.\-]*\z/, message: "deve ser o ID do modelo, como claude-haiku-5-5" }
  validates :input_usd_per_mtok, :output_usd_per_mtok, numericality: { greater_than_or_equal_to: 0 }

  before_save :track_api_key, if: :will_save_change_to_api_key?

  def self.current
    first || new(model: DEFAULT_MODEL)
  end

  def configured?
    api_key.present? && model.present?
  end

  def fallback?
    FALLBACK_MODELS.include?(model)
  end

  # Custo estimado em US$ pelo uso devolvido pela API (cache lido e gravado contam como entrada).
  def cost_usd(usage)
    input = usage.input_tokens.to_i + usage.try(:cache_creation_input_tokens).to_i + usage.try(:cache_read_input_tokens).to_i
    ((input * input_usd_per_mtok) + (usage.output_tokens.to_i * output_usd_per_mtok)) / 1_000_000
  end

  # Campo da chave em branco no formulário mantém a atual.
  def api_key=(value)
    super(value) if value.present?
  end

  # O setter ignora valor em branco; para apagar a chave, este método.
  def clear_api_key!
    self[:api_key] = nil
    save!
  end

  def to_s
    "Inteligência artificial"
  end

  private

  def track_api_key
    self.api_key_hint = api_key.present? ? "…#{api_key.to_s.strip.last(4)}" : nil
    self.api_key_updated_at = Time.current
  end
end
