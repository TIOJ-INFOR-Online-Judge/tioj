require "test_helper"

class NameValidationTest < ActiveSupport::TestCase
  test "missing names are validation errors" do
    [nil, ""].each do |name|
      {username: [User, ContestUser], name: [Team]}.each do |field, models|
        models.each do |model|
          record = model.new(field => name)
          assert_not record.valid?
          assert_match(/too short/, record.errors[field].join(", "))
        end
      end
    end
  end
end
