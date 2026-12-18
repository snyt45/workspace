require_relative "../../spec_helper"
require_relative "../../../test/support/sandbox"

RSpec.part do
  let(:sandbox) { Sandbox.new }
  after { sandbox.cleanup }

  tools = Dir[File.join(__dir__, "..", "*")].select { File.directory?(it) }.map { File.basename(it) } - %w[lib all-tools]

  requirement "どの tool も、-h と --help で使い方を出して成功で終わり、bin/bin のリンク越しでも同じに動く" do
    tools.sort.each do |tool|
      it tool do
        executable = File.join(Sandbox::DOTFILES, "harness/tools", tool, tool)
        link = File.join(Sandbox::DOTFILES, "bin/bin", tool)
        expect(File.readlink(link)).to eq "../../harness/tools/#{tool}/#{tool}"

        [executable, link].product(%w[-h --help]).each do |command, option|
          result = sandbox.run([command, option])
          expect(result.exit_code).to eq(0), "#{command} #{option}: #{result.output}"
          expect(result.stdout).to start_with("#{tool} - "), "#{command} #{option}: #{result.output}"
        end
      end
    end
  end
end
