# Be sure to restart your server when you modify this file.

# Define an application-wide content security policy.
# See the Securing Rails Applications Guide for more information:
# https://guides.rubyonrails.org/security.html#content-security-policy-header

# Só upgrade-insecure-requests: o navegador troca qualquer http:// de imagem, script ou formulário
# por https://, evitando o aviso de "conexão não segura" por conteúdo misto. Não restringe origens.
# Só em produção: em desenvolvimento (http://localhost:3847, no Docker) o navegador trocaria por
# https:// também o redirecionamento que o Turbo segue depois de um formulário, e a tela parava sem
# aviso (ERR_SSL_PROTOCOL_ERROR).
if Rails.env.production?
  Rails.application.configure do
    config.content_security_policy do |policy|
      policy.upgrade_insecure_requests true
    end
  end
end

# Rails.application.configure do
#   config.content_security_policy do |policy|
#     policy.default_src :self, :https
#     policy.font_src    :self, :https, :data
#     policy.img_src     :self, :https, :data
#     policy.object_src  :none
#     policy.script_src  :self, :https
#     policy.style_src   :self, :https
#     # Specify URI for violation reports
#     # policy.report_uri "/csp-violation-report-endpoint"
#   end
#
#   # Generate session nonces for permitted importmap, inline scripts, and inline styles.
#   config.content_security_policy_nonce_generator = ->(request) { request.session.id.to_s }
#   config.content_security_policy_nonce_directives = %w(script-src style-src)
#
#   # Automatically add `nonce` to `javascript_tag`, `javascript_include_tag`, and `stylesheet_link_tag`
#   # if the corresponding directives are specified in `content_security_policy_nonce_directives`.
#   # config.content_security_policy_nonce_auto = true
#
#   # Report violations without enforcing the policy.
#   # config.content_security_policy_report_only = true
# end
