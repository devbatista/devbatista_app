require "rails_helper"

RSpec.describe Pncp::Client do
  let(:waits) { [] }
  let(:client) { described_class.new(sleeper: ->(seconds) { waits << seconds }) }
  let(:body) { { "data" => [ pncp_item ], "totalRegistros" => 877, "totalPaginas" => 18, "numeroPagina" => 3, "paginasRestantes" => 15, "empty" => false } }

  it "pede as dispensas com proposta aberta, do Brasil todo, até a data" do
    requests = stub_graph(graph_response(200, body))

    page = client.proposals_page(3, until_date: Date.new(2027, 2, 28))

    expect(page).to have_attributes(number: 3, total_pages: 18, total_records: 877)
    expect(page.items.first["numeroControlePNCP"]).to be_present
    query = Rack::Utils.parse_query(URI(requests.first.path).query)
    expect(URI(requests.first.path).path).to eq("/api/consulta/v1/contratacoes/proposta")
    expect(query).to eq("dataFinal" => "20270228", "codigoModalidadeContratacao" => "8", "pagina" => "3", "tamanhoPagina" => "50")
    expect(waits).to be_empty
  end

  it "trata 204 como página vazia" do
    stub_graph(graph_response(204, ""))
    expect(client.proposals_page(1, until_date: Date.current).items).to eq([])
  end

  it "repete erro 5xx e timeout com espera crescente" do
    stub_graph(graph_response(500, { "message" => "Erro ao processar a consulta." }), Net::ReadTimeout, graph_response(200, body))

    expect(client.proposals_page(1, until_date: Date.current).total_pages).to eq(18)
    expect(waits).to eq([ 2, 4 ])
  end

  it "no 429, espera mais e respeita o Retry-After" do
    limited = graph_response(429, "")
    limited["Retry-After"] = "7"
    stub_graph(graph_response(429, ""), limited, graph_response(200, body))

    client.proposals_page(1, until_date: Date.current)
    expect(waits).to eq([ 10, 7 ])
  end

  it "esgotadas as tentativas, levanta Pncp::Error com o status" do
    stub_graph(*Array.new(5) { graph_response(502, "") })

    expect { client.proposals_page(1, until_date: Date.current) }.to raise_error(Pncp::Error, "HTTP 502") { |e| expect(e.status).to eq(502) }
    expect(waits).to eq([ 2, 4, 8, 16 ])
  end

  it "resposta sem a lista conta como falha" do
    stub_graph(*Array.new(5) { graph_response(200, "<html>manutenção</html>") })
    expect { client.proposals_page(1, until_date: Date.current) }.to raise_error(Pncp::Error, /JSON inválido/)
  end
end
