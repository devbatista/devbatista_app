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
    "short_deadline" => "Menos de 2 dias úteis para propor"
  }.freeze
  # Campos que definem a triagem por texto: mudou, a triagem é refeita do zero.
  CONTENT_FIELDS = %i[subject additional_info].freeze
  BRASILIA = ActiveSupport::TimeZone["America/Sao_Paulo"]

  audited area: "licitacoes", activity: false, ignore: %w[raw content_digest last_seen_at last_run_id]
  labeled_enum :status, { new: "Nova", analyzing: "Em análise", discarded: "Descartada", converted: "Virou oportunidade" }, prefix: :status
  labeled_enum :screening, { passed: "Passou no filtro", discarded: "Descartada pelo filtro" }, prefix: :screening

  belongs_to :first_run, class_name: "TenderRun", optional: true
  belongs_to :last_run, class_name: "TenderRun", optional: true

  validates :pncp_control_number, :subject, :content_digest, presence: true
  validates :discard_reason, inclusion: { in: DISCARD_REASONS.keys }, if: :screening_discarded?
  validates :discard_reason, absence: true, if: :screening_passed?

  # Lista de validação: o que passou no filtro, mais o que o usuário já tocou (mesmo que a triagem
  # tenha mudado depois).
  scope :to_validate, -> { where(screening: "passed").or(where.not(status: "new")) }
  scope :filter_discarded, -> { where(screening: "discarded", status: "new") }
  scope :by_deadline, -> { order(Arel.sql("proposals_close_at ASC NULLS LAST"), :created_at) }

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
