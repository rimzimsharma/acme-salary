class AddNameOrderingIndexToEmployees < ActiveRecord::Migration[7.2]
  # The default list is "active staff, ordered by name, then id". With this index the database can jump to the
  # cursor and read the next page in order, instead of sorting every active employee for every page.
  def change
    add_index :employees, %i[active full_name id]
  end
end
