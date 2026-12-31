# Radar de licitações (docs/specs/radar-licitacoes).
module TendersHelper
  TENDER_STATUS_TONES = { "new" => "info", "analyzing" => "blue", "discarded" => "mute", "converted" => "good" }.freeze
  RUN_STATUS_TONES = { "running" => "blue", "complete" => "good", "incomplete" => "warn", "failed" => "crit" }.freeze

  # Valor zero ou ausente nunca aparece como R$ 0,00.
  def tender_value(cents)
    cents ? brl(cents) : tag.span("Não informado", class: "caption")
  end

  # "Encerrado" é calculado pela data, não é um status gravado.
  def tender_status_badge(tender)
    return status_badge("Prazo encerrado", "mute") if tender.deadline_passed? && tender.status_new?

    status_badge(tender.status_label, TENDER_STATUS_TONES[tender.status])
  end

  def tender_deadline(tender)
    return tag.span("Sem data", class: "caption") unless tender.proposals_close_at

    days = tender.days_left
    note = if tender.deadline_passed? then "encerrado"
    elsif days.zero? then "encerra hoje"
    elsif days == 1 then "falta 1 dia"
    else "faltam #{days} dias"
    end
    safe_join([ tag.span(datetime_br(tender.proposals_close_at), class: "mono nowrap"), tag.span(note, class: "cell-sub") ])
  end

  # Nota da IA (0 a 100), com o tom pela nota mínima de Configurações. Sem nota aparece sempre, com
  # o motivo: nunca some da lista.
  def tender_score_badge(tender)
    return status_badge("Sem nota", tender.ai_status == "pending" ? "mute" : "warn") unless tender.scored?

    min = Setting[:tender_min_score].to_i
    tone = if tender.score >= min then "good"
    elsif tender.score >= min - 20 then "warn"
    else "mute"
    end
    tag.span(tender.score, class: "badge b-#{tone} mono", title: "Nota da IA, de 0 a 100")
  end

  def tender_score_note(tender)
    tender.scored? ? nil : (tender.ai_error.presence || tender.ai_status_label)
  end

  def usd(value)
    number_to_currency(value.to_d, unit: "US$", separator: ",", delimiter: ".", format: "%u %n", precision: value.to_d < 1 ? 4 : 2)
  end

  # O que aconteceu com o aviso da rodada (TenderAlerts), em uma linha.
  def tender_alert_summary(run)
    report = run.alert_report
    return "ainda não avisada" if run.alerted_at.nil?
    return "nada a avisar (nenhuma dispensa nova com nota #{Setting[:tender_min_score]} ou mais)" if report["silencio"]
    return "avisada" if report.blank?

    channels = { "email" => "e-mail", "whatsapp" => "WhatsApp" }.filter_map do |key, label|
      channel = report[key] || next
      channel["enviado"] ? "#{label} para #{channel['para']}" : "#{label}: #{channel['motivo']}"
    end
    "#{pluralize(report['dispensas'].to_i, 'dispensa', plural: 'dispensas')} no aviso · #{channels.join(' · ')}"
  end

  def tender_run_badge(run)
    status_badge(run.status_label, RUN_STATUS_TONES[run.status])
  end
end
