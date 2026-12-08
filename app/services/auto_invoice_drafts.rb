# Rascunhos automáticos de fatura (docs/specs/faturas/rascunhos-automaticos.md), um passo da rotina
# de recorrências. Para cada cliente com "Gerar rascunho de fatura automaticamente", junta num
# rascunho as receitas faturáveis que vencem até hoje + `invoice_draft_days`, desde que ao menos
# uma seja recorrente. Não emite nem envia: o rascunho é uma sugestão pronta.
#
# Cada receita entra num rascunho automático uma única vez (receivables.auto_invoiced_on): se eu
# excluir o rascunho, as receitas ficam em "Receitas sem fatura" para faturar à mão.
class AutoInvoiceDrafts
  attr_reader :today, :warnings

  def initialize(today, warnings = [])
    @today = today
    @warnings = warnings
  end

  # Quantos rascunhos foram criados ou ganharam receitas.
  def run!
    tidy_open_drafts
    Company.where(auto_invoice: true).order(:trade_name).count do |company|
      draft_for(company)
    rescue ActiveRecord::ActiveRecordError => e
      warnings << "Rascunho de fatura de #{company.trade_name} não gerado: #{e.message}"
      false
    end
  end

  def horizon
    today + Setting[:invoice_draft_days].to_i
  end

  private

  # Receita paga ou cancelada depois do rascunho sai dele; o que fica é recopiado da receita.
  # Rascunho que fica vazio é excluído.
  def tidy_open_drafts
    Invoice.draft.where(automatic: true).includes(items: :receivable).find_each do |invoice|
      invoice.receivable_ids_for_items = invoice.receivable_ids_for_items
      if invoice.receivable_ids_for_items.empty? then invoice.destroy!
      elsif invoice.changed_for_autosave? then invoice.save!
      end
    end
  end

  def draft_for(company)
    fresh = Invoice.unclaimed_receivables(company.id).where(auto_invoiced_on: nil, due_on: ..horizon).by_due.to_a
    return false unless fresh.any?(&:recurring?)

    invoice = company.invoices.draft.find_by(automatic: true) || company.invoices.new(automatic: true)
    created = invoice.new_record?
    Invoice.transaction do
      invoice.receivable_ids_for_items = invoice.receivable_ids_for_items + fresh.map(&:id)
      earliest = [ invoice.due_on, fresh.map(&:due_on).min ].compact.min
      invoice.due_on = [ earliest, today + 3 ].max
      invoice.save!
      Receivable.where(id: fresh.map(&:id)).update_all(auto_invoiced_on: today, updated_at: Time.current)
    end
    notify(invoice) if created
    true
  end

  def notify(invoice)
    Notification.deliver!(kind: "invoice_draft_ready", notifiable: invoice, dedup_key: "invoice-#{invoice.id}-draft",
                          title: "Rascunho de fatura pronto: #{invoice.company.trade_name} · #{money(invoice.total_cents)} · " \
                                 "vence #{I18n.l(invoice.due_on, format: '%d/%m')}. Confira e emita.",
                          path: Rails.application.routes.url_helpers.invoice_path(invoice))
  end

  def money(cents)
    ActiveSupport::NumberHelper.number_to_currency(cents / 100.0, unit: "R$", separator: ",", delimiter: ".", format: "%u %n",
                                                                  precision: (cents % 100).zero? ? 0 : 2)
  end
end
