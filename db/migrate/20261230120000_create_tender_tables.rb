# Radar de licitações (docs/specs/radar-licitacoes): as rodadas da busca diária no PNCP e as
# dispensas que passaram nas palavras-chave. O resto do que a rodada lê fica só na contagem.
class CreateTenderTables < ActiveRecord::Migration[8.1]
  def change
    create_table :tender_runs, id: :uuid do |t|
      t.string :status, null: false, default: "running"
      t.string :trigger, null: false, default: "schedule"
      t.references :user, type: :uuid, foreign_key: true
      t.datetime :started_at, null: false
      t.datetime :finished_at
      t.date :deadline_until, null: false
      t.integer :total_pages
      t.integer :pages_read, null: false, default: 0
      t.integer :failed_pages, array: true, null: false, default: []
      t.integer :fetched_count, null: false, default: 0
      t.integer :keyword_count, null: false, default: 0
      t.integer :passed_count, null: false, default: 0
      t.integer :new_count, null: false, default: 0
      t.integer :ai_count, null: false, default: 0
      t.integer :high_score_count, null: false, default: 0
      t.decimal :ai_cost_usd, precision: 10, scale: 4, null: false, default: 0
      t.text :error_message
      t.timestamps
    end
    add_index :tender_runs, :started_at
    # Uma rodada por vez: a segunda não consegue nascer "em andamento".
    add_index :tender_runs, :status, unique: true, where: "status = 'running'", name: "index_tender_runs_one_running"
    add_check_constraint :tender_runs, "status IN ('running', 'complete', 'incomplete', 'failed')", name: "tender_runs_status"

    create_table :tenders, id: :uuid do |t|
      t.string :pncp_control_number, null: false
      t.text :subject, null: false
      t.text :additional_info
      t.string :agency_name
      t.string :agency_cnpj
      t.string :unit_name
      t.string :city
      t.string :state, limit: 2
      t.bigint :estimated_value_cents
      t.bigint :awarded_value_cents
      t.datetime :proposals_open_at
      t.datetime :proposals_close_at
      t.datetime :published_at
      t.integer :situation_id
      t.string :situation_name
      t.string :instrument_type
      t.string :legal_basis
      t.integer :year
      t.integer :sequence_number
      t.string :source_url
      t.jsonb :raw, null: false, default: {}
      t.string :content_digest, null: false
      t.string :screening, null: false
      t.string :discard_reason
      t.string :discard_detail
      t.string :matched_keywords, array: true, null: false, default: []
      t.string :status, null: false, default: "new"
      t.references :first_run, type: :uuid, foreign_key: { to_table: :tender_runs }
      t.references :last_run, type: :uuid, foreign_key: { to_table: :tender_runs }
      t.datetime :last_seen_at
      t.timestamps
    end
    add_index :tenders, :pncp_control_number, unique: true
    add_index :tenders, %i[screening proposals_close_at]
    add_index :tenders, :status
    add_check_constraint :tenders, "screening IN ('passed', 'discarded')", name: "tenders_screening"
    add_check_constraint :tenders, "(screening = 'passed') = (discard_reason IS NULL)", name: "tenders_discard_reason"
  end
end
