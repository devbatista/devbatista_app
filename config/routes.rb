Rails.application.routes.draw do
  mount LetterOpenerWeb::Engine, at: "/letter_opener" if Rails.env.development? && defined?(LetterOpenerWeb)

  devise_for :users, path: "", path_names: { sign_in: "sign-in", sign_out: "sign-out" }

  root "dashboard#show"

  # Link "Ver proposta" do e-mail ao cliente, sem login (token assinado; pode conter "/").
  get "p/*token", to: "proposal_views#show", as: :proposal_view, format: false
  # Link público da fatura (docs/specs/faturas): a página com o Pix e o PDF, sem login.
  get "f/pdf/*token", to: "invoice_views#pdf", as: :invoice_view_pdf, format: false
  get "f/*token", to: "invoice_views#show", as: :invoice_view, format: false

  # URLs em inglês e em kebab-case, agrupadas como o menu: /commercial/leads, /operations/time-entries.
  # Cada grupo é um módulo de controllers (Commercial::LeadsController), mas os helpers não levam
  # o prefixo (leads_path, form_with model: @lead). Os parâmetros de query continuam em português.

  scope module: :commercial, path: "commercial" do
    # "Feito" e "Adiar" da lista Próximos passos: /commercial/leads/:lead_id/next-step/done e /postpone.
    concern :next_step do
      resource :next_step, path: "next-step", only: [] do
        get :done, action: :new_completion
        post :done, action: :complete
        get :postpone, action: :new_postponement
        patch :postpone
      end
    end

    get "next-steps", to: "next_steps#index", as: :next_steps
    resources :leads do
      member do
        patch :move, path: "stage"
        get :lose, action: :new_loss
        patch :lose
      end
      resource :conversion, only: %i[new create], controller: "lead_conversions"
      resources :interactions, only: %i[new create]
      concerns :next_step
    end
    resources :opportunities, except: :show do
      member do
        patch :move, path: "stage"
        get :lose, action: :new_loss
        patch :lose
      end
      resources :interactions, only: %i[new create]
      concerns :next_step
    end
    resources :proposals do
      member do
        patch :mark, path: "status"
        get :approve, action: :new_approval
        post :approve
        get :reject, action: :new_rejection
        patch :reject
        get :pdf
        get :deliver, action: :new_delivery
        post :deliver
      end
    end
    get "pipeline", to: "pipeline#show", as: :pipeline
  end

  # Radar de licitações (/tenders, docs/specs/radar-licitacoes), separado do Comercial: a lista de
  # validação, as descartadas pelo filtro (/tenders/discarded), o painel do teste (/tenders/test-panel)
  # e o "Buscar agora" (POST /tender-runs). Na dispensa: a análise (PATCH), descartar, reabrir e o
  # "Virar oportunidade" (POST /tenders/:id/opportunity).
  resources :tenders, only: %i[index show update] do
    collection do
      get :discarded
      get :panel, path: "test-panel"
    end
    member do
      patch :discard
      patch :reopen
      post :opportunity, action: :convert
    end
  end
  resources :tender_runs, path: "tender-runs", only: :create

  # Marketing → Visitas do site (/marketing/site-visits, docs/specs/visitas-do-site), só leitura.
  scope module: :marketing, path: "marketing" do
    resources :site_visits, path: "site-visits", only: :index
  end

  scope module: :customers, path: "customers" do
    resources :companies, except: :destroy
    resources :contacts, except: :show do
      patch :make_primary, on: :member, path: "primary"
    end
    resources :contracts, except: :destroy
    resources :customer_services, path: "customer-services", except: %i[show destroy]
  end

  scope module: :operations, path: "operations" do
    resources :projects
    resources :tasks, except: :show do
      patch :move, on: :member, path: "status"
    end
    resources :tickets, except: :destroy do
      member do
        get :status, action: :new_status
        patch :status, action: :change_status
      end
      resources :messages, only: :create, controller: "ticket_messages"
    end
    resources :time_entries, path: "time-entries", except: :show
  end

  get "finance", to: "finance/dashboard#show", as: :finance
  scope module: :finance, path: "finance" do
    get "revenues", to: "receivables#index", defaults: { visao: "receitas" }, as: :revenues
    get "expenses", to: "payables#index", defaults: { visao: "despesas" }, as: :expenses
    resources :receivables, except: :show do
      member do
        get :payment, action: :new_payment
        patch :payment, action: :pay
        patch :cancel
      end
    end
    resources :payables, except: :show do
      member do
        get :payment, action: :new_payment
        patch :payment, action: :pay
        patch :cancel
      end
    end
    get "recurrences", to: "recurrences#index", as: :recurrences
    post "recurrences/run", to: "recurrences#run", as: :run_recurrences
    resources :recurring_expenses, path: "recurring-expenses", only: %i[edit update] do
      patch :finish, on: :member
    end
    resources :billing_connections, path: "billing-connections", except: :show do
      post :sync, on: :member
    end
    resources :invoices do
      member do
        patch :issue
        get :pdf
        get :delivery, action: :new_delivery
        post :delivery, action: :deliver
        get :payment, action: :new_payment
        patch :payment, action: :pay
        get :cancel, action: :new_cancellation
        patch :cancel
      end
    end
    resources :fiscal_invoices, path: "fiscal-invoices", except: :show do
      get :file, on: :member, path: "file/:file_id"
    end
  end

  # WhatsApp → Conversas (/whatsapp/conversations) e Templates (/whatsapp/templates).
  # Vínculo da conversa com o CRM: /conversations/:id/link (vincular e desvincular) e /lead (criar lead).
  # Arquivar e desarquivar: POST e DELETE /conversations/:id/archive.
  # Iniciar conversa com um lead ou contato, por template: /conversations/start/new e /conversations/start.
  scope "whatsapp" do
    resource :whatsapp_conversation_start, path: "conversations/start", only: %i[new create]
    resources :whatsapp_conversations, path: "conversations", only: %i[index show] do
      member do
        get :messages
        get :panel
        post :read
      end
      resources :whatsapp_messages, path: "messages", only: :create
      resource :link, only: %i[new create destroy], controller: "whatsapp_conversation_links"
      resource :lead, only: %i[new create], controller: "whatsapp_conversation_leads"
      resource :archive, only: %i[create destroy], controller: "whatsapp_conversation_archives"
    end
    resources :whatsapp_messages, path: "messages", only: [] do
      member do
        post :retry
        get :media
      end
    end
    resources :whatsapp_templates, path: "templates" do
      post :sync, on: :collection
    end
  end

  # Agentes IA → Escritório (/office, ?agente=ops abre o painel do agente) e Eventos (/office/events).
  # O painel é um Turbo Frame em /office/agents/:key. As partes que o tempo real recarrega: /live
  # (status, última tarefa e aprovações) e /log (ordens e linha do tempo do dia).
  # Aprovar ou rejeitar em /office/events/:id/decision.
  get "office", to: "office#show", as: :office
  scope "office" do
    resources :agents, only: :show do
      member do
        get :live
        get :log
      end
      resources :agent_orders, path: "orders", only: :create
    end
    resources :agent_events, path: "events", only: :index do
      resource :decision, only: :create, controller: "agent_event_decisions"
    end
  end

  scope module: :technology, path: "technology" do
    resources :apps
    resources :servers, except: :show
    resources :domains, except: :show do
      member do
        get :renewal, action: :new_renewal
        patch :renewal, action: :renew
      end
    end
    resources :databases, except: :show
    # Números do WhatsApp (Embedded Signup), em Integrações → WhatsApp.
    resources :whatsapp_accounts, path: "integrations/whatsapp", only: :index do
      collection do
        post :connect
        post :signup_event, path: "signup-event"
      end
      member do
        post :register
        post :activate
      end
    end
    resources :integrations, except: :show
    resources :external_services, path: "external-services", except: :show
  end

  # Os produtos ficam na raiz do grupo (/products, /products/1/edit).
  scope module: :products, path: "products" do
    get "indicators", to: "products#indicators", as: :product_indicators
    resources :subscriptions, except: :show
    resources :products, path: "", except: :show
  end

  scope module: :management, path: "management" do
    resources :suppliers, except: :show
    resources :documents, only: %i[index new create show destroy]
    resources :reports, only: %i[index show]
    get "indicators", to: "indicators#show", as: :indicators
    get "profitability", to: "profitability#show", as: :profitability
  end

  resources :notifications, only: %i[index update] do
    patch :read_all, on: :collection, path: "read-all"
    patch :preferences, on: :collection
  end
  get "search", to: "search#index", as: :search

  # Troca da própria senha, aberta a todo usuário logado.
  get "account/password", to: "account_passwords#edit", as: :edit_account_password
  patch "account/password", to: "account_passwords#update", as: :account_password

  namespace :admin do
    resources :users, except: %i[show destroy] do
      patch :toggle_active, on: :member, path: "activation"
    end
    resource :permissions, only: %i[show update]
    resources :audit_logs, path: "logs", only: :index
    resources :services, path: "service-catalog", except: %i[show destroy]
    resource :settings, only: %i[show update]
    # Provedor de IA (chave da Anthropic, modelo e preços), na aba Inteligência artificial de Configurações.
    resource :ai_setting, path: "ai-settings", only: :update do
      delete :api_key, action: :destroy_api_key, path: "api-key"
    end
  end

  # Servidor MCP, para o conector do Claude (docs/specs/mcp-comercial/README.md).
  # O lambda resolve Mcp::Endpoint a cada requisição, para o reload do código valer em desenvolvimento.
  match "mcp", to: ->(env) { Mcp::Endpoint.call(env) }, via: %i[get post delete], as: :mcp

  # OAuth do MCP: /oauth/authorize, /oauth/token, /oauth/revoke e /oauth/introspect. Os apps
  # são cadastrados pela task mcp:oauth_app, então as telas de apps do Doorkeeper ficam de fora.
  use_doorkeeper do
    skip_controllers :applications, :authorized_applications, :token_info
  end
  # Descoberta do OAuth pelo cliente MCP (RFC 9728 e RFC 8414).
  scope ".well-known", controller: "oauth_metadata", format: false do
    get "oauth-protected-resource(/mcp)", action: :protected_resource, as: :oauth_protected_resource
    get "oauth-authorization-server", action: :authorization_server, as: :oauth_authorization_server
  end

  # Webhook da Cloud API do WhatsApp (docs/specs/whatsapp), público: a Meta assina os eventos.
  scope "webhooks", module: :webhooks, format: false do
    get "whatsapp", to: "whatsapp#verify", as: :whatsapp_webhook
    post "whatsapp", to: "whatsapp#receive", as: nil
    # Leads do site (devbatista.com), com o token SITE_LEADS_TOKEN.
    post "site-leads", to: "site_leads#create", as: :site_leads_webhook
    # Visitas e acessos de IA do site (docs/specs/visitas-do-site), com o token SITE_VISITS_TOKEN.
    post "site-visits", to: "site_visits#create", as: :site_visits_webhook
  end

  get "up" => "rails/health#show", as: :rails_health_check
end
