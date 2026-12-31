# Uma rodada do Radar de licitações (docs/specs/radar-licitacoes): lê no PNCP todas as dispensas com
# proposta aberta até hoje + N dias (Configurações), página por página, faz a triagem e grava o que
# tem palavra-chave. Do resto, só a contagem na rodada.
#
#   TenderRadar.new.run                       # => TenderRun, ou nil se já há uma em andamento
#   TenderRadar.new(run: reserved_run).run    # "Buscar agora": a rodada já nasceu no clique (TenderRun.reserve!)
#
# - Uma rodada por vez: a segunda não nasce (índice único parcial em tender_runs). Rodada parada há
#   mais de 2 horas vira Falhou antes. Rodada reservada que não está mais em andamento não roda.
# - Página que falha de vez (Pncp::Client já repetiu) fica em failed_pages e a rodada segue; termina
#   Incompleta. Sem a 1ª página não há total de páginas: Falhou.
# - Depois de ler as páginas, a IA dá nota ao que passou no filtro e ainda não tem nota do texto
#   atual (TenderScoring), até o limite diário.
# - No fim, o aviso por e-mail e WhatsApp (TenderAlerts), se houver dispensa nova com nota alta ou a
#   rodada não tiver terminado completa.
# - Rodar de novo não duplica (única pelo número de controle) nem mexe no status decidido.
#   Prazo, valor e situação são atualizados e as regras reaplicadas; mudou o objeto ou a informação
#   complementar, a triagem é refeita.
class TenderRadar
  PAGE_PAUSE = 2

  def initialize(client: Pncp::Client.new, now: Time.current, trigger: "schedule", user: nil, run: nil, scoring: nil,
                 sleeper: ->(seconds) { sleep(seconds) })
    @client = client
    @scoring_override = scoring
    @reserved = run
    @now = now
    @trigger = trigger
    @user = user
    @sleeper = sleeper
  end

  def run
    @run = start
    return unless @run

    @screening = TenderScreening.new(now: @now)
    @scoring = @scoring_override || TenderScoring.new(run: @run, now: @now)
    first = fetch(1)
    return finish("failed", "O PNCP não respondeu a 1ª página: #{@last_error}") unless first

    @run.update!(total_pages: first.total_pages)
    ingest(first)
    (2..first.total_pages).each do |number|
      @sleeper.call(PAGE_PAUSE)
      page = fetch(number)
      page ? ingest(page) : @run.update!(failed_pages: @run.failed_pages + [ number ])
    end
    score
    finish(@run.failed_pages.any? ? "incomplete" : "complete")
  rescue StandardError => e
    Rails.error.report(e, handled: true, context: { tender_run_id: @run&.id })
    @run && finish("failed", "#{e.class}: #{e.message}".first(1_000))
  end

  private

  def start
    return TenderRun.reserve!(trigger: @trigger, user: @user, now: @now) unless @reserved

    @reserved.reload.status_running? ? @reserved : nil
  end

  def fetch(number)
    @client.proposals_page(number, until_date: @run.deadline_until)
  rescue Pncp::Error => e
    @last_error = e.message
    Rails.logger.warn("[TenderRadar] página #{number} sem resposta: #{e.message}")
    nil
  end

  def ingest(page)
    counts = Hash.new(0)
    page.items.each do |item|
      category, created = ingest_item(item)
      counts[category] += 1
      counts[:new] += 1 if created && category == :passed
    end
    @run.update!(pages_read: @run.pages_read + 1, fetched_count: @run.fetched_count + page.items.size,
                 keyword_count: @run.keyword_count + counts[:keyword] + counts[:passed],
                 passed_count: @run.passed_count + counts[:passed], new_count: @run.new_count + counts[:new])
  end

  # [categoria, criada?]. Categoria: :skipped (sem palavra-chave; não é guardada, ou deixou de ter
  # depois que o texto mudou), :excluded (palavra-chave só em termo que exclui), :keyword (passou nas
  # palavras-chave e caiu numa regra) ou :passed. new_count conta só as novas que passaram (para validar).
  def ingest_item(item)
    attrs = Tender.attributes_from_pncp(item)
    return [ :skipped, false ] if attrs[:pncp_control_number].blank? || attrs[:subject].blank?

    tender = Tender.find_or_initialize_by(pncp_control_number: attrs[:pncp_control_number])
    result = @screening.call(attrs)
    return [ :skipped, false ] if tender.new_record? && !result.keyword?

    created = tender.new_record?
    tender.assign_attributes(attrs.merge(last_run: @run, last_seen_at: @now))
    tender.apply_screening(result)
    tender.first_run ||= @run
    tender.save!
    [ category(result), created ]
  rescue ActiveRecord::RecordNotUnique
    retry
  end

  def category(result)
    return :skipped unless result.keyword?
    return :excluded if result.reason == "excluded_term"

    result.passed? ? :passed : :keyword
  end

  # Nota da IA para as que passaram e ainda não têm nota do texto atual, depois de ler as páginas.
  # high_score_count: as vistas nesta rodada que estão aprovadas com nota mínima ou mais.
  def score
    @scoring.score_pending
    @run.update!(high_score_count: Tender.screening_passed.where(last_run: @run).where(score: Setting[:tender_min_score].to_i..).count)
  end

  # Termina a rodada e avisa (TenderAlerts: uma vez por rodada; nunca derruba a rodada).
  def finish(status, error = nil)
    @run.update!(status: status, finished_at: Time.current, error_message: error)
    TenderAlerts.new(@run, now: @now).deliver
    @run
  end
end
