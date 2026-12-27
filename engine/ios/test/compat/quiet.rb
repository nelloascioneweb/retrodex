# What a check of ios_game.sh found, without the game: the log of GitHub is
# public, so no text, picture or file name of a game may be in it.
#
#   ruby quiet.rb <slug> <what ios_game.sh printed> <out/slug>
slug, printed, out = ARGV
read = ->(file) { File.binread(file).force_encoding('UTF-8').scrub('?').lines(chomp: true) }

# "TypeError in 044:TextEntry update": the class and the first places, no message.
def error(text)
  kind = text[/\b[A-Z]\w*(?:::[A-Z]\w*)*(?:Error|Exception|::E[A-Z]+|Stop)\b/] || 'error'
  missing = text[/undefined (?:local variable or )?method [`'][^'\s]+'|uninitialized constant [\w:]+/]
  places = text.scan(/([^\s<>@|]*):\d+:in [`']([^']*)'/).first(3).map { |file, method| "#{file.split('/').last} #{method}" }
  [kind, missing, places.empty? ? nil : "in #{places.join(' < ')}"].compact.join(' ')
end

def counted(title, lines, most = 25)
  return if lines.empty?
  puts "--- #{title}"
  lines.tally.sort_by { |_, n| -n }.first(most).each { |line, n| puts "  #{n} x #{line}" }
end

own = /\A(?:== #{slug} |-- #{slug} \w+: |#{slug}: (?:import failed|opened and left|stopped with an error|stuck|the app closed)|GBA\/DS game)/
crashes = false
read[printed].each do |line|
  crashes = line.include?(': crash reports') if line.start_with?('::group::')
  if line =~ /\A#{slug} (\w+): (CRASH|HANG|time limit) at '?(\w+ ?\d*)/
    puts "#{slug} #{$1}: #{$2} at #{$3}"
  elsif line =~ own || (crashes && !line.start_with?('::'))
    puts line
  elsif line.start_with?('cannot decrypt')
    puts 'cannot decrypt'
  end
end

# game_errors.sh: "... (NoMethodError)" stops the game, unless a finalizer said it.
left = %w[reopen reopen-err].flat_map do |name|
  file = File.join(out, 'shots', "#{name}.txt")
  lines = File.file?(file) ? read[file] : []
  lines.each_index.select { |i| lines[i] =~ /\([A-Z][A-Za-z:]*Error\)\z/ && (i.zero? || !lines[i - 1].include?('Exception in finalizer')) }
    .map { |i| error("#{lines[i][/\w+Error\)\z/]} #{lines[i]} #{lines[i + 1, 6].to_a.grep(/:\d+:in /).join(' ')}") }
end
counted('stopped while opened again', left)

parts = Dir.glob(File.join(out, 'qa', '*', '*.txt')).group_by { |f| File.basename(f) }
files = ->(name) { (parts[name] || []).flat_map(&read) }
counted('battles and menus', files['play.txt'].filter_map { |line|
  tag, status, more = line.split("\t", 3)
  "#{tag}: #{status == 'ERR' ? error(more.to_s) : status}" if %w[ok STOP ERR].include?(status)
}, 60)
counted('errors', files['errors.txt'].map { |line| line =~ / (?:EXC|PRINTEXC|pbChangePlayer) / ? error(line) : 'a message of the game' })
counted('stopped by', files['fatal.txt'].map { |line| error(line) })
%w[data audio images].each do |name|
  bad = files["#{name}.txt"].reject { |line| line.start_with?('#') }
  puts "--- #{name}: #{bad.size} to look at" if parts["#{name}.txt"]
end
counted('saves', files['gsave.txt'].filter_map { |line| line[/\bFAIL\b/] || line[/\bok\b/] })
walk = files['walk.txt'].grep(/\A(?:map \d+|\w* ?copies on map|copies from )|FAIL/)
puts '--- walking', walk.first(12).map { |line| "  #{line[0, 220]}" } unless walk.empty?
# The engine's own line, once a minute: smooth = pictures drawn between two of the game.
%w[play walk].each do |part|
  lines = Dir.glob(File.join(out, 'qa', "std*-#{part}.txt")).flat_map(&read)
  frames = lines.filter_map { |line| line[/\[Retrodex\] frame: ([\w .,:;()]+)/, 1] }
  puts "--- frames, #{part}", frames.first(8).map { |line| "  #{line}" } unless frames.empty?
end
