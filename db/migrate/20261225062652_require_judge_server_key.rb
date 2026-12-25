class RequireJudgeServerKey < ActiveRecord::Migration[8.1]
  def up
    JudgeServer.all.select { |judge| judge.key.blank? }.each { |judge| judge.update_columns(key: SecureRandom.urlsafe_base64) }
    change_column_null :judge_servers, :key, false
  end

  def down
    change_column_null :judge_servers, :key, true
  end
end
