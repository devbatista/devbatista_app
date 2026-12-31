module Admin
  # Configurações editáveis sem deploy (RF 42).
  class SettingsController < ApplicationController
    def show
      authorize Setting, :index?
      @tab = params[:aba].presence || "geral"
    end

    def update
      authorize Setting, :update?
      values = settings_params
      Setting.transaction { values.each { |key, value| Setting[key] = value } }
      redirect_to admin_settings_path(aba: params[:aba]), notice: "Configurações salvas."
    rescue ActiveRecord::RecordInvalid => e
      redirect_to admin_settings_path(aba: params[:aba]), alert: e.record.errors.full_messages.to_sentence
    end

    private

    # Converte os campos do formulário para o tipo de cada configuração.
    def settings_params
      raw = params.require(:settings).permit(:company_name, :company_legal_name, :company_cnpj, :company_whatsapp, :company_site, :mailer_sender,
                                             :email_enabled, :daily_run_time, :session_timeout_minutes, :proposal_alert_days, :recurrence_months, :invoice_draft_days,
                                             :pix_key, :pix_key_type, :pix_receiver_name, :pix_receiver_city, :bank_details,
                                             :tender_deadline_days, :tender_keywords, :tender_exclusion_terms, :tender_ai_daily_limit, :tender_min_score,
                                             :tender_alert_emails, :tender_alert_whatsapp,
                                             contract_alert_days: [], domain_alert_days: [], loss_reasons: [],
                                             expense_categories: [], cost_centers: [])
      # O tipo escolhido na tela só serve para normalizar a chave; não é uma configuração.
      pix_type = raw.delete(:pix_key_type)
      raw.to_h.to_h do |key, value|
        next [ key, PixKey.normalize(pix_type, value) ] if key == "pix_key"
        next [ key, value.to_s.gsub(/\D/, "") ] if key == "company_cnpj"
        next [ key, value.to_s.gsub(/\D/, "").sub(/\A55(?=\d{10,11}\z)/, "") ] if key.in?(%w[company_whatsapp tender_alert_whatsapp])
        next [ key, value.to_s.split(/[\s,;]+/).map { |email| email.strip.downcase }.compact_blank.uniq ] if key == "tender_alert_emails"

        case Setting::DEFAULTS[key]
        when Array
          # Listas em textarea (radar de licitações) chegam como texto, uma por linha.
          value = value.split(/\r?\n/) if value.is_a?(String)
          [ key, Array(value).compact_blank.map { |v| v.to_s.match?(/\A\d+\z/) ? v.to_i : v.strip }.uniq.then { |list| list.all?(Integer) ? list.sort.reverse : list } ]
        when Integer then [ key, value.to_i ]
        when true, false then [ key, value == "1" ]
        else [ key, value.to_s.strip ]
        end
      end
    end
  end
end
