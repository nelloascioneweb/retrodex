# >>> retrodex-tall-copies (tested by modules/retrodex-engine/test/retrodex_tall_copies_test.rb)
# Some phones' graphics chips (Mali) take pictures up to 16383 pixels, not
# 16384. The engine rounds the picture it copies through up to a power of two,
# so for a copy taller than 8192 it asks for 16384: refused, and nothing is
# copied. Fire Ash cuts its outdoor tileset (20032 high) in columns of 15360:
# roads and buildings were black, characters and small tilesets were fine.
# There, copies of that size are made in parts.
module RetrodexTallCopies
	# The largest power of two within the chip's limit.
	def self.part(max)
		part = 1
		part *= 2 while part * 2 <= max
		part
	end

	# Alias and new method, not prepend: see RetrodexControls.wrap_pictures.
	def self.install(klass = Bitmap)
		max = klass.max_size
		return if part(max) == max || klass.method_defined?(:retrodex_blt)
		klass.const_set(:RETRODEX_PART, part(max))
		klass.class_eval do
			alias_method :retrodex_blt, :blt
			def blt(x, y, source, rect, *opacity)
				w, h = rect.width, rect.height
				part = self.class::RETRODEX_PART
				return retrodex_blt(x, y, source, rect, *opacity) if (h <= part && w <= part) || equal?(source)
				0.step(h - 1, part) do |down|
					0.step(w - 1, part) do |right|
						piece = Rect.new(rect.x + right, rect.y + down, [w - right, part].min, [h - down, part].min)
						retrodex_blt(x + right, y + down, source, piece, *opacity)
					end
				end
				self
			end
		end
		System.puts("[Retrodex] copies over #{part(max)} pixels made in parts (limit #{max})")
	rescue StandardError => e
		System.puts("[Retrodex] tall copies left as they are: #{e.class}: #{e.message}") rescue nil
	end
end
# <<< retrodex-tall-copies
