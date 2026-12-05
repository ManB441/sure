class CreateZakatAssessments < ActiveRecord::Migration[8.1]
  def change
    create_table :zakat_assessments, id: :uuid do |t|
      t.references :user, type: :uuid, null: false, foreign_key: { on_delete: :cascade }
      t.references :family, type: :uuid, null: false, foreign_key: { on_delete: :cascade }
      t.uuid :calculation_id, null: false
      t.string :fingerprint, null: false
      t.jsonb :snapshot, null: false
      t.datetime :completed_at, null: false
      t.timestamps
    end
    add_index :zakat_assessments, [ :user_id, :calculation_id, :fingerprint ], unique: true
  end
end
