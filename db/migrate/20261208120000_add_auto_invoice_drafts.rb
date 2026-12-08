# Rascunhos automáticos de fatura (docs/specs/faturas/rascunhos-automaticos.md): o cliente liga a
# geração, o rascunho guarda a origem e a receita guarda quando entrou num rascunho automático,
# para não voltar a entrar depois que o rascunho é excluído.
class AddAutoInvoiceDrafts < ActiveRecord::Migration[8.1]
  def change
    add_column :companies, :auto_invoice, :boolean, null: false, default: false
    add_column :invoices, :automatic, :boolean, null: false, default: false
    add_column :receivables, :auto_invoiced_on, :date
    add_column :recurrence_runs, :drafted_count, :integer, null: false, default: 0
  end
end
