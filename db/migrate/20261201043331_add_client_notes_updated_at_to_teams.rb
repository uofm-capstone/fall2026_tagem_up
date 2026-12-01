class AddClientNotesUpdatedAtToTeams < ActiveRecord::Migration[7.0]
  def change
    add_column :teams, :client_notes_updated_at, :datetime
  end
end
