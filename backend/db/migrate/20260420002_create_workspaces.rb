# frozen_string_literal: true

class CreateWorkspaces < ActiveRecord::Migration[8.0]
  def change
    create_table :workspaces do |t|
      t.references :organization, null: false, foreign_key: true
      t.string  :name,        null: false, limit: 80
      t.string  :slug,        null: false, limit: 80
      t.string  :description, limit: 500
      t.datetime :archived_at

      t.timestamps
    end

    add_index :workspaces, %i[organization_id slug], unique: true,
              name: "idx_workspaces_org_slug_unique"

    # Add workspace_id to tenant resources (nullable so existing rows keep working)
    %i[revenue_streams billing_records anomaly_detections alerts].each do |table|
      add_reference table, :workspace, foreign_key: true, null: true,
                    index: { name: "idx_#{table}_workspace_id" }
    end
  end
end
