module Admin
  # Provedor de IA do Admin (docs/specs/radar-licitacoes): modelo, preços e chave da API da Anthropic,
  # na aba Inteligência artificial de Configurações. A chave nunca volta para a tela; em branco no
  # formulário, mantém a atual.
  class AiSettingsController < ApplicationController
    def update
      setting = authorize AiSetting.current
      if setting.update(ai_setting_params)
        redirect_to admin_settings_path(aba: "ia"), notice: "Inteligência artificial salva."
      else
        redirect_to admin_settings_path(aba: "ia"), alert: setting.errors.full_messages.to_sentence
      end
    end

    def destroy_api_key
      setting = authorize AiSetting.current
      setting.clear_api_key! if setting.persisted?
      redirect_to admin_settings_path(aba: "ia"), notice: "Chave da API apagada. A IA fica desligada até você informar outra.", status: :see_other
    end

    private

    def ai_setting_params
      params.require(:ai_setting).permit(:model, :api_key, :input_usd_per_mtok, :output_usd_per_mtok).tap do |attrs|
        attrs[:model] = attrs[:model].to_s.strip if attrs.key?(:model)
        attrs[:api_key] = attrs[:api_key].to_s.strip if attrs.key?(:api_key)
        %i[input_usd_per_mtok output_usd_per_mtok].each { |key| attrs[key] = attrs[key].to_s.tr(",", ".") if attrs.key?(key) }
      end
    end
  end
end
