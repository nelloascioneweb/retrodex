# After win32_wrap.rb, in every part: one of our Viewports that is gone and that
# Ruby has not freed yet. A game that goes through all of them (Sprite_Resizer)
# met it only at times: here, always.
if defined?(RetrodexKeysPage)
	$qa_gone = RetrodexKeysPage.make(Viewport, 0, 0, 10, 10)
	RetrodexKeysPage.set($qa_gone, :dispose)
end
