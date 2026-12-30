# Cliente falso da API da Anthropic para a nota do Radar de licitações: nada sai para a rede.
#
#   client = FakeAnthropicClient.new(ai_reply(aderencia: 30), ai_error(500))
#   TenderScoring.new(run: run, client: client).score(tender)
#   client.requests.first[:model]   # parâmetros de cada chamada, na ordem
#
# Cada chamada consome a próxima resposta; uma exceção no lugar dela é levantada.
class FakeAnthropicClient
  Block = Struct.new(:type, :text)
  Usage = Struct.new(:input_tokens, :output_tokens, :cache_creation_input_tokens, :cache_read_input_tokens)
  StopDetails = Struct.new(:category, :explanation)
  Response = Struct.new(:content, :stop_reason, :stop_details, :usage, :model)

  attr_reader :requests

  def initialize(*responses)
    @responses = responses
    @requests = []
  end

  def beta = self
  def messages = self

  def create(**params)
    @requests << params
    response = @responses.shift || raise("chamada inesperada à API da Anthropic")
    raise response if response.is_a?(Exception)

    response
  end
end

module AnthropicHelpers
  def ai_answer(overrides = {})
    { "aderencia" => 30, "recorrencia" => 15, "viabilidade" => 16, "prazo" => 12, "valor" => 7,
      "justificativa" => "Sistema web de protocolo com manutenção mensal.", "ponto_de_atencao" => "Pode exigir atestado; confirmar no edital.",
      "descartar" => false, "motivo_descarte" => nil }.merge(overrides.stringify_keys)
  end

  # Campos da resposta como chaves (ai_reply(aderencia: 36)); text:, stop_reason:, model: e usage: mudam o resto.
  def ai_reply(overrides = {}, **options)
    text, stop_reason, model, usage = options.values_at(:text, :stop_reason, :model, :usage)
    stop_reason ||= :end_turn
    model ||= "claude-haiku-5-5"
    usage ||= [ 1_200, 300 ]
    overrides = overrides.merge(options.except(:text, :stop_reason, :model, :usage))
    FakeAnthropicClient::Response.new([ FakeAnthropicClient::Block.new(:thinking, nil), FakeAnthropicClient::Block.new(:text, text || JSON.generate(ai_answer(overrides))) ],
                                      stop_reason, nil, FakeAnthropicClient::Usage.new(usage.first, usage.last, 0, 0), model)
  end

  def ai_refusal
    FakeAnthropicClient::Response.new([], :refusal, FakeAnthropicClient::StopDetails.new(:cyber, "recusado"), FakeAnthropicClient::Usage.new(100, 0, 0, 0), "claude-haiku-5-5")
  end

  def ai_error(status)
    Anthropic::Errors::APIStatusError.for(url: URI("https://api.anthropic.com/v1/messages"), status: status, headers: {}, body: nil,
                                          request: nil, response: nil, message: "erro #{status}")
  end

  def configure_ai(model: "claude-haiku-5-5", api_key: "sk-ant-teste-1234")
    AiSetting.current.tap { |setting| setting.update!(model: model, api_key: api_key) }
  end
end

RSpec.configure { |config| config.include AnthropicHelpers }
