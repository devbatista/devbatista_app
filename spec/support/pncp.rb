# Contratações no formato da API de consulta do PNCP e um cliente falso para o TenderRadar, sem
# chamar o PNCP de verdade.
#
#   client = FakePncpClient.new([ pncp_item, pncp_item(objetoCompra: "...") ], [ pncp_item ])  # 2 páginas
#   client = FakePncpClient.new([ pncp_item ], Pncp::Error.new("HTTP 500", status: 500))       # 2ª falha
module PncpHelpers
  def pncp_item(overrides = {})
    @pncp_sequence = (@pncp_sequence || 0) + 1
    seq = overrides.delete(:seq) || @pncp_sequence
    {
      "numeroControlePNCP" => "12345678000195-1-#{seq.to_s.rjust(6, '0')}/2026",
      "objetoCompra" => "Contratação de empresa para desenvolvimento de software de gestão de protocolos",
      "informacaoComplementar" => "Serviço mensal com suporte.",
      "orgaoEntidade" => { "cnpj" => "12345678000195", "razaoSocial" => "MUNICIPIO DE EXEMPLO" },
      "unidadeOrgao" => { "municipioNome" => "Exemplo", "ufSigla" => "MG", "nomeUnidade" => "SECRETARIA DE ADMINISTRAÇÃO", "codigoIbge" => "3100000" },
      "valorTotalEstimado" => 48_000.5,
      "valorTotalHomologado" => nil,
      "dataAberturaProposta" => "2027-01-04T08:00:00",
      "dataEncerramentoProposta" => "2027-01-15T10:00:00",
      "dataPublicacaoPncp" => "2027-01-02T09:30:00",
      "situacaoCompraId" => 1,
      "situacaoCompraNome" => "Divulgada no PNCP",
      "tipoInstrumentoConvocatorioNome" => "Aviso de Contratação Direta",
      "amparoLegal" => { "codigo" => 19, "nome" => "Lei 14.133/2021, Art. 75, II" },
      "anoCompra" => 2026,
      "sequencialCompra" => seq,
      "linkSistemaOrigem" => "https://compras.exemplo.gov.br/dispensa/#{seq}",
      "modalidadeId" => 8
    }.merge(overrides.stringify_keys)
  end
end

# Cada argumento é uma página: a lista de contratações ou uma exceção (página que falha de vez).
class FakePncpClient
  attr_reader :requested

  def initialize(*pages)
    @pages = pages
    @requested = []
  end

  def proposals_page(number, until_date:)
    @requested << [ number, until_date ]
    page = @pages.fetch(number - 1) { raise "página #{number} inesperada" }
    raise page if page.is_a?(Exception)

    Pncp::Page.new(number: number, items: page, total_pages: @pages.size, total_records: @pages.sum { |p| p.is_a?(Array) ? p.size : 0 })
  end
end

RSpec.configure { |config| config.include PncpHelpers }
