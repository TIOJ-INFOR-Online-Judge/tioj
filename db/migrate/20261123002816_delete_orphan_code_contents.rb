class DeleteOrphanCodeContents < ActiveRecord::Migration[8.1]
  def up
    CodeContent.joins("LEFT JOIN submissions ON submissions.code_content_id = code_contents.id")
               .where(submissions: {id: nil})
               .in_batches(of: 10000).delete_all
  end

  def down
  end
end
