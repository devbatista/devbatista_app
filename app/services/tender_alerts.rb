# Avisos do Radar de licitações (docs/specs/radar-licitacoes): e-mail e WhatsApp, só para o
# administrador, com os destinatários de Configurações → Radar de licitações.
#
#   TenderAlerts.new(run).deliver   # chamado pelo TenderRadar quando a rodada termina
#
# - Uma vez por rodada (tender_runs.alerted_at, com a rodada travada).
# - Avisa se houver dispensa nova (nunca avisada) com a nota mínima ou mais, aprovada no filtro e
#   ainda recebendo proposta: um resumo com até 5, pela nota, e o total. Avisa também se a rodada
#   falhou ou ficou incompleta. Sem nada disso, silêncio.
# - Nunca avisa a mesma dispensa duas vezes: tenders.alerted_at, gravado quando ao menos um canal
#   enviou. Sem nenhum canal configurado, as dispensas continuam "novas" para o próximo aviso.
# - WhatsApp pelo número conectado da DevBatista (Whatsapp::Outbound), sempre por template, porque
#   o aviso quase nunca cai na janela de 24 horas: radar_licitacoes_resumo e radar_licitacoes_falha,
#   aprovados na Meta. Sem template aprovado, o e-mail segue sozinho e a rodada registra o motivo.
class TenderAlerts
  MAX_ITEMS = 5
  SUMMARY_TEMPLATE = "radar_licitacoes_resumo".freeze
  FAILURE_TEMPLATE = "radar_licitacoes_falha".freeze

  def initialize(run, now: Time.current)
    @run = run
    @now = now
  end

  def deliver
    tenders = claim
    return unless tenders

    if tenders.empty? && !@run.problem?
      @run.update!(alert_report: { "silencio" => true })
      return
    end

    report = { "dispensas" => tenders.size, "email" => email(tenders), "whatsapp" => whatsapp(tenders) }
    sent = report.values_at("email", "whatsapp").any? { |channel| channel["enviado"] }
    Tender.where(id: tenders.map(&:id)).update_all(alerted_at: @now) if sent && tenders.any?
    @run.update!(alert_report: report)
  rescue StandardError => e
    Rails.error.report(e, handled: true, context: { tender_run_id: @run.id })
    Rails.logger.error("[TenderAlerts] rodada #{@run.id}: #{e.class}: #{e.message}")
    nil
  end

  def candidates
    Tender.screening_passed.where(alerted_at: nil, status: %w[new analyzing]).where(score: min_score..)
          .where("proposals_close_at > ?", @now).by_score
  end

  # Reserva o aviso da rodada (travada), uma vez só; os envios vêm depois do commit, para os jobs de
  # e-mail e WhatsApp nunca rodarem antes dele. Devolve as dispensas a avisar, ou nil se a rodada já
  # foi avisada ou ainda está em andamento.
  def claim
    claimed = nil
    TenderRun.transaction do
      @run.lock!
      unless @run.alerted_at || @run.status_running?
        @run.update!(alerted_at: @now)
        claimed = candidates.to_a
      end
    end
    claimed
  end

  private

  def min_score
    Setting[:tender_min_score].to_i
  end

  def email(tenders)
    recipients = Array(Setting[:tender_alert_emails]).compact_blank
    return { "enviado" => false, "motivo" => "sem e-mail configurado" } if recipients.empty?
    return { "enviado" => false, "motivo" => "e-mail desligado em Configurações" } unless Setting[:email_enabled]

    TenderMailer.with(run: @run, tender_ids: tenders.first(MAX_ITEMS).map(&:id), total: tenders.size, min_score: min_score)
                .summary(recipients).deliver_later
    { "enviado" => true, "para" => recipients.join(", ") }
  end

  def whatsapp(tenders)
    digits = Setting[:tender_alert_whatsapp].to_s
    return { "enviado" => false, "motivo" => "sem WhatsApp configurado" } if digits.blank?

    account = WhatsappAccount.connected.order(:created_at).first
    return { "enviado" => false, "motivo" => "nenhum número do WhatsApp conectado" } unless account

    messages = []
    messages << [ SUMMARY_TEMPLATE, summary_values(tenders) ] if tenders.any?
    messages << [ FAILURE_TEMPLATE, failure_values ] if @run.problem?
    errors = messages.filter_map { |name, values| send_template(account, digits, name, values) }
    errors.empty? ? { "enviado" => true, "para" => Setting.format_phone(digits) } : { "enviado" => errors.size < messages.size, "motivo" => errors.join("; ") }
  end

  # Envia um template e devolve o erro em português, ou nil.
  def send_template(account, digits, name, values)
    template = account.templates.status_approved.where(name: name).order(Arel.sql("CASE WHEN language = 'pt_BR' THEN 0 ELSE 1 END")).first
    return "template #{name} não aprovado na Meta" unless template

    wa_ids = Whatsapp::Phone.wa_ids(digits)
    return "WhatsApp dos avisos inválido" if wa_ids.empty?

    conversation = account.conversations.find_by(wa_id: wa_ids) || WhatsappConversation.locate!(account, wa_id: wa_ids.first)
    result = Whatsapp::Outbound.new(conversation, user: nil).deliver(kind: "template", template_id: template.id, values: { body: body_for(template, values) })
    result.error && "#{name}: #{result.error}"
  end

  # As variáveis na ordem do template: nomeadas pelo nome ({{data}}), posicionais na ordem de values.
  def body_for(template, values)
    names = Whatsapp::TemplateFields.new(template).body_names
    names.all? { |name| name.match?(/\A\d+\z/) } ? values.values.first(names.size) : names.map { |name| values[name] }
  end

  def summary_values(tenders)
    top = tenders.first
    { "data" => date, "quantidade" => tenders.size.to_s, "nota_minima" => min_score.to_s,
      "maior" => variable("#{top.subject.squish.truncate(70)} (#{[ top.agency_name, top.location ].compact.join(', ')})"), "pontos" => top.score.to_s }
  end

  def failure_values
    detail = if @run.status_failed? then @run.error_message.to_s.truncate(120).sub(/[.!?…]*\z/, ".")
    else "#{@run.failed_pages.size} de #{@run.total_pages} páginas do PNCP não responderam, mesmo depois de repetir."
    end
    { "data" => date, "situacao" => @run.status_failed? ? "com falha" : "incompleta", "detalhe" => variable(detail) }
  end

  def date
    I18n.l(@run.started_at, format: "%d/%m/%Y")
  end

  # A Meta recusa variável com quebra de linha, tabulação ou 4 espaços seguidos.
  def variable(text)
    text.to_s.gsub(/[\r\n\t]+/, " ").squeeze(" ").strip.truncate(200)
  end
end
