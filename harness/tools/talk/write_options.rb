module Talk
  WriteOptions = Data.define(:html_file, :replace) do
    def self.parse(args)
      html_file = nil
      replace = false
      args = args.dup
      until args.empty?
        case args.shift
        when "--replace"
          return nil if replace
          replace = true
        when "--html"
          return nil if html_file || args.empty?
          html_file = args.shift
        else
          return nil
        end
      end
      new(html_file:, replace:)
    end
  end
end
