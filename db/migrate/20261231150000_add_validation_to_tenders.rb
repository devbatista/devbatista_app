# Radar de licitações, PR 3 (docs/specs/radar-licitacoes): a validação do administrador.
# - Anotação, "disputaria?" e "exige atestado?" (sim, não, não sei), o motivo do descarte manual.
# - A oportunidade criada pelo "Virar oportunidade": única por licitação e única no sentido inverso
#   (índice único em opportunity_id), para o clique duplo não criar duas. Apagar a oportunidade desfaz
#   a ligação antes (Opportunity#unlink_tender), e a licitação volta para Em análise.
class AddValidationToTenders < ActiveRecord::Migration[8.1]
  def change
    change_table :tenders, bulk: true do |t|
      t.text :notes
      t.boolean :would_bid
      t.string :requires_certificate
      t.string :user_discard_reason
      t.datetime :analyzed_at
      t.datetime :converted_at
      t.references :opportunity, type: :uuid, foreign_key: true, index: { unique: true }
    end
    add_check_constraint :tenders, "requires_certificate IS NULL OR requires_certificate IN ('yes', 'no', 'unknown')", name: "tenders_requires_certificate"
    add_check_constraint :tenders, "status <> 'discarded' OR user_discard_reason IS NOT NULL", name: "tenders_user_discard_reason"
    add_check_constraint :tenders, "(status = 'converted') = (opportunity_id IS NOT NULL)", name: "tenders_converted_opportunity"
  end
end
