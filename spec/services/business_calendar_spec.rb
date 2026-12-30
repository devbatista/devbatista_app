require "rails_helper"

RSpec.describe BusinessCalendar do
  it "calcula a Páscoa e os feriados móveis" do
    expect(described_class.easter(2026)).to eq(Date.new(2026, 4, 5))
    expect(described_class.easter(2027)).to eq(Date.new(2027, 3, 28))
    expect(described_class.holiday?(Date.new(2026, 4, 3))).to be(true)   # Sexta-feira Santa
    expect(described_class.holiday?(Date.new(2026, 2, 17))).to be(true)  # terça de Carnaval
    expect(described_class.holiday?(Date.new(2026, 6, 4))).to be(true)   # Corpus Christi
    expect(described_class.holiday?(Date.new(2026, 11, 20))).to be(true) # Consciência Negra
  end

  it "não conta fim de semana nem feriado nacional como dia útil" do
    expect(described_class.business_day?(Date.new(2026, 12, 25))).to be(false)
    expect(described_class.business_day?(Date.new(2027, 1, 2))).to be(false) # sábado
    expect(described_class.business_day?(Date.new(2027, 1, 4))).to be(true)
  end

  it "conta os dias úteis depois de uma data, até a outra" do
    expect(described_class.business_days_after(Date.new(2027, 1, 4), Date.new(2027, 1, 6))).to eq(2)
    expect(described_class.business_days_after(Date.new(2026, 12, 24), Date.new(2026, 12, 28))).to eq(1)
    expect(described_class.business_days_after(Date.new(2027, 1, 4), Date.new(2027, 1, 4))).to eq(0)
    expect(described_class.business_days_after(Date.new(2027, 1, 4), Date.new(2027, 1, 1))).to eq(0)
  end
end
