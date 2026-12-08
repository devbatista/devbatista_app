require "rails_helper"

RSpec.describe AutoInvoiceDrafts do
  let(:today) { Date.new(2026, 12, 27) }
  let(:company) { create(:company, auto_invoice: true) }
  let(:service) { create(:service, name: "Desenvolvimento de Software") }
  let(:cs) { create(:customer_service, company: company, service: service, price_cents: 800_000, start_date: Date.new(2026, 8, 1), postpaid: true, due_day: 6) }

  before { allow(Date).to receive(:current).and_return(today) }

  def recurring(due_on, customer_service: cs, **attrs)
    create(:receivable, company: company, customer_service: customer_service, service: customer_service.service, category: customer_service.service.name,
                        description: "#{customer_service.service.name} — #{due_on}",
                        amount_cents: 800_000, competence: due_on.prev_month.beginning_of_month, due_on: due_on, **attrs)
  end

  def run(on = today) = described_class.new(on).run!

  it "monta o rascunho N dias antes do vencimento, com o vencimento da receita, e avisa o financeiro uma vez" do
    financeiro = create(:user, :financeiro)
    december = recurring(Date.new(2027, 1, 6))
    expect(run(today - 1)).to eq(0)
    expect(run).to eq(1)
    invoice = company.invoices.sole
    expect(invoice).to have_attributes(status: "draft", automatic: true, due_on: Date.new(2027, 1, 6), total_cents: 800_000)
    expect(invoice.receivable_ids_for_items).to eq([ december.id ])
    expect(december.reload.auto_invoiced_on).to eq(today)
    expect(Notification.where(kind: "invoice_draft_ready").map(&:user)).to eq([ financeiro ])

    expect(run).to eq(0)
    expect(Invoice.count).to eq(1)
    expect(Notification.where(kind: "invoice_draft_ready").count).to eq(1)
  end

  it "ignora cliente sem rascunho automático" do
    company.update!(auto_invoice: false)
    recurring(Date.new(2027, 1, 6))
    expect(run).to eq(0)
    expect(Invoice.count).to eq(0)
  end

  it "leva junto a avulsa do cliente que vence na janela, mas avulsa sozinha não gera" do
    one_off = create(:receivable, company: company, description: "Ajuste no relatório", amount_cents: 50_000, due_on: Date.new(2027, 1, 2))
    expect(run).to eq(0)
    recurring(Date.new(2027, 1, 6))
    run
    invoice = company.invoices.sole
    expect(invoice.receivable_ids_for_items).to include(one_off.id)
    expect(invoice).to have_attributes(total_cents: 850_000, due_on: Date.new(2027, 1, 2))
  end

  it "nunca põe vencimento antes de hoje + 3 dias" do
    recurring(today + 1)
    run
    expect(company.invoices.sole.due_on).to eq(today + 3)
  end

  it "acrescenta ao rascunho automático aberto e não mexe no rascunho manual" do
    manual = create(:invoice, company: company)
    first = recurring(Date.new(2027, 1, 2))
    run
    auto = company.invoices.find_by(automatic: true)
    hosting = create(:customer_service, company: company, service: create(:service, name: "Hospedagem"), price_cents: 30_000, due_day: 6)
    second = recurring(Date.new(2027, 1, 6), customer_service: hosting)
    expect(run).to eq(1)
    expect(auto.reload.receivable_ids_for_items).to contain_exactly(first.id, second.id)
    expect(auto.due_on).to eq(Date.new(2027, 1, 2))
    expect(manual.reload.items.count).to eq(1)
    expect(company.invoices.draft.count).to eq(2)
  end

  it "rascunho excluído não volta, e as receitas ficam para faturar à mão" do
    december = recurring(Date.new(2027, 1, 6))
    run
    company.invoices.sole.destroy!
    expect(run(today + 1)).to eq(0)
    expect(Invoice.count).to eq(0)
    expect(Invoice.unclaimed_receivables(company.id)).to include(december)
  end

  it "tira do rascunho a receita paga depois e exclui o rascunho vazio" do
    a = recurring(Date.new(2027, 1, 6))
    b = create(:receivable, company: company, description: "Hospedagem", amount_cents: 20_000, due_on: Date.new(2027, 1, 3))
    run
    invoice = company.invoices.sole
    b.update!(paid_on: today)
    run(today + 1)
    expect(invoice.reload.receivable_ids_for_items).to eq([ a.id ])
    expect(invoice.total_cents).to eq(800_000)
    a.cancel!("Fora")
    run(today + 2)
    expect(Invoice.exists?(invoice.id)).to be(false)
  end

  it "erro num cliente vai para os avisos e os outros clientes seguem" do
    other = create(:company, auto_invoice: true, trade_name: "Outro Cliente")
    other_cs = create(:customer_service, company: other, price_cents: 100_000)
    create(:receivable, company: other, customer_service: other_cs, due_on: today + 5)
    recurring(Date.new(2027, 1, 6))
    original = Invoice.instance_method(:save!)
    allow_any_instance_of(Invoice).to receive(:save!) do |invoice, *args|
      raise ActiveRecord::RecordInvalid, invoice if invoice.company_id == company.id

      original.bind_call(invoice, *args)
    end
    warnings = []
    expect(described_class.new(today, warnings).run!).to eq(1)
    expect(other.invoices.count).to eq(1)
    expect(company.invoices.count).to eq(0)
    expect(warnings.sole).to start_with("Rascunho de fatura de #{company.trade_name} não gerado")
  end

  it "na rotina de recorrências conta os rascunhos da execução" do
    recurring(Date.new(2027, 1, 6))
    expect(RecurrenceRoutine.new(today).run!.drafted_count).to eq(1)
  end
end

RSpec.describe Invoice do
  it "na emissão recopia descrição e valor da receita, para o rascunho antigo sair com o valor de hoje" do
    invoice = create(:invoice)
    receivable = invoice.items.first.receivable
    receivable.update!(amount_cents: 450_000, description: "Consultoria reajustada")
    invoice.reload.issue!
    expect(invoice.items.first).to have_attributes(amount_cents: 450_000, description: "Consultoria reajustada")
    expect(invoice.total_cents).to eq(450_000)
  end
end
