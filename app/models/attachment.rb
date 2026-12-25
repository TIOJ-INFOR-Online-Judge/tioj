# == Schema Information
#
# Table name: attachments
#
#  id         :bigint           not null, primary key
#  article_id :bigint
#  path       :string(255)
#  created_at :datetime
#  updated_at :datetime
#
# Indexes
#
#  index_attachments_on_article_id  (article_id)
#

class Attachment < ApplicationRecord
  belongs_to :article

  mount_uploader :path, AttachmentUploader

  def original_name
    path_identifier.to_s.sub(/-\h{8}(-\h{4}){3}-\h{12}(?=(\.[^.]*)?\z)/, '')
  end
end
