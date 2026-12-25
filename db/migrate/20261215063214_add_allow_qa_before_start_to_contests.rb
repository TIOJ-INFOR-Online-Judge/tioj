class AddAllowQaBeforeStartToContests < ActiveRecord::Migration[8.1]
  def change
    add_column :contests, :allow_qa_before_start, :boolean, default: true, null: false
  end
end
