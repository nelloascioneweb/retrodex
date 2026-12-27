# Round of the games for OneShot, which is not made with Essentials: its tools
# (oneshot.rb) take the place of maps, play and saving. Every check is told
# with its name and result alone.
module QA
	class << self
		alias_method :round_log, :log
		def log(tag, msg)
			round_log(tag, msg)
			text = msg.to_s.dup.force_encoding('UTF-8').scrub('?')
			case tag.to_s
			when 'cur' then QARound.note('cur', text)
			when 'gsave'
				QARound.note('step', "#{CFG[:parts][0]} #{$1}: #{$2 == 'ok' ? 'done' : 'FAIL'}") if text =~ /\A([\w .]+):.* (ok|FAIL)\z/m
			when 'errors' then QARound.note('error', "#{CFG[:parts][0]} #{$1}\t#{$2}\t#{$3}\t#{$4}") if text =~ /\A(\S+) EXC ([\w:]+): (.*) @ (.*)\z/m
			when 'fatal' then QARound.note('error', "#{CFG[:parts][0]} stopped\t#{text[/[A-Z]\w*(?:::\w+)*/]}\t\t")
			when 'done' then QARound.note('done', CFG[:parts][0])
			end
		end

		# No picture is kept: only whether there was anything to see.
		def shot(name)
			b = Graphics.snap_to_bitmap
			colors = (0...16).to_a.product((0...12).to_a).map { |x, y| c = b.get_pixel(x * b.width / 16, y * b.height / 12); [c.red.to_i, c.green.to_i, c.blue.to_i] }
			b.dispose
			QARound.note('info', "#{CFG[:parts][0]}: picture #{name} is of one colour") if colors.uniq.length == 1
		end
	end
end
