# Our own test: a tileset cut the way Essentials does it.
out = File.open("result.txt", "w")
begin
	if File.exist?("fix.rb")
		eval(File.read("fix.rb"))
		RetrodexTallCopies.install
	end
	src = Bitmap.new("tall")
	step = (Bitmap.max_size / 1024) * 1024
	out.puts "max #{Bitmap.max_size} step #{step} mega #{src.mega?} size #{src.width}x#{src.height}"
	b = Bitmap.new(512, step)
	b.blt(0, 0, src, Rect.new(0, 0, 256, step))
	b.blt(256, 0, src, Rect.new(0, step, 256, src.height - step))
	good = bad = 0
	first = []
	0.step(src.height - 1, 61) do |y|
		[3, 100, 250].each do |x|
			dx, dy = y < step ? [x, y] : [x + 256, y - step]
			p, q = src.get_pixel(x, y), b.get_pixel(dx, dy)
			same = [p.red, p.green, p.blue, p.alpha].map(&:to_i) == [q.red, q.green, q.blue, q.alpha].map(&:to_i)
			same ? good += 1 : bad += 1
			first << "#{x},#{y}: #{[q.red, q.green, q.blue, q.alpha].map(&:to_i)} for #{[p.red, p.green, p.blue, p.alpha].map(&:to_i)}" if !same && first.size < 6
		end
	end
	out.puts "good #{good} bad #{bad}", first
rescue Exception => e
	out.puts "ERROR #{e.class}: #{e.message}", e.backtrace
end
out.close
exit
