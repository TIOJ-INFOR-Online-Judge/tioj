class AddCdPerProblemToContests < ActiveRecord::Migration[8.1]
  def change
    add_column :contests, :cd_per_problem, :boolean, default: false, null: false
    add_index :submissions, [:contest_id, :user_id, :problem_id, :created_at], name: "index_submissions_last_submit_problem", if_not_exists: true
  end
end
