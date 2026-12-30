require "rails_helper"

RSpec.describe TenderScreening do
  let(:now) { Time.zone.parse("2027-01-04 09:00") } # segunda-feira
  let(:screening) { described_class.new(keywords: [ "software", "sistema", "integração", "API", "inteligência artificial", "site" ], exclusions: [ "sistema de ar-condicionado", "Portal de Compras Públicas" ], now: now) }

  def screen(overrides = {})
    screening.call(Tender.attributes_from_pncp(pncp_item(overrides)))
  end

  describe "palavras-chave" do
    it "sem diferenciar acento nem maiúscula, por palavra inteira e com plural simples" do
      expect(screen(objetoCompra: "INTEGRACAO com o e-SUS", informacaoComplementar: nil).matched_keywords).to eq([ "integração" ])
      expect(screen(objetoCompra: "Integrações de sistemas legados", informacaoComplementar: nil).matched_keywords).to eq([ "sistema", "integração" ])
      expect(screen(objetoCompra: "Agente de Inteligência Artificial para atendimento", informacaoComplementar: nil).matched_keywords).to eq([ "inteligência artificial" ])
      expect(screen(objetoCompra: "Aquisição de material de apicultura e requisites", informacaoComplementar: nil)).to have_attributes(keyword: false, reason: "no_keyword")
    end

    it "procura também na informação complementar" do
      result = screen(objetoCompra: "Contratação de serviços", informacaoComplementar: "Desenvolvimento de API REST")
      expect(result).to have_attributes(passed?: true, matched_keywords: [ "API" ])
    end

    it "o termo que exclui tira o trecho da busca, mas não derruba outra palavra-chave" do
      result = screen(objetoCompra: "Manutenção do sistema de ar condicionado", informacaoComplementar: nil)
      expect(result).to have_attributes(keyword: true, reason: "excluded_term", detail: "sistema de ar-condicionado", matched_keywords: [])

      result = screen(objetoCompra: "[Portal de Compras Públicas] - Criação de site institucional", informacaoComplementar: nil)
      expect(result).to have_attributes(passed?: true, matched_keywords: [ "site" ])

      result = screen(objetoCompra: "API de integração e manutenção dos sistemas de ar-condicionado", informacaoComplementar: nil)
      expect(result).to have_attributes(passed?: true, matched_keywords: [ "integração", "API" ])
    end

    it "não junta palavras do objeto com as da informação complementar" do
      result = described_class.new(keywords: [ "inteligência artificial" ], exclusions: [], now: now)
                              .call(Tender.attributes_from_pncp(pncp_item(objetoCompra: "Curso de inteligência", informacaoComplementar: "Artificial e natural")))
      expect(result.keyword?).to be(false)
    end
  end

  describe "regras" do
    it "descarta situação suspensa, revogada ou anulada" do
      expect(screen("situacaoCompraId" => 4, "situacaoCompraNome" => "Suspensa")).to have_attributes(reason: "situation", detail: "Suspensa")
      expect(screen("situacaoCompraId" => 2, "situacaoCompraNome" => nil)).to have_attributes(reason: "situation", detail: "Revogada")
    end

    it "descarta com valor homologado preenchido" do
      expect(screen("valorTotalHomologado" => 1785.08).reason).to eq("awarded")
      expect(screen("valorTotalHomologado" => 0).passed?).to be(true)
    end

    it "descarta encerramento passado ou sem data" do
      expect(screen("dataEncerramentoProposta" => "2027-01-04T08:59:00").reason).to eq("closed")
      expect(screen("dataEncerramentoProposta" => nil).reason).to eq("no_deadline")
    end

    it "exige que o encerramento caia no 2º dia útil depois de hoje ou mais tarde" do
      expect(screen("dataEncerramentoProposta" => "2027-01-05T18:00:00")).to have_attributes(reason: "short_deadline", detail: "1 dia útil")
      expect(screen("dataEncerramentoProposta" => "2027-01-06T08:00:00").passed?).to be(true)
    end

    it "não conta feriado nem fim de semana nos 2 dias úteis" do
      christmas_eve = described_class.new(keywords: [ "software" ], exclusions: [], now: Time.zone.parse("2026-12-24 10:00"))
      expect(christmas_eve.call(Tender.attributes_from_pncp(pncp_item("dataEncerramentoProposta" => "2026-12-28T10:00:00"))).reason).to eq("short_deadline")
      expect(christmas_eve.call(Tender.attributes_from_pncp(pncp_item("dataEncerramentoProposta" => "2026-12-29T10:00:00"))).passed?).to be(true)
    end
  end
end
