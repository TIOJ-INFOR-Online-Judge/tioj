# == Schema Information
#
# Table name: judge_servers
#
#  id         :bigint           not null, primary key
#  name       :string(255)
#  ip         :string(255)
#  key        :string(255)      not null
#  created_at :datetime
#  updated_at :datetime
#  online     :boolean          default(FALSE)
#

class JudgeServer < ApplicationRecord
  validates :key, presence: true

  def self.authenticate(key, remote_ip)
    judge = find_by(key: key) if key.is_a?(String)
    judge if judge && ['', remote_ip].include?(judge.ip.to_s)
  end
end
