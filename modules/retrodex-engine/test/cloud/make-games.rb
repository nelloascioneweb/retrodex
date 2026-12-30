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
# "v" says its version in every place where it is looked for (versions-expected.txt), and near misses.
game("#{root}/v", 9, <<~'CODE'.gsub("\n", "\r\n"))
  	GAME_VERSION = "2.0.3" # caffè
  Settings::Version   = 'v1.1'
  if GAME_VERSION == "9.9"
  VERSION = nil
  VERSION = 21
  "VERSION = '3.3'"
CODE
FileUtils.mkdir_p("#{root}/v/Data/Scripts/Zé")
File.binwrite("#{root}/v/Data/Scripts/b.rb", "ESSENTIALS_VERSION = '21.1'\rA_VERSION = \"#{'x' * 200}1\"\n")
File.binwrite("#{root}/v/Data/Scripts/Zé/a.rb", "$versionName='BETA 3.5'")
File.binwrite("#{root}/v/CHANGELOG.txt", "\xEF\xBB\xBFVersion 2.0.4\r\n\tcaff\xC3\xA8\t1.1 \r\nno number\r\n" + "\r\n" * 60 + "8.8")
File.binwrite("#{root}/v/LEGGIMI ITA.txt", "Versione patch: v1.6\nperch\xE9 1.7\n")
File.binwrite("#{root}/v/version", "2.0.0")
File.binwrite("#{root}/v/notes.txt", "7.7")
def letters(text)
  text.bytes.map do |c|
    case c.chr
    when ' ' then 0
    when '.' then 0xAD
    when '0'..'9' then 0xA1 + c - 48
    when 'a'..'z' then 0xD5 + c - 97
    else 0xBB + c - 65
    end
  end
end
rom = ("\x11".b * (3 << 20))
{ 100 => 'Continue v4.1.1', (1 << 20) - 5 => 'Version 1.5', 2 << 20 => 'x4.4', (2 << 20) + 64 => 'v123.4', (2 << 20) + 128 => 'v5' }.each do |at, text|
  bytes = [0xFF, *letters(text), 0xFF].pack('C*')
  rom[at, bytes.size] = bytes
end
File.binwrite("#{root}/v.gba", rom)
