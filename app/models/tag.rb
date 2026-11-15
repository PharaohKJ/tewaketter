class Tag < ApplicationRecord
  belongs_to :project
  has_many :post_tags, dependent: :destroy
  has_many :posts, through: :post_tags

  validates :name, presence: true, length: { maximum: 30 }
  validates :name, uniqueness: { scope: :project_id }
end
