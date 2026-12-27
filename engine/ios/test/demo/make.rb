# Packs game.rb as an RPG Maker XP game, the one attached for the App Store
# review. Usage: ruby make.rb <output folder>
require 'zlib'
require 'fileutils'

out = ARGV[0] or abort 'usage: make.rb <folder>'
FileUtils.mkdir_p(File.join(out, 'Data'))
File.write(File.join(out, 'Game.ini'), <<~INI.gsub("\n", "\r\n"))
  [Game]
  Library=RGSS104E.dll
  Scripts=Data\\Scripts.rxdata
  Title=Three Lanterns
  RTP1=
  RTP2=
  RTP3=
INI
File.write(File.join(out, 'README.txt'), "Three Lanterns, a small demo game for Retrodex.\nOriginal work, GNU GPL v3. https://github.com/nelloascioneweb/retrodex\n")
source = File.read(File.join(__dir__, 'game.rb'), encoding: 'UTF-8')
File.binwrite(File.join(out, 'Data', 'Scripts.rxdata'), Marshal.dump([[1, 'Main', Zlib::Deflate.deflate(source)]]))
puts "Three Lanterns written to #{out}"
