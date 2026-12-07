class ReplaceLastSubmitTimeWithSubmissionIndex < ActiveRecord::Migration[8.1]
  def change
    add_index :submissions, [:contest_id, :user_id, :created_at], name: "index_submissions_last_submit", if_not_exists: true
    remove_column :users, :last_submit_time, :datetime
  end
end
