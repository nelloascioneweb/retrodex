
# ==== QA harness (debug only, emulator) ====
module QA
	DIR = File.join(File.dirname(ENV['RETRODEX_PRELOAD'].to_s), '../qa')
	CFG = (eval(File.read(File.join(DIR, 'cfg.rb'))) rescue {})
	OUT = File.join(DIR, CFG[:game].to_s)
	Dir.mkdir(OUT) unless File.directory?(OUT)
	ORIG = {}
	$RGSS_SCRIPTS.each_with_index { |s, i| ORIG[format('%03d:%s', i, s[1])] = s[3].dup if s.is_a?(Array) && s[3].is_a?(String) }
	def self.log(tag, msg)
		@f ||= {}
		f = (@f[tag] ||= File.new(File.join(OUT, "#{tag}.txt"), CFG[:append] ? 'a' : 'w'))
		f.write(msg.to_s.dup.force_encoding('UTF-8').scrub('?') + "\n"); f.flush
	end
	def self.err(e)
		u = lambda { |x| x.to_s.dup.force_encoding('UTF-8').scrub('?') }
		bt = (e.backtrace || []).map(&u)
		"#{e.class}: #{u[e.message][0, 400].gsub("\n", ' | ')} @ #{((e.is_a?(SystemStackError) ? bt[0, 6] : bt.reject { |l| l =~ /win32_wrap/ }[0, 8])).join(' < ')}"
	end
	def self.hook
		return if $qa_started
		return unless CFG[:scene] || caller_locations(2, 4).any? { |l| l.label.to_s =~ /mainFunctionDebug/ }
		$qa_started = true
		begin
			QA.main
		rescue SystemExit
			raise
		rescue Exception => e
			QA.log('fatal', QA.err(e))
		end
		QA.log('done', 'DONE')
		System.puts('[QA] DONE')
		loop { Graphics.qa_update }
	end
	class << Graphics
		alias_method :qa_update, :update
		def update(*a)
			r = qa_update(*a)
			$qa_pre_frames = ($qa_pre_frames || 0) + 1
			QA.hook
			r
		end
		# Some games (Uranium's Sprite_Resizer) define Graphics.update again
		# while their scripts load, which dropped the hook above: each new
		# definition is wrapped too, under its own name (a game that aliased
		# the previous one still reaches it).
		def singleton_method_added(m)
			return unless m == :update && !$qa_rewrap
			$qa_rewrap = true
			n = ($qa_wraps = ($qa_wraps || 0) + 1)
			singleton_class.send(:alias_method, :"qa_game_update_#{n}", :update)
			define_singleton_method(:update) do |*a|
				r = send(:"qa_game_update_#{n}", *a)
				QA.hook
				r
			end
			$qa_rewrap = false
		end
	end

	# ---- static check of names, with everything loaded ----
	def self.names
		return if @meths
		@meths = {}; @consts = {}
		mods = ObjectSpace.each_object(Module).to_a
		mods.each do |m|
			[m, (m.singleton_class rescue nil)].compact.each do |k|
				(k.instance_methods(false) + k.private_instance_methods(false)).each { |x| @meths[x] = true } rescue nil
			end
			m.constants(false).each { |c| @consts[c] = true } rescue nil
		end
	end
	SAFE = %i[defined? respond_to?]
	# yields [kind, name, line] for each unknown method/constant
	def self.walk(node, guarded = false, &blk)
		return unless node.is_a?(RubyVM::AbstractSyntaxTree::Node)
		ch = node.children
		case node.type
		when :FCALL, :VCALL then blk.call(:m, ch[0], node.first_lineno, guarded) unless @meths[ch[0]]
		when :CALL, :QCALL, :OPCALL
			rc = ch[0]
			if !@meths[ch[1]]
				blk.call(:c, ch[1], node.first_lineno, guarded)
			elsif rc.is_a?(RubyVM::AbstractSyntaxTree::Node) && %i[CONST COLON3].include?(rc.type) && Object.const_defined?(rc.children[0])
				o = Object.const_get(rc.children[0])
				blk.call(:r, "#{rc.children[0]}.#{ch[1]}", node.first_lineno, guarded) if o.is_a?(Module) && !o.respond_to?(ch[1], true)
			end
		when :CONST then blk.call(:k, ch[0], node.first_lineno, guarded) unless @consts[ch[0]]
		when :COLON2 then blk.call(:k, ch[1], node.first_lineno, guarded) if ch[1].is_a?(Symbol) && ch[1] =~ /\A[A-Z]/ && !@consts[ch[1]]
		when :DEFINED then return
		when :RESCUE then guarded = true
		end
		ch.each do |c|
			if c.is_a?(Array) then c.each { |x| walk(x, guarded, &blk) } else walk(c, guarded, &blk) end
		end
	end
	def self.check_source(src, name, tag, seen)
		src = src.dup.force_encoding('UTF-8')
		begin
			ast = RubyVM::AbstractSyntaxTree.parse(src)
		rescue SyntaxError => e
			log(tag, "SYNTAX\t#{name}\t#{e.message.to_s[0, 200].gsub("\n", ' | ')}")
			return
		end
		lines = nil
		walk(ast) do |kind, n, line, guarded|
			lines ||= src.split("\n", -1)
			log(tag, "#{kind}\t#{n}\t#{name}:#{line}\t#{guarded ? 'rescue' : ''}\t#{lines[line - 1].to_s.strip[0, 140]}")
		end
	end
	def self.all_sources
		$RGSS_SCRIPTS.each_with_index { |s, i| yield format('%03d:%s', i, s[1]), s[3] if s.is_a?(Array) && s[3].is_a?(String) }
		(Dir.glob('Data/Scripts/**/*.rb') + Dir.glob('Scripts/**/*.rb')).sort.each { |f| yield f, File.read(f) }
		if File.file?('Data/PluginScripts.rxdata')
			load_data('Data/PluginScripts.rxdata').each do |pl|
				pl[2].each { |s| yield "[#{pl[0]}] #{s[0]}", Zlib::Inflate.inflate(s[1]) }
			end
		end
	end
	def self.part_names
		names
		all_sources { |n, s| check_source(s, n, 'names', nil) }
		log('names_done', 'ok')
	end
	def self.part_events
		names
		seen = {}
		each_event_list do |where, list|
			each_script(list) do |src, kind|
				next if seen[src]
				seen[src] = true
				check_source(src, "#{where} #{kind}", 'events', nil)
			end
		end
		log('events_done', "unici #{seen.size}")
	end
	def self.map_ids
		Dir.children('Data').map { |f| f[/\AMap(\d+)\.rxdata\z/, 1] }.compact.map(&:to_i).sort
	end
	def self.each_event_list
		map_ids.each do |id|
			m = load_data(format('Data/Map%03d.rxdata', id))
			m.events.each do |eid, e|
				e.pages.each_with_index do |pg, i|
					yield format('Map%03d ev%d p%d', id, eid, i + 1), pg.list
					yield format('Map%03d ev%d p%d route', id, eid, i + 1), pg.move_route.list
				end
			end
		end
		load_data('Data/CommonEvents.rxdata').compact.each { |c| yield "CE#{c.id}", c.list }
	end
	def self.each_script(list)
		i = 0
		while i < list.length
			c = list[i]
			case c.code
			when 355
				s = c.parameters[0].to_s + "\n"
				while list[i + 1] && [355, 655].include?(list[i + 1].code)
					i += 1
					s << list[i].parameters[0].to_s << "\n"
				end
				yield s, 'script'
			when 111 then yield c.parameters[1].to_s, 'cond' if c.parameters[0] == 12
			when 45 then yield c.parameters[0].to_s, 'route' if c.parameters[0].is_a?(String)
			when 209 then c.parameters[1].list.each { |x| yield x.parameters[0].to_s, 'route' if x.code == 45 }
			end
			i += 1
		end
	end
	def self.main
		log('info', "ruby #{RUBY_VERSION} frame_rate #{Graphics.frame_rate} #{Graphics.width}x#{Graphics.height}")
		(CFG[:parts] || []).each do |p|
			begin
				send("part_#{p}")
			rescue SystemExit
				raise
			rescue Exception => e
				log('fatal', "#{p}: #{err(e)}")
			end
		end
	end
end
