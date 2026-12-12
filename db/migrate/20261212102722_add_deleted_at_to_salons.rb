class AddDeletedAtToSalons < ActiveRecord::Migration[8.1]
  def change
    add_column :salons, :deleted_at, :datetime
  end
end
