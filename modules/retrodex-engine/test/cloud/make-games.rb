# Makes the example games of the cloud save tests (no real game involved):
#   ruby make-games.rb <folder>
# "a" and "b" are the same game compressed in two ways; "c" has one line changed.
require 'zlib'
require 'fileutils'
root = ARGV[0]
def game(dir, level, extra = '')
  FileUtils.mkdir_p("#{dir}/Data")
  File.binwrite("#{dir}/Game.ini", "[Game]\r\nLibrary=RGSS104E.dll\r\nScripts=Data\\Scripts.rxdata\r\nTitle=Test\u00e9\r\n")
  codes = ["module A\r\n  X = 1\r\nend\r\n" * 400, "", "# caff\u00e8\n#{extra}", "p 2\n" * 90_000]
  list = codes.each_with_index.map do |c, i|
    name = i.even? ? "Script #{i}".b : "Script #{i}"
    [[70_000_000, 5, -300, 2**31 + 7][i], name, Zlib::Deflate.deflate(c, level).b]
  end
  File.binwrite("#{dir}/Data/Scripts.rxdata", Marshal.dump(list))
end
game("#{root}/a", 9)
game("#{root}/b", 1)
game("#{root}/c", 9, "x = 1\n")
# Loader plus loose scripts (like Reborn).
game("#{root}/d", 9)
FileUtils.mkdir_p("#{root}/d/Scripts/Battle")
File.binwrite("#{root}/d/Scripts/Main.rb", "main\n")
File.binwrite("#{root}/d/Scripts/Battle/ai.rb", "ai\n")
File.binwrite("#{root}/d/Scripts/notes.txt", "ignored")
# Not a normal scripts file.
FileUtils.mkdir_p("#{root}/e/Data")
File.binwrite("#{root}/e/Game.ini", "[Game]\nScripts=Data/Scripts.xvd\n")
File.binwrite("#{root}/e/Data/scripts.XVD", (0..255).to_a.pack('C*') * 50)
# Encrypted archive only.
FileUtils.mkdir_p("#{root}/f")
File.binwrite("#{root}/f/Game.ini", "[Game]\nScripts=Data\\Scripts.rxdata\n")
File.binwrite("#{root}/f/Game.rgssad", (0..255).to_a.pack('C*') * 8000)
