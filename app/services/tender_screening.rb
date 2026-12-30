# Triagem do Radar de licitações por palavra-chave e regra, sem custo (docs/specs/radar-licitacoes).
#
#   result = TenderScreening.new(now: Time.current).call(Tender.attributes_from_pncp(item))
#   result.keyword?   # tem palavra-chave (antes dos termos que excluem): é guardada
#   result.reason     # nil (passou) ou a chave de Tender::DISCARD_REASONS
#
# Palavras-chave e termos que excluem vêm de Configurações (Setting) e valem no objeto e na
# informação complementar, sem diferenciar acento nem maiúscula, por palavra inteira. Cada palavra
# do termo aceita o plural simples ("sistemas", "integrações", "hospedagens").
#
# Termo que exclui é um trecho que não conta como palavra-chave: "sistema de ar-condicionado",
# "Portal de Compras Públicas". O trecho sai do texto antes da busca; se a palavra-chave só
# aparecia ali, a licitação é descartada (e guardada, para conferência). "Software e manutenção do
# sistema de ar-condicionado" continua passando, pelo "software".
#
# Depois, as regras, nesta ordem: situação suspensa, revogada ou anulada; valor homologado
# preenchido; sem data de encerramento; encerramento passado; menos de 2 dias úteis para propor
# (o encerramento precisa cair no 2º dia útil depois de hoje ou mais tarde).
class TenderScreening
  Result = Data.define(:keyword, :matched_keywords, :reason, :detail) do
    def keyword? = keyword
    def passed? = reason.nil?
  end

  MIN_BUSINESS_DAYS = 2
  # Palavras curtas dos termos que não ganham plural.
  CONNECTORS = %w[a o e de da do das dos em no na para por com].freeze

  def initialize(keywords: Setting[:tender_keywords], exclusions: Setting[:tender_exclusion_terms], now: Time.current)
    @keywords = compile(keywords)
    @exclusions = compile(exclusions)
    @now = now
  end

  def call(attrs)
    text = self.class.normalize([ attrs[:subject], attrs[:additional_info] ].compact.join(" \n "))
    return Result.new(keyword: false, matched_keywords: [], reason: "no_keyword", detail: nil) if matches(text, @keywords).empty?

    excluded = matches(text, @exclusions)
    cleaned = @exclusions.reduce(text) { |memo, (_term, regex)| memo.gsub(regex, " | ") }
    matched = matches(cleaned, @keywords)
    return discard(matched, "excluded_term", excluded.join(", ")) if matched.empty?

    reason, detail = rule(attrs)
    reason ? discard(matched, reason, detail) : Result.new(keyword: true, matched_keywords: matched, reason: nil, detail: nil)
  end

  # Sem acento, minúsculas e só letras e números separados por um espaço; "|" marca o fim do campo.
  def self.normalize(text)
    text.to_s.unicode_normalize(:nfkd).gsub(/\p{Mn}/, "").downcase.gsub(/\n/, " | ").gsub(/[^a-z0-9|]+/, " ").squeeze(" ").strip
  end

  private

  def discard(matched, reason, detail)
    Result.new(keyword: true, matched_keywords: matched, reason: reason, detail: detail)
  end

  def rule(attrs)
    return [ "situation", attrs[:situation_name].presence || Tender::CLOSED_SITUATIONS[attrs[:situation_id]] ] if Tender::CLOSED_SITUATIONS.key?(attrs[:situation_id])
    return [ "awarded", nil ] if attrs[:awarded_value_cents].to_i.positive?

    close_at = attrs[:proposals_close_at]
    return [ "no_deadline", nil ] if close_at.blank?
    return [ "closed", nil ] if close_at <= @now

    days = BusinessCalendar.business_days_after(@now.in_time_zone(Tender::BRASILIA).to_date, close_at.in_time_zone(Tender::BRASILIA).to_date)
    [ "short_deadline", "#{days} #{days == 1 ? 'dia útil' : 'dias úteis'}" ] if days < MIN_BUSINESS_DAYS
  end

  def matches(text, compiled)
    compiled.filter_map { |term, regex| term if text.match?(regex) }
  end

  # [[termo como digitado, regex]], sem termos vazios nem repetidos.
  def compile(terms)
    Array(terms).filter_map do |term|
      words = self.class.normalize(term).delete("|").split
      next if words.empty?

      [ term.to_s.strip, Regexp.new("(?<![a-z0-9])#{words.map { |word| inflect(word) }.join(' ')}(?![a-z0-9])") ]
    end.uniq(&:first)
  end

  # A palavra e o plural simples: ção → ções, m → ns, r/s/z → es, l → is, o resto + s.
  def inflect(word)
    return Regexp.escape(word) if word.size < 3 || CONNECTORS.include?(word)

    plural = case word
    when /cao\z/ then word.sub(/cao\z/, "coes")
    when /m\z/ then word.sub(/m\z/, "ns")
    when /[rsz]\z/ then "#{word}es"
    when /l\z/ then word.sub(/l\z/, "is")
    else "#{word}s"
    end
    "(?:#{Regexp.escape(word)}|#{Regexp.escape(plural)})"
  end
end
