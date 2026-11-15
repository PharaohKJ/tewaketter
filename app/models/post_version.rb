class PostVersion < ApplicationRecord
  belongs_to :post
  belongs_to :editor, class_name: "User"

  validates :version_number, :editor_name, :title, :body, presence: true
end
