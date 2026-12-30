module Pncp
  # Falha ao ler uma página do PNCP, depois de esgotadas as tentativas. status: o HTTP (nil em
  # timeout ou erro de rede); retry_after: segundos pedidos pelo PNCP num 429.
  class Error < StandardError
    attr_reader :status, :retry_after

    def initialize(message, status: nil, retry_after: nil)
      super(message)
      @status = status
      @retry_after = retry_after
    end
  end
end
