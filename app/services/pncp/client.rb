require "net/http"

module Pncp
  # API de consulta do PNCP (https://pncp.gov.br/api/consulta, sem autenticação), endpoint das
  # contratações com recebimento de propostas aberto:
  #
  #   Pncp::Client.new.proposals_page(1, until_date: Date.new(2027, 2, 28))
  #   # => #<data Pncp::Page number=1, items=[{...}], total_pages=18, total_records=877>
  #
  # - Só dispensas (codigoModalidadeContratacao 8), do Brasil todo (sem uf).
  # - dataFinal é a data limite do encerramento das propostas (yyyyMMdd).
  # - O PNCP falha com frequência (500, timeout e 429 mesmo com 1s entre páginas). Cada página é
  #   tentada até 5 vezes, com espera crescente; no 429, a espera é maior e respeita o Retry-After.
  #   Esgotadas as tentativas, levanta Pncp::Error e quem chama decide (a rodada segue sem ela).
  # - 204 é página vazia.
  class Client
    HOST = "pncp.gov.br".freeze
    PATH = "/api/consulta/v1/contratacoes/proposta".freeze
    MODALITY_DISPENSA = 8
    PAGE_SIZE = 50
    OPEN_TIMEOUT = 10
    READ_TIMEOUT = 30
    # Espera antes de cada nova tentativa (a 1ª tentativa não espera).
    BACKOFF = [ 2, 4, 8, 16 ].freeze
    RATE_LIMIT_BACKOFF = [ 10, 20, 40, 80 ].freeze
    MAX_RETRY_AFTER = 120
    NETWORK_ERRORS = [ Net::OpenTimeout, Net::ReadTimeout, Net::WriteTimeout, SocketError, EOFError, IOError,
                       Errno::ECONNRESET, Errno::ECONNREFUSED, Errno::EHOSTUNREACH, Errno::ETIMEDOUT, OpenSSL::SSL::SSLError ].freeze

    def initialize(sleeper: ->(seconds) { sleep(seconds) }, logger: Rails.logger)
      @sleeper = sleeper
      @logger = logger
    end

    def proposals_page(number, until_date:)
      attempt = 0
      begin
        attempt += 1
        fetch(number, until_date)
      rescue Error => e
        raise if attempt > BACKOFF.size

        wait = wait_for(e, attempt)
        @logger.warn("[Pncp] página #{number}, tentativa #{attempt}: #{e.message}. Nova tentativa em #{wait}s")
        @sleeper.call(wait)
        retry
      end
    end

    private

    def fetch(number, until_date)
      uri = URI::HTTPS.build(host: HOST, path: PATH, query: URI.encode_www_form(
        dataFinal: until_date.strftime("%Y%m%d"), codigoModalidadeContratacao: MODALITY_DISPENSA, pagina: number, tamanhoPagina: PAGE_SIZE
      ))
      response = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: OPEN_TIMEOUT, read_timeout: READ_TIMEOUT) do |http|
        http.request(Net::HTTP::Get.new(uri, "Accept" => "application/json"))
      end
      parse(number, response)
    rescue *NETWORK_ERRORS => e
      raise Error, "#{e.class}: #{e.message}"
    end

    def parse(number, response)
      return Page.new(number: number, items: [], total_pages: 0, total_records: 0) if response.is_a?(Net::HTTPNoContent)

      unless response.is_a?(Net::HTTPSuccess)
        raise Error.new("HTTP #{response.code}", status: response.code.to_i, retry_after: response["Retry-After"].to_s[/\A\d+\z/]&.to_i)
      end

      body = JSON.parse(response.body.to_s)
      items = body["data"]
      raise Error, "resposta sem a lista de contratações" unless body.is_a?(Hash) && items.is_a?(Array)

      Page.new(number: number, items: items, total_pages: body["totalPaginas"].to_i, total_records: body["totalRegistros"].to_i)
    rescue JSON::ParserError => e
      raise Error, "JSON inválido: #{e.message.first(120)}"
    end

    def wait_for(error, attempt)
      return [ error.retry_after, MAX_RETRY_AFTER ].min if error.retry_after&.positive?

      (error.status == 429 ? RATE_LIMIT_BACKOFF : BACKOFF).fetch(attempt - 1)
    end
  end
end
