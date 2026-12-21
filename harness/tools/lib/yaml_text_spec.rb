require_relative "../../test/spec_helper"
require_relative "yaml_text"

RSpec.part do
  requirement "yaml_text は、YAML の文字列を作る時に読み、中身と、読めたかを返す" do
    it "返す" do
      yaml = YamlText.new("name: a\ntags: [x]\n")
      expect(yaml.data).to eq({ "name" => "a", "tags" => ["x"] })
      expect(yaml).to be_readable
    end
  end

  requirement "yaml_text は、YAML として読めない物や安全でない物（任意の Ruby の物の指定）を、中身なしで、読めなかったことにする" do
    it "読めない" do
      expect(YamlText.new("name: [")).not_to be_readable
      unsafe = YamlText.new("name: !ruby/object:Object {}\n")
      expect(unsafe).not_to be_readable
      expect(unsafe.data).to be_nil
    end
  end
end
