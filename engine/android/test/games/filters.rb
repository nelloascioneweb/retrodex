# The picture filters one after the other while the round goes on, as a player
# who changes them in the menu. The name of the one on now is for run.mjs.
# A thread, not Graphics.update: the games write that again in their own ways.
Thread.new do
	at = File.join(File.dirname(ENV['RETRODEX_PRELOAD'].to_s), '../qa/filter.txt')
	%w[smooth lcd crt sharp none].cycle do |name|
		Graphics.retrodex_filter = name
		File.write(at, Graphics.retrodex_filter.to_s)
		sleep 12
	rescue StandardError => e
		QARound.error('changing the filter', e)
		break
	end
end
