class AddTestdataProblemIndexAndDropDuplicatePostsIndex < ActiveRecord::Migration[8.1]
  def change
    add_index :testdata, [:problem_id, :position], name: "index_testdata_on_problem_id_and_position", if_not_exists: true
    remove_index :posts, name: "index_post_postable", column: [:postable_type, :postable_id], if_exists: true
  end
end
