# Sinais de dor do lead (RF 6): quatro marcações que qualificam o lead para IA. A nota de dor
# (0 a 4) é a soma delas, calculada no Lead (Lead::PAIN_SCORE_SQL), não guardada.
class AddPainSignalsToLeads < ActiveRecord::Migration[8.1]
  def change
    change_table :leads, bulk: true do |t|
      t.boolean :slow_response, null: false, default: false
      t.boolean :repeated_questions, null: false, default: false
      t.boolean :manual_tasks, null: false, default: false
      t.boolean :manual_process, null: false, default: false
    end
  end
end
