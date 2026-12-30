source "https://rubygems.org"

# Bundle edge Rails instead: gem "rails", github: "rails/rails", branch: "main"
gem "rails", "~> 8.1.4"
# The modern asset pipeline for Rails [https://github.com/rails/propshaft]
gem "propshaft"
# Use postgresql as the database for Active Record
gem "pg", "~> 1.1"
# Use the Puma web server [https://github.com/puma/puma]
gem "puma", ">= 5.0"
# Use JavaScript with ESM import maps [https://github.com/rails/importmap-rails]
gem "importmap-rails"
# Hotwire's SPA-like page accelerator [https://turbo.hotwired.dev]
gem "turbo-rails"
# Hotwire's modest JavaScript framework [https://stimulus.hotwired.dev]
gem "stimulus-rails"
# Build JSON APIs with ease [https://github.com/rails/jbuilder]
gem "jbuilder"
# Use Redis adapter to run Action Cable in production
# gem "redis", ">= 4.0.1"

# Use Active Model has_secure_password [https://guides.rubyonrails.org/active_model_basics.html#securepassword]
# gem "bcrypt", "~> 3.1.7"

# Windows does not include zoneinfo files, so bundle the tzinfo-data gem
gem "tzinfo-data", platforms: %i[ windows jruby ]

# Reduces boot times through caching; required in config/boot.rb
gem "bootsnap", require: false

# Deploy this application anywhere as a Docker container [https://kamal-deploy.org]
gem "kamal", require: false

# Add HTTP asset caching/compression and X-Sendfile acceleration to Puma [https://github.com/basecamp/thruster/]
gem "thruster", require: false

# Use Active Storage variants [https://guides.rubyonrails.org/active_storage_overview.html#transforming-images]
gem "image_processing", "~> 1.2"

# Autenticação, autorização e idioma
gem "devise", "~> 4.9"
gem "devise-i18n"
gem "pundit", "~> 2.4"
gem "rails-i18n", "~> 8.0"

# Jobs em segundo plano
gem "redis", ">= 4.0"
gem "sidekiq", "~> 8.0"
gem "sidekiq-cron", "~> 2.0"

# Arquivos no S3 (Active Storage)
gem "aws-sdk-s3", require: false
# Faturas da AWS para Despesas (Billing::Aws)
gem "aws-sdk-costexplorer", require: false
gem "aws-sdk-invoicing", require: false

# PDF da proposta, em Ruby puro (sem Chrome na imagem)
gem "prawn", "~> 2.5"
gem "prawn-table", "~> 0.2"
# QR Code do Pix nas faturas (PDF e link público)
gem "rqrcode", "~> 3.1"

group :development, :test do
  # See https://guides.rubyonrails.org/debugging_rails_applications.html#debugging-with-the-debug-gem
  gem "debug", platforms: %i[ mri windows ], require: "debug/prelude"

  # Audits gems for known security defects (use config/bundler-audit.yml to ignore issues)
  gem "bundler-audit", require: false

  # Static analysis for security vulnerabilities [https://brakemanscanner.org/]
  gem "brakeman", require: false

  # Omakase Ruby styling [https://github.com/rails/rubocop-rails-omakase/]
  gem "rubocop-rails-omakase", require: false

  gem "rspec-rails", "~> 8.0"
  gem "factory_bot_rails"
end

group :test do
  gem "shoulda-matchers", "~> 6.0"
end

group :development do
  # Caixa de saída de e-mails em /letter_opener (a versão web funciona dentro do container)
  gem "letter_opener_web", "~> 3.0"
  # Use console on exceptions pages [https://github.com/rails/web-console]
  gem "web-console"
end

gem "mcp", "~> 1.8"

gem "doorkeeper", "~> 5.8"

gem "doorkeeper-i18n", "~> 5.2"

gem "anthropic", "~> 2.25"
