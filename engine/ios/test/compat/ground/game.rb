# ruby game.rb game.json [map ids]: walks the game's widest maps with its own code and with ours, and compares every frame.
# game.json: data (folder of Map*.rxdata), graphics, scripts, and what bench.rb takes (before, args, size, rate).
require "json"; require "tmpdir"; require_relative "rgss"
cfg = JSON.parse(File.read(ARGV[0]))
cfg["tilesets"] ||= Dir["#{cfg["data"]}/Tilesets.*"].first
sets = Marshal.load(File.binread(cfg["tilesets"]))
maps = Dir["#{cfg["data"]}/Map[0-9]*.rxdata"].map do |f|
  m = Marshal.load(File.binread(f)); t = sets[m.tileset_id]; d = m.data
  next if !t || t.tileset_name.to_s.empty?
  auto = still = 0
  (0...d.zsize).each { |z| (0...d.ysize).each { |y| (0...d.xsize).each { |x|
    id = d[x, y, z] or next
    auto += 1 if id.between?(48, 383)
    still += 1 if t.terrain_tags && [6, 16].include?(t.terrain_tags[id]) } } }
  { id: f[/\d+(?=\.rxdata)/].to_i, file: f, w: d.xsize, h: d.ysize, auto: auto, still: still }
end.compact
small, big = maps.partition { |m| m[:w] <= 100 && m[:h] <= 100 }
pick = ARGV[1..].map { |i| maps.find { |m| m[:id] == i.to_i } }
if pick.empty?
  pick = [big.max_by { |m| m[:w] }, big.max_by { |m| m[:w] * m[:h] }, big.max_by { |m| m[:auto] }, big.max_by { |m| m[:still] },
          small.max_by { |m| m[:auto] }, small.max_by { |m| m[:still] }, small.max_by { |m| m[:w] * m[:h] }].compact.uniq
end
puts "#{maps.size} maps, #{big.size} over 100 tiles"
queue = Queue.new; pick.each { |m| queue << m }
Dir.mktmpdir do |tmp|
  Array.new((ENV["JOBS"] || 2).to_i) { Thread.new {
    while (m = (queue.pop(true) rescue nil))
      j = "#{tmp}/#{m[:id]}.json"
      File.write(j, JSON.dump(cfg.merge("map" => m[:file], "steps" => cfg["steps"] || 120)))
      said, frames = %w[orig new].map { |mode| Thread.new {
        o, e, = Open3.capture3("ruby", File.join(__dir__, "bench.rb"), mode, j); [e, o.lines] } }.map(&:value).transpose
      off = frames[0].zip(frames[1]).each_index.reject { |i| frames[0][i] == frames[1][i] }
      ok = frames[0].size > 100 && frames[0].size == frames[1].size && off.empty?
      puts "#{ok ? "same" : "DIFFERENT"} map #{m[:id]} #{m[:w]}x#{m[:h]} autotiles #{m[:auto]} still water #{m[:still]}: #{off.size} of #{frames[0].size}/#{frames[1].size} #{off.first(5)}",
           said.map { |e| "   " + (ok ? e.lines.last(1) : e.lines.grep_v(/bench.rb:\d+:in/).first(6)).join("   ") }, ("   not ours!" unless said[1].include?("a row at a time"))
    end } }.each(&:join)
end
