require "json"

module Evidence
  module JsonFile
    module_function

    def read(file) = JSON.parse(File.read(file, encoding: "UTF-8"))
  end
end
