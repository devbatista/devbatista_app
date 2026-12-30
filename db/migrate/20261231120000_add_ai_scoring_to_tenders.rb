# Radar de licitações, PR 2 (docs/specs/radar-licitacoes): nota por IA.
# - ai_settings: provedor de IA do Admin, uma linha só. Modelo (padrão Claude Haiku 5.5), preços e a
#   chave da API, criptografada (Active Record Encryption, como o token do WhatsApp) e configurada no
#   painel, não por ENV.
# - tenders: nota da IA, notas parciais, justificativa, ponto de atenção e o descarte sugerido.
class AddAiScoringToTenders < ActiveRecord::Migration[8.1]
  def change
    create_table :ai_settings, id: :uuid do |t|
      t.string :model, null: false, default: "claude-haiku-5-5"
      t.text :api_key
      t.string :api_key_hint
      t.datetime :api_key_updated_at
      t.decimal :input_usd_per_mtok, precision: 10, scale: 4, null: false, default: 0.1
      t.decimal :output_usd_per_mtok, precision: 10, scale: 4, null: false, default: 0.5
      t.timestamps
    end

    change_table :tenders, bulk: true do |t|
      t.string :ai_status, null: false, default: "pending"
      t.string :ai_error
      t.integer :score
      t.integer :score_adherence
      t.integer :score_recurrence
      t.integer :score_feasibility
      t.integer :score_deadline
      t.integer :score_value
      t.text :ai_justification
      t.text :ai_attention
      t.boolean :ai_discard, null: false, default: false
      t.string :ai_discard_reason
      t.string :ai_model
      t.datetime :ai_scored_at
      t.decimal :ai_cost_usd, precision: 10, scale: 6
      t.string :ai_content_digest
    end
    add_index :tenders, :score
    add_index :tenders, :ai_status
    add_check_constraint :tenders, "ai_status IN ('pending', 'scored', 'failed', 'limit', 'unconfigured')", name: "tenders_ai_status"
    add_check_constraint :tenders, "score IS NULL OR score BETWEEN 0 AND 100", name: "tenders_score_range"

    add_column :tender_runs, :ai_failed_count, :integer, null: false, default: 0
    # Com o Haiku 5.5, uma chamada custa frações de centavo de dólar: 4 casas arredondariam cada uma.
    reversible do |dir|
      dir.up { change_column :tender_runs, :ai_cost_usd, :decimal, precision: 12, scale: 6, null: false, default: 0 }
      dir.down { change_column :tender_runs, :ai_cost_usd, :decimal, precision: 10, scale: 4, null: false, default: 0 }
    end
  end
end
