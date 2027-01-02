# Retrodex: Win32API emulation for Android.
# Loaded before every game through mkxp-z's preloadScript (see engine patch
# 0003 and MainActivity). Based on mkxp-z's scripts/preload/win32_wrap.rb
# (CC0, Ancurio and Splendide Imaginarius), unchanged below the marker, plus a
# small addition at the end.
# >>> retrodex-reload (tested by modules/retrodex-engine/test/retrodex_reload_test.rb)
# On iPhone every game runs in the same Ruby (engine patch 0105): after a game
# its constants and method changes are undone, but a module prepended to a
# core class (File, Kernel, Marshal...) cannot be removed. The next game would
# still run the previous game's hooks, and aliasing File.read again on top of
# the old hook made the second game stop with "stack level too deep". Here the
# methods of every prepended module whose constant is gone are removed, so the
# module does nothing any more. On Android each game has its own Ruby: nothing
# is stale and nothing changes.
module RetrodexReload
	def self.stale?(m)
		n = m.name
		return false if n.nil? || n.start_with?('#<')
		!Object.const_get(n).equal?(m)
	rescue NameError
		true
	end

	def self.clean
		done = {}
		ObjectSpace.each_object(Module) do |k|
			[k, (k.singleton_class rescue nil)].compact.each do |c|
				anc = c.ancestors
				i = anc.index(c) or next
				anc[0...i].each do |m|
					next if done[m] || !stale?(m)
					done[m] = true
					(m.instance_methods(false) + m.private_instance_methods(false) +
					 m.protected_instance_methods(false)).each { |x| m.send(:remove_method, x) rescue nil }
				end
			end
		end
		done.size
	end

	# The rest of what a game leaves in Ruby, when another one ran before this
	# (base = the engine's $__retrodex_base; on Android there is none):
	# - instance and class variables of Ruby's own classes. Essentials marks
	#   there what it has done: "if !@oldloadAliased; alias oldload load".
	#   The alias was undone and the mark was not, so the next game had no
	#   oldload (Re:Union, then Opalo: Nello's iPad, 26/12);
	# - global variables: the engine sets them to nil, but defined?($mouse) is
	#   still true ("defined?($mouse) && $mouse.leftClick?"). Sharing the name
	#   with one never used makes it undefined again;
	# - values kept in the thread, which is the same for every game.
	def self.vars(o)
		[o.instance_variables, (o.is_a?(Module) && !o.singleton_class? ? o.class_variables(false) : [])]
	end

	def self.owners(base)
		base[:mods].keys.flat_map { |m| [m, m.singleton_class] } << TOPLEVEL_BINDING.receiver
	end

	def self.forget(base)
		return 0 unless base.is_a?(Hash) && base[:mods].is_a?(Hash)
		count = 0
		marks = base[:retrodex_marks]
		owners(base).each do |o|
			ivars, cvars = vars(o)
			# Not recorded yet: a correction that arrived between two games. Ruby's
			# own classes have no variable that is just true.
			known = marks ? (marks[o] || [[], []]) : [ivars.reject { |v| o.instance_variable_get(v) == true }, cvars]
			(ivars - known[0]).each { |v| (o.remove_instance_variable(v); count += 1) rescue nil }
			(cvars - known[1]).each { |v| (o.remove_class_variable(v); count += 1) rescue nil }
		end
		base[:retrodex_marks] ||= {}.compare_by_identity.tap { |h| owners(base).each { |o| h[o] = vars(o) } }
		(global_variables - base[:globals]).each do |g|
			next if g.to_s.start_with?('$__retrodex') || !eval(g.to_s).nil?
			base[:retrodex_gone] = base[:retrodex_gone].to_i + 1
			(eval("alias #{g} $__retrodex_gone_#{base[:retrodex_gone]}"); count += 1) rescue nil
		end
		Thread.current.keys.each { |k| Thread.current[k] = nil if k.to_s.start_with?('retrodex_') }
		count
	end
end
# A game that watches a global variable (trace_var, see RetrodexSolar::BUGS)
# leaves its watcher behind too, and it would run in the next game.
global_variables.each { |g| untrace_var(g) rescue nil }
begin
	n = RetrodexReload.clean
	System.puts("[Retrodex] hooks of the previous game switched off: #{n}") if n > 0 && defined?(System)
rescue Exception
end
begin
	n = RetrodexReload.forget($__retrodex_base)
	System.puts("[Retrodex] variables of the previous game forgotten: #{n}") if n > 0 && defined?(System)
rescue Exception => e
	System.puts("[Retrodex] the previous game's variables stay: #{e.class}: #{e.message}") if defined?(System)
end
# <<< retrodex-reload

# >>> retrodex-no-trace (tested by modules/retrodex-engine/test/retrodex_no_trace_test.rb)
# When an error stops the game, the engine shows its message with the first line
# of its backtrace. NoMemoryError has no backtrace, and sometimes
# SystemStackError does not either: the engine then crashed instead of showing
# "failed to allocate memory" (engine patch 0016 corrects it). Here these errors
# answer with an invented line, but only to the engine, which asks when no Ruby
# code is running any more: Ruby itself (which records the real backtrace only if
# there is none yet) and a game that rescues the error see what they always saw.
# (caller_locations, not caller: from the engine Ruby 3.1 answers caller(1) with
# this very method.)
module RetrodexNoTrace
	def backtrace
		super || ((caller_locations(1) || []).empty? ? ["(unknown):0:in `(unknown)'"] : nil)
	end
end
[NoMemoryError, SystemStackError].each { |k| k.prepend(RetrodexNoTrace) }
# <<< retrodex-no-trace

# >>> retrodex-quit-signal (tested by modules/retrodex-engine/test/retrodex_quit_signal_test.rb)
# When an app does not answer for 5 seconds Android sends SIGQUIT to ask it
# what it is doing, and lets the player wait. Ruby takes the signal as an order
# to stop: the game closed, with what was not saved, at a moment that was only slow.
begin
	Signal.trap('QUIT', 'IGNORE')
rescue ArgumentError
	# Not there on Windows.
end
# <<< retrodex-quit-signal

# ---- win32_wrap.rb ----
# win32_wrap.rb
# Author: Ancurio (2014)
# https://github.com/Ancurio/mkxp/issues/73
# https://pastebin.com/zXW1hdrx

# Creative Commons CC0: To the extent possible under law, Ancurio has waived
# all copyright and related or neighboring rights to win32_wrap.rb.
# https://creativecommons.org/publicdomain/zero/1.0/

# Edits by Splendide Imaginarius (2023-2024) also CC0.

# This preload script provides a subset of Win32API in a cross-platform way, so
# you can play Win32API-based games on Linux and macOS.

# To tweak behavior, you can set the following Win32API class constants in an
# earlier preload script (these are usually only helpful for debugging):
#
# NATIVE_ON_WINDOWS=false
# TOLERATE_ERRORS=false
# LOG_NATIVE=true

module Scancodes
	SDL = { :UNKNOWN => 0x00,
		:A => 0x04, :B => 0x05, :C => 0x06, :D => 0x07,
		:E => 0x08, :F => 0x09, :G => 0x0A, :H => 0x0B,
		:I => 0x0C, :J => 0x0D, :K => 0x0E, :L => 0x0F,
		:M => 0x10, :N => 0x11, :O => 0x12, :P => 0x13,
		:Q => 0x14, :R => 0x15, :S => 0x16, :T => 0x17,
		:U => 0x18, :V => 0x19, :W => 0x1A, :X => 0x1B,
		:Y => 0x1C, :Z => 0x1D, :N1 => 0x1E, :N2 => 0x1F,
		:N3 => 0x20, :N4 => 0x21, :N5 => 0x22, :N6 => 0x23,
		:N7 => 0x24, :N8 => 0x25, :N9 => 0x26, :N0 => 0x27,
		:RETURN => 0x28, :ESCAPE => 0x29, :BACKSPACE => 0x2A, :TAB => 0x2B,
		:SPACE => 0x2C, :MINUS => 0x2D, :EQUALS => 0x2E, :LEFTBRACKET => 0x2F,
		:RIGHTBRACKET => 0x30, :BACKSLASH => 0x31, :NONUSHASH => 0x32, :SEMICOLON => 0x33,
		:APOSTROPHE => 0x34, :GRAVE => 0x35, :COMMA => 0x36, :PERIOD => 0x37,
		:SLASH => 0x38, :CAPSLOCK => 0x39, :F1 => 0x3A, :F2 => 0x3B,
		:F3 => 0x3C, :F4 => 0x3D, :F5 => 0x3E, :F6 => 0x3F,
		:F7 => 0x40, :F8 => 0x41, :F9 => 0x42, :F10 => 0x43,
		:F11 => 0x44, :F12 => 0x45, :PRINTSCREEN => 0x46, :SCROLLLOCK => 0x47,
		:PAUSE => 0x48, :INSERT => 0x49, :HOME => 0x4A, :PAGEUP => 0x4B,
		:DELETE => 0x4C, :END => 0x4D, :PAGEDOWN => 0x4E, :RIGHT => 0x4F,
		:LEFT => 0x50, :DOWN => 0x51, :UP => 0x52, :NUMLOCKCLEAR => 0x53,
		:KP_DIVIDE => 0x54, :KP_MULTIPLY => 0x55, :KP_MINUS => 0x56, :KP_PLUS => 0x57,
		:KP_ENTER => 0x58, :KP_1 => 0x59, :KP_2 => 0x5A, :KP_3 => 0x5B,
		:KP_4 => 0x5C, :KP_5 => 0x5D, :KP_6 => 0x5E, :KP_7 => 0x5F,
		:KP_8 => 0x60, :KP_9 => 0x61, :KP_0 => 0x62, :KP_PERIOD => 0x63,
		:NONUSBACKSLASH => 0x64, :APPLICATION => 0x65, :POWER => 0x66, :KP_EQUALS => 0x67,
		:F13 => 0x68, :F14 => 0x69, :F15 => 0x6A, :F16 => 0x6B,
		:F17 => 0x6C, :F18 => 0x6D, :F19 => 0x6E, :F20 => 0x6F,
		:F21 => 0x70, :F22 => 0x71, :F23 => 0x72, :F24 => 0x73,
		:EXECUTE => 0x74, :HELP => 0x75, :MENU => 0x76, :SELECT => 0x77,
		:STOP => 0x78, :AGAIN => 0x79, :UNDO => 0x7A, :CUT => 0x7B,
		:COPY => 0x7C, :PASTE => 0x7D, :FIND => 0x7E, :MUTE => 0x7F,
		:VOLUMEUP => 0x80, :VOLUMEDOWN => 0x81, :LOCKINGCAPSLOCK => 0x82, :LOCKINGNUMLOCK => 0x83,
		:LOCKINGSCROLLLOCK => 0x84, :KP_COMMA => 0x85, :KP_EQUALSAS400 => 0x86, :INTERNATIONAL1 => 0x87,
		:INTERNATIONAL2 => 0x88, :INTERNATIONAL3 => 0x89, :INTERNATIONAL4 => 0x8A, :INTERNATIONAL5 => 0x8B,
		:INTERNATIONAL6 => 0x8C, :INTERNATIONAL7 => 0x8D, :INTERNATIONAL8 => 0x8E, :INTERNATIONAL9 => 0x8F,
		:LANG1 => 0x90, :LANG2 => 0x91, :LANG3 => 0x92, :LANG4 => 0x93,
		:LANG5 => 0x94, :LANG6 => 0x95, :LANG7 => 0x96, :LANG8 => 0x97,
		:LANG9 => 0x98, :ALTERASE => 0x99, :SYSREQ => 0x9A, :CANCEL => 0x9B,
		:CLEAR => 0x9C, :PRIOR => 0x9D, :RETURN2 => 0x9E, :SEPARATOR => 0x9F,
		:OUT => 0xA0, :OPER => 0xA1, :CLEARAGAIN => 0xA2, :CRSEL => 0xA3,
		:EXSEL => 0xA4, :KP_00 => 0xB0, :KP_000 => 0xB1, :THOUSANDSSEPARATOR => 0xB2,
		:DECIMALSEPARATOR => 0xB3, :CURRENCYUNIT => 0xB4, :CURRENCYSUBUNIT => 0xB5, :KP_LEFTPAREN => 0xB6,
		:KP_RIGHTPAREN => 0xB7, :KP_LEFTBRACE => 0xB8, :KP_RIGHTBRACE => 0xB9, :KP_TAB => 0xBA,
		:KP_BACKSPACE => 0xBB, :KP_A => 0xBC, :KP_B => 0xBD, :KP_C => 0xBE,
		:KP_D => 0xBF, :KP_E => 0xC0, :KP_F => 0xC1, :KP_XOR => 0xC2,
		:KP_POWER => 0xC3, :KP_PERCENT => 0xC4, :KP_LESS => 0xC5, :KP_GREATER => 0xC6,
		:KP_AMPERSAND => 0xC7, :KP_DBLAMPERSAND => 0xC8, :KP_VERTICALBAR => 0xC9, :KP_DBLVERTICALBAR => 0xCA,
		:KP_COLON => 0xCB, :KP_HASH => 0xCC, :KP_SPACE => 0xCD, :KP_AT => 0xCE,
		:KP_EXCLAM => 0xCF, :KP_MEMSTORE => 0xD0, :KP_MEMRECALL => 0xD1, :KP_MEMCLEAR => 0xD2,
		:KP_MEMADD => 0xD3, :KP_MEMSUBTRACT => 0xD4, :KP_MEMMULTIPLY => 0xD5, :KP_MEMDIVIDE => 0xD6,
		:KP_PLUSMINUS => 0xD7, :KP_CLEAR => 0xD8, :KP_CLEARENTRY => 0xD9, :KP_BINARY => 0xDA,
		:KP_OCTAL => 0xDB, :KP_DECIMAL => 0xDC, :KP_HEXADECIMAL => 0xDD, :LCTRL => 0xE0,
		:LSHIFT => 0xE1, :LALT => 0xE2, :LGUI => 0xE3, :RCTRL => 0xE4,
		:RSHIFT => 0xE5, :RALT => 0xE6, :RGUI => 0xE7, :MODE => 0x101,
		:AUDIONEXT => 0x102, :AUDIOPREV => 0x103, :AUDIOSTOP => 0x104, :AUDIOPLAY => 0x105,
		:AUDIOMUTE => 0x106, :MEDIASELECT => 0x107, :WWW => 0x108, :MAIL => 0x109,
		:CALCULATOR => 0x10A, :COMPUTER => 0x10B, :AC_SEARCH => 0x10C, :AC_HOME => 0x10D,
		:AC_BACK => 0x10E, :AC_FORWARD => 0x10F, :AC_STOP => 0x110, :AC_REFRESH => 0x111,
		:AC_BOOKMARKS => 0x112, :BRIGHTNESSDOWN => 0x113, :BRIGHTNESSUP => 0x114, :DISPLAYSWITCH => 0x115,
		:KBDILLUMTOGGLE => 0x116, :KBDILLUMDOWN => 0x117, :KBDILLUMUP => 0x118, :EJECT => 0x119,
		:SLEEP => 0x11A, :APP1 => 0x11B, :APP2 => 0x11C
	}

	SDL.default = SDL[:UNKNOWN]

	WIN32 = {
		:LBUTTON => 0x01, :RBUTTON => 0x02, :MBUTTON => 0x04,

		:BACK => 0x08, :TAB => 0x09, :RETURN => 0x0D, :SHIFT => 0x10,
		:CONTROL => 0x11, :MENU => 0x12, :PAUSE => 0x13, :CAPITAL => 0x14,
		:ESCAPE => 0x1B, :SPACE => 0x20, :PRIOR => 0x21, :NEXT => 0x22,
		:END => 0x23, :HOME => 0x24, :LEFT => 0x25, :UP => 0x26,
		:RIGHT => 0x27, :DOWN => 0x28, :PRINT => 0x2A, :INSERT => 0x2D,
		:DELETE => 0x2E,

		:N0 => 0x30, :N1 => 0x31, :N2 => 0x32, :N3 => 0x33,
		:N4 => 0x34, :N5 => 0x35, :N6 => 0x36, :N7 => 0x37, :N8 => 0x38,
		:N9 => 0x39,

		:A => 0x41, :B => 0x42, :C => 0x43, :D => 0x44, :E => 0x45, :F => 0x46,
		:G => 0x47, :H => 0x48, :I => 0x49, :J => 0x4A, :K => 0x4B, :L => 0x4C,
		:M => 0x4D, :N => 0x4E, :O => 0x4F, :P => 0x50, :Q => 0x51, :R => 0x52,
		:S => 0x53, :T => 0x54, :U => 0x55, :V => 0x56, :W => 0x57, :X => 0x58,
		:Y => 0x59, :Z => 0x5A,

		:LWIN => 0x5B, :RWIN => 0x5C,

		:NUMPAD0 => 0x60, :NUMPAD1 => 0x61, :NUMPAD2 => 0x62, :NUMPAD3 => 0x63,
		:NUMPAD4 => 0x64, :NUMPAD5 => 0x65, :NUMPAD6 => 0x66, :NUMPAD7 => 0x67,
		:NUMPAD8 => 0x68, :NUMPAD9 => 0x69,
		:MULTIPLY => 0x6A, :ADD => 0x6B, :SEPARATOR => 0x6C, :SUBSTRACT => 0x6D,
		:DECIMAL => 0x6E, :DIVIDE => 0x6F,

		:F1 => 0x70, :F2 => 0x71, :F3 => 0x72, :F4 => 0x73,
		:F5 => 0x74, :F6 => 0x75, :F7 => 0x76, :F8 => 0x77,
		:F9 => 0x78, :F10 => 0x79, :F11 => 0x7A, :F12 => 0x7B,
		:F13 => 0x7C, :F14 => 0x7D, :F15 => 0x7E, :F16 => 0x7F,
		:F17 => 0x80, :F18 => 0x81, :F19 => 0x82, :F20 => 0x83,
		:F21 => 0x84, :F22 => 0x85, :F23 => 0x86, :F24 => 0x87,

		:NUMLOCK => 0x90, :SCROLL => 0x91,
		:LSHIFT => 0xA0, :RSHIFT => 0xA1, :LCONTROL => 0xA2, :RCONTROL => 0xA3,
		:LMENU => 0xA4, :RMENU => 0xA5,
		
		:OEM_1 => 0xBA,
		:OEM_PLUS => 0xBB, :OEM_COMMA => 0xBC, :OEM_MINUS => 0xBD, :OEM_PERIOD => 0xBE,
		:OEM_2 => 0xBF, :OEM_3 => 0xC0, :OEM_4 => 0xDB, :OEM_5 => 0xDC,
		:OEM_6 => 0xDD, :OEM_7 => 0xDE
	}

	WIN32INV = WIN32.invert

	WIN2SDL = {
		:BACK => :BACKSPACE,
		:CAPITAL => :CAPSLOCK,
		:PRIOR => :PAGEUP, :NEXT => :PAGEDOWN,
		:PRINT => :PRINTSCREEN,

		:LWIN => :LGUI, :RWIN => :RGUI,

		:NUMPAD0 => :KP_0, :NUMPAD1 => :KP_1, :NUMPAD2 => :KP_2, :NUMPAD3 => :KP_3,
		:NUMPAD4 => :KP_4, :NUMPAD5 => :KP_5, :NUMPAD6 => :KP_6, :NUMPAD7 => :KP_7,
		:NUMPAD8 => :KP_8, :NUMPAD9 => :KP_9,
		:MULTIPLY => :KP_MULTIPLY, :ADD => :KP_PLUS, :SUBSTRACT => :KP_MINUS,
		:DECIMAL => :KP_DECIMAL, :DIVIDE => :KP_DIVIDE,

		:NUMLOCK => :NUMLOCKCLEAR, :SCROLL => :SCROLLLOCK,
		:LCONTROL => :LCTRL, :RCONTROL => :RCTRL,
		:LMENU => :LALT, :RMENU => :RALT,
		
		# These are OEM and can vary by country
		# Values taken from Joiplay's src/input.cpp
		:OEM_1 => :SEMICOLON,
		:OEM_PLUS => :EQUALS, :OEM_COMMA => :COMMA, :OEM_MINUS => :MINUS, :OEM_PERIOD => :PERIOD,
		:OEM_2 => :SLASH, :OEM_3 => :GRAVE, :OEM_4 => :LEFTBRACKET, :OEM_5 => :BACKSLASH,
		:OEM_6 => :RIGHTBRACKET, :OEM_7 => :APOSTROPHE
	}

	WIN2SDL.default = :UNKNOWN
end

$win32KeyStates = nil

# >>> retrodex-shape
# Retrodex: with the phone upright (Settings, "Games screen") the app gives the
# picture a place of its own shape, which the player can move: the app reads
# here how wide and high the game draws. Told again when the game changes it.
module RetrodexShape
	NAME = 'RETRODEX_SIZE'

	def self.say
		ENV[NAME] = "#{Graphics.width}x#{Graphics.height}"
	rescue Exception
		nil
	end

	def self.run
		ENV.delete(NAME) # the game before, on iPhone
		return unless defined?(Graphics) && Graphics.respond_to?(:resize_screen)
		# An alias, not a prepended module: see RetrodexPC.watch_window.
		class << Graphics
			alias_method(:retrodex_resize_screen_before_shape, :resize_screen)
			def resize_screen(width, height)
				retrodex_resize_screen_before_shape(width, height).tap { RetrodexShape.say }
			end
		end
		say
	end
end
RetrodexShape.run unless $RETRODEX_DESKTOP
# <<< retrodex-shape

# Retrodex: old Essentials (e.g. Opalo) draws a 512x384 game scaled by
# $ResizeFactor and on Windows resizes the window to match. Here the window
# is the phone screen and the engine keeps 640x480, so the picture sat in the
# top-left corner. Make the game's own screen size match what it draws.
module RetrodexScreen
	WIDTH = Graphics.method(:width)
	HEIGHT = Graphics.method(:height)
	RESIZE = Graphics.method(:resize_screen)
	@last = nil

	# The size the game draws at; Essentials 18 (This Gym of Mine) calls it
	# SCREEN_WIDTH.
	def self.nominal
		[%i[DEFAULTSCREENWIDTH DEFAULTSCREENHEIGHT], %i[SCREEN_WIDTH SCREEN_HEIGHT]].each do |names|
			return names.map { |n| Object.const_get(n) } if names.all? { |n| Object.const_defined?(n) }
		end
		nil
	end

	def self.fit
		return if @off
		return unless $ResizeFactor.is_a?(Numeric) && (width, height = nominal)
		key = [$ResizeFactor, $ResizeOffsetX, $ResizeOffsetY]
		return if key == @last
		@last = key
		w = ((width + 2 * $ResizeOffsetX.to_f) * $ResizeFactor).round
		h = ((height + 2 * $ResizeOffsetY.to_f) * $ResizeFactor).round
		return if w < 160 || h < 120 || (w == WIDTH.call && h == HEIGHT.call)
		RESIZE.call(w, h)
		# RESIZE is older than the Windows app's own resize_screen.
		RetrodexPC.fit if $RETRODEX_DESKTOP
		System.puts("[Retrodex] screen size #{w}x#{h}") rescue nil
	rescue Exception => e
		@off = true
		System.puts("[Retrodex] screen size not set: #{e.class}: #{e.message}") rescue nil
	end
end

module Graphics
	class << self
		alias_method(:win32wrap_update, :update)
		def update
			RetrodexScreen.fit
			win32wrap_update
			$win32KeyStates = nil
			$retrodex_frames_without_input += 1
			RetrodexOldPresses.frame
		end
	end
end

# Retrodex: on Windows, GetAsyncKeyState reads the keyboard whatever the game
# does. Here the key states only change in the engine's Input.update, and
# some games (e.g. Opalo) replace Input.update with their own, built on
# GetAsyncKeyState, without calling the engine's: keys would never change.
# When the engine's update has not run for a few frames, run it here.
$retrodex_frames_without_input = 0
module Input
	class << self
		alias_method(:retrodex_native_update, :update)
		def update
			$retrodex_frames_without_input = 0
			$win32KeyStates = nil
			RetrodexOldPresses.update
		end
	end
end

# >>> retrodex-old-presses (tested by modules/retrodex-engine/test/retrodex_old_presses_test.rb)
# The engine keeps the presses made between two Input.update and hands them
# over later, one after the other, so that a quick tap is never lost. But while
# a game plays an animation without reading the buttons (Xenoverse: half a
# second while the battle menu opens, more on a slow phone), those are presses
# that on Windows it never sees: here two of them, made to go on with the
# messages, chose Fight and then the move as soon as the menus were ready. After
# such a pause only the buttons still held down count.
module RetrodexOldPresses
	FRAMES = 3 # pictures without reading the buttons; fewer is a quick tap to keep
	MOST = 600 # the engine keeps at most 255 presses of a key
	BUTTONS = [2, 4, 6, 8, *11..18, *21..29].freeze
	@unread = 0
	@due = []

	class << self
		def frame
			@unread += 1
		end

		def update
			pause = @unread > FRAMES
			@unread = 0
			@due = [] unless @due.empty?
			Input.retrodex_native_update
			drop if pause
		end

		# A press that is over goes up at the next update, a held one stays down:
		# when nothing changes any more only the held ones are left. They were new
		# at the first update, and for the game they still are.
		def drop
			now = Input.raw_key_states
			return if now.none? { |k| k && k != 0 }
			fresh = BUTTONS.select { |b| Input.retrodex_native_trigger?(b) }
			MOST.times do
				before = now
				Input.retrodex_native_update
				break if (now = Input.raw_key_states) == before
			end
			@due = fresh.select { |b| Input.retrodex_native_press?(b) }
		end

		def due?(button)
			return false if @due.empty?
			button = Input.const_get(button) if button.is_a?(Symbol) && Input.const_defined?(button)
			@due.include?(button)
		end
	end
end

module Input
	class << self
		alias_method(:retrodex_native_press?, :press?)
		alias_method(:retrodex_native_trigger?, :trigger?)
		def trigger?(button)
			RetrodexOldPresses.due?(button) || retrodex_native_trigger?(button)
		end

		alias_method(:retrodex_native_repeat?, :repeat?)
		def repeat?(button)
			RetrodexOldPresses.due?(button) || retrodex_native_repeat?(button)
		end
	end
end
# <<< retrodex-old-presses

# Windows app: the engine only collects typed letters while Input.text_input is
# on, and some games read them (Input.gets) without ever turning it on: in
# Pokemon Z the player's name could not be typed. Reading turns it on, and it
# goes off again when the game stops reading. Phones: the letter grid.
# Aliases and not prepend: games alias Input.update themselves.
if $RETRODEX_DESKTOP && Input.respond_to?(:gets) && Input.respond_to?(:text_input=)
	module Input
		class << self
			alias_method(:retrodex_native_gets, :gets)
			def gets
				$retrodex_updates_without_gets = 0
				unless text_input
					self.text_input = true
					$retrodex_text_on = true
				end
				retrodex_native_gets
			end

			alias_method(:retrodex_update_before_text, :update)
			def update
				retrodex_update_before_text
				return unless $retrodex_text_on
				$retrodex_updates_without_gets += 1
				return if $retrodex_updates_without_gets < 20
				$retrodex_text_on = false
				self.text_input = false
			end
		end
	end
end

# >>> retrodex-typing (tested by modules/retrodex-engine/test/retrodex_typing_test.rb)
# iPhone and iPad: games ask for the keyboard again on every frame while a name
# is typed (Xenoverse), and each time the engine throws away the letters the
# game has not read yet: some were lost. An open keyboard is left alone; when
# the player closes it, text_input goes off by itself and the next frame opens
# it again. Android keeps the engine's way: there it can be hidden and still on.
if RUBY_PLATFORM =~ /darwin/ && !$RETRODEX_DESKTOP && Input.respond_to?(:text_input=)
	module Input
		class << self
			alias_method(:retrodex_native_text_input=, :text_input=)
			def text_input=(on)
				self.retrodex_native_text_input = on unless on && text_input
			end
		end
	end
end
# <<< retrodex-typing

# The engine's own press?, kept for the mouse buttons below: games that
# redefine Input.press? on top of GetAsyncKeyState would otherwise recurse.
RETRODEX_NATIVE_PRESS = Input.method(:press?)

def get_raw_keystates
	if $win32KeyStates == nil
		RetrodexOldPresses.update if $retrodex_frames_without_input > 3
		$win32KeyStates = Input.raw_key_states
	end

	return $win32KeyStates
end

# The computer app: a controller plays with the phone's buttons. The engine makes
# it press the keys that the phone's buttons send (engine/windows/patches,
# 0206), so here only the texts and the typed names need to know about it.
module RetrodexPad
	def self.connected?
		Input::Controller.connected? ? true : false
	rescue StandardError, NameError
		false
	end

	# A new press of a button by its SDL name (:A, :B...), never a typed letter.
	def self.trigger?(button)
		connected? && Input::Controller.triggerex?(button)
	end
end

def common_keystate(vkey)
	vkey_name = Scancodes::WIN32INV[vkey]

	states = get_raw_keystates
	pressed = false

	if vkey_name == :LBUTTON
		pressed = RETRODEX_NATIVE_PRESS.call(Input::MOUSELEFT)
	elsif vkey_name == :RBUTTON
		pressed = RETRODEX_NATIVE_PRESS.call(Input::MOUSERIGHT)
	elsif vkey_name == :MBUTTON
		pressed = RETRODEX_NATIVE_PRESS.call(Input::MOUSEMIDDLE)
	elsif vkey_name == :SHIFT
		pressed = double_state(states, :LSHIFT, :RSHIFT)
	elsif vkey_name == :MENU
		pressed = double_state(states, :LALT, :RALT)
		# Phone Y (sends D) is the turbo key (Alt) where Retrodex asks for it.
		pressed ||= common_keystate(0x44) == 1 if $RETRODEX_Y_IS_ALT
	elsif vkey_name == :CONTROL
		pressed = double_state(states, :LCTRL, :RCTRL)
	else
		scan = nil
		if Scancodes::SDL.key?(vkey_name)
			scan = vkey_name
		else
			scan = Scancodes::WIN2SDL[vkey_name]
		end

		pressed = state_pressed(states, scan)
	end

	pressed = false if pressed && RetrodexSpeed.takes?(vkey)
	return pressed ? 1 : 0
end

def memcpy_string(dst, src)
	i = 0
	src.each_byte do |b|
		dst.setbyte(i, b)
		i += 1
	end
end

def state_pressed(states, sdl_scan)
	return states[Scancodes::SDL[sdl_scan]]
end

def double_state(states, left, right)
	return state_pressed(states, left) || state_pressed(states, right)
end

module Win32API_Impl
	module User32
		class Keybd_event
			Seq = [
				[0xA4, 0, 0, 0],
				[0xD, 0, 0, 0],
				[0xD, 0, 2, 0],
				[0xA4, 0, 2, 0]]
			Seq2 = [
				[0x12, 0, 0, 0],
				[0xD, 0, 0, 0],
				[0xD, 0, 2, 0],
				[0x12, 0, 2, 0]]
			def initialize
				@index = 0
			end
			def call(args)
				seq = [args[0], args[1], args[2], args[3]]

				if seq == Seq[@index] or seq == Seq2[@index]
					@index += 1
				else
					@index = 0
				end

				if @index == 4
					@index = 0
					Graphics.fullscreen = !Graphics.fullscreen
				end
			end
		end

		class GetKeyState
			def call(vkey)
				return common_keystate(vkey[0])
			end
		end
		class GetAsyncKeyState
			PRESSED_BIT = (1 << 15)
			def call(vkey)
				return common_keystate(vkey[0]) == 1 ? PRESSED_BIT : 0
			end
		end
		class GetKeyboardState
			PRESSED_BIT = 0x80
			def call(args)
				out_states = args[0]

				Scancodes::WIN32.each do |name, val|
					pressed = common_keystate(val) == 1

					out_states.setbyte(val, pressed ? PRESSED_BIT : 0)
				end
				return 1
			end
		end

		class ShowCursor
			def initialize
				@cursor_count = 0
			end
			def call(args)
				if args[0] == 1
					@cursor_count += 1
				else
					@cursor_count -= 1
				end

				Graphics.show_cursor = @cursor_count >= 0
			end
		end

		class GetCursorPos
			def call(args)
				out = [Input.mouse_x, Input.mouse_y].pack('ll')
				memcpy_string(args[0], out)
				return 1
			end
		end

		class GetClientRect
			def call(args)
				return 0 if args[0] != 42
				rect = [0, 0, 640, 480]
				begin
					rect[2] = Graphics.width
					rect[3] = Graphics.height
				rescue
				end
				memcpy_string(args[1], rect.pack('l4'))
				return 1
			end
		end

		class ScreenToClient
			def call(args)
				return 1
			end
		end

		class FindWindowA
			def call(args)
				if args[0] == "RGSS Player"
					return 42
				else
					return 0
				end
			end
		end

		# ---- Retrodex: more of the window calls that mouse plugins make. ----
		# On Android the game is the only window, with the handle 42 that
		# FindWindowA returns; its rectangle is the game screen, the same
		# coordinates GetCursorPos reports.
		class FindWindow < FindWindowA
			def call(args)
				return 42 if args[0].nil? || args[0] == 0 || args[0] == "RGSS Player"
				super
			end
		end

		class FindWindowW < FindWindow
			def call(args)
				cls = args[0]
				cls = cls.unpack('v*').pack('U*').delete("\0") if cls.is_a?(String) && cls.include?("\0")
				super([cls] + args[1..-1].to_a)
			end
		end

		# Essentials' pbFindRgssWindow (GS Vitro, BES-T) walks the windows with
		# FindWindowEx(0, previous, "RGSS Player", 0) until it returns 0: the
		# game window comes first, then the list ends.
		class FindWindowEx
			def call(args)
				return 0 unless args[1].nil? || args[1] == 0
				cls = args[2]
				return 42 if cls.nil? || cls == 0 || cls == "RGSS Player"
				0
			end
		end

		class FindWindowExA < FindWindowEx
		end

		class GetForegroundWindow
			def call(args)
				return 42
			end
		end

		class GetActiveWindow < GetForegroundWindow
		end

		class GetWindowRect < GetClientRect
		end

		# Essentials' pbSameThread: the game window belongs to the game thread.
		class GetWindowThreadProcessId
			def call(args)
				return 1
			end
		end
	end

	module Kernel32
		class GetCurrentThreadId
			def call(args)
				return 1
			end
		end
	end
end

def kappatalize(s)
	s[0] = s[0].upcase
	return s
end

class Win32API
	# Retrodex on Windows ($RETRODEX_DESKTOP, set by desktop/): the same answers
	# as on the phone, so that a game behaves, and saves, the same everywhere.
	NATIVE_ON_WINDOWS = !$RETRODEX_DESKTOP unless const_defined?("NATIVE_ON_WINDOWS")
	TOLERATE_ERRORS = true unless const_defined?("TOLERATE_ERRORS")
	LOG_NATIVE = false unless const_defined?("LOG_NATIVE")

	alias_method :mkxp_native_initialize, :initialize
	def initialize(dll, func, *args)
		@dll = dll
		@func = func
		@called = false

		dll = kappatalize(dll.chomp(".dll"))
		func = kappatalize(func)

		if !System.is_windows? or !NATIVE_ON_WINDOWS
			# Only ours (false): Rejuvenation keeps its Win32API in a constant with the
			# function's name, and after F12 that one was found here.
			if Win32API_Impl.const_defined?(dll, false)
				dll_impl = Win32API_Impl.const_get(dll, false)
				if dll_impl.const_defined?(func, false)
					@mkxp_wrap_impl = dll_impl.const_get(func, false).new
					return
				end
			end
		end

		@mkxp_native_available = false
		return if $RETRODEX_DESKTOP
		begin
			mkxp_native_initialize(@dll, @func, *args)
			@mkxp_native_available = true
			return
		rescue
		end

	end

	alias_method :mkxp_native_call, :call
	def call(*args)
		if @mkxp_wrap_impl
			return @mkxp_wrap_impl.call(args)
		end

		if @mkxp_native_available
			if LOG_NATIVE
				System.puts("[Win32API] [#{@dll}:#{@func}] #{args.to_s}")
			end
			return mkxp_native_call(*args)
		end

		if TOLERATE_ERRORS
			# Once per function and game: games that make a new Win32API each
			# frame (This Gym of Mine's battery clock, GetSystemPowerStatus)
			# filled the whole log of an error report with the same line.
			key = "#{@dll}:#{@func}"
			unless @called || Win32API.retrodex_logged[key]
				System.puts("[Win32API] [#{@dll}:#{@func}] #{args.to_s}")
				Win32API.retrodex_logged[key] = true
			end
			@called = true
			return 0
		else
			raise RuntimeError, "[Win32API] [#{@dll}:#{@func}] #{args.to_s}"
		end
	end
end

# ---- Retrodex additions ----
# The C side defines Call as an alias of the original (native) call, so it
# would bypass the wrapper above. Point it at the wrapped call too.
class Win32API
	alias_method :Call, :call

	def self.retrodex_logged
		@retrodex_logged ||= {}
	end
end

# >>> retrodex-win32-kept (tested by modules/retrodex-engine/test/retrodex_win32_kept_test.rb)
# Essentials 16-17 make two Win32API objects for every key it reads, at every
# frame (pbSameThread: 35 a frame in Sevii), and others one a frame for the
# battery. Away from Windows each is an answer of ours that keeps nothing: the
# same object serves for the same library, function and arguments. One that
# keeps something of its own, a function of Windows itself, or a class of the
# game's made from Win32API, is made each time as before.
module RetrodexWin32Kept
	LIMIT = 300

	module New
		def new(*args, &block)
			return super unless equal?(::Win32API) && !block
			key = RetrodexWin32Kept.key(args) or return super
			kept = RetrodexWin32Kept.kept[key]
			return kept if kept
			made = super
			RetrodexWin32Kept.keep(key, made)
			made
		end
	end

	def self.kept
		@kept ||= {}
	end

	def self.key(args)
		return nil unless args.all? { |a| a.is_a?(String) || a.is_a?(Symbol) || a.is_a?(Integer) || (a.is_a?(Array) && a.all? { |b| b.is_a?(String) || b.is_a?(Symbol) }) }
		args.inspect
	rescue StandardError
		nil
	end

	def self.keep(key, made)
		impl = made.instance_variable_get(:@mkxp_wrap_impl)
		return unless impl && impl.instance_variables.empty?
		return if (made.instance_variables - %i[@dll @func @called @mkxp_wrap_impl]).any?
		kept.clear if kept.size >= LIMIT
		kept[key] = made
	end

	def self.run
		::Win32API.singleton_class.prepend(New) if defined?(::Win32API) && !::Win32API.singleton_class.include?(New)
	rescue StandardError => e
		System.puts("[Retrodex] Win32API made each time: #{e.class}: #{e.message}") rescue nil
	end
end
RetrodexWin32Kept.run
# <<< retrodex-win32-kept

# Retrodex: write every Ruby exception raised by the game to the Android log
# (logcat, tag "mkxp"), so errors that the game only saves to a file in the
# app's private storage (e.g. traceback.log) can still be read over USB.
# Capped so games that use exceptions for flow control don't flood the log.
# Slices, not first(n): some games (GS Vitro) redefine Array#first(n) to
# return true or false.
begin
	$retrodex_raise_seen = {}
	$retrodex_raise_count = 0
	TracePoint.new(:raise) do |tp|
		begin
			e = tp.raised_exception
			next if $retrodex_raise_count >= 200
			# Syntax checks of the Ruby 1.8 fixer (RetrodexRuby18.error_at) are expected.
			next if e.is_a?(SyntaxError) && (e.backtrace || []).any? { |l| l.include?('error_at') }
			# Old Essentials' picture cache looks for pictures already freed: normal,
			# and each has its own number, so they alone would fill the list.
			next if e.is_a?(RangeError) && e.message =~ /recycled object|is not id value/
			# Not from the backtrace: making it is slow, and some games raise on every frame.
			where = "#{tp.path}:#{tp.lineno}"
			key = "#{e.class}|#{e.message.to_s[0, 200]}|#{where}"
			next if $retrodex_raise_seen[key]
			$retrodex_raise_seen[key] = true
			$retrodex_raise_count += 1
			lines = (e.backtrace || [])[0, 15].join("\n  ")
			System.puts("[Retrodex] #{e.class}: #{e.message.to_s[0, 500]}\n  #{lines}")
		rescue Exception
		end
	end.enable
rescue Exception
end

# >>> retrodex-names (tested by modules/retrodex-engine/test/retrodex_names_test.rb)
# Retrodex: zips made on Windows store accented names in the old DOS encoding.
# On recent Android versions, app versions up to 0.2.8 imported them with the
# accented letter lost ("Propri\uFFFDtaire.png"), so characters were invisible
# and maps black. The right name is still written in the game's own data
# ("Propri\u00E9taire"): find it there and rename the file, so nobody has to
# import a 4 GB zip again. Runs once after each import or patch.
module RetrodexNames
	LOST = "\uFFFD".b.freeze
	LETTER = "(?:[\\xC2-\\xDF][\\x80-\\xBF]|[\\xE0-\\xEF][\\x80-\\xBF]{2})".b.freeze
	MARKER = ".retrodex-names"

	def self.log(msg)
		System.puts("[Retrodex] #{msg}")
	rescue Exception
	end

	# Changes with every import or patch (the app rewrites retrodex.json).
	def self.stamp
		File.exist?("retrodex.json") ? File.mtime("retrodex.json").to_i.to_s : "none"
	end

	# Files and folders whose name lost a letter, deepest first.
	def self.broken(dir = ".", found = [])
		Dir.children(dir).each do |n|
			path = "#{dir}/#{n}"
			broken(path, found) if File.directory?(path) && !File.symlink?(path)
			found << [dir, n] if n.b.include?(LOST)
		end
		found
	end

	def self.pattern(stem)
		parts = stem.b.split(LOST, -1).map { |s| Regexp.escape(s).b }
		Regexp.new(parts.join(LETTER).b, Regexp::NOENCODING)
	end

	# Calls the block with the bytes of each data file, then with the
	# decompressed scripts (file names can also be written in the code).
	def self.each_source
		Dir.children("Data").sort.each do |n|
			path = "Data/#{n}"
			next unless File.file?(path)
			raw = File.binread(path)
			yield raw
			next unless n =~ /scripts/i
			begin
				inflate_all(Marshal.load(raw)) { |s| yield s }
			rescue Exception => e
				log("names: #{n} not read: #{e.class}")
			end
		end
	end

	def self.inflate_all(obj, &block)
		case obj
		when Array then obj.each { |o| inflate_all(o, &block) }
		when String
			b = obj.b
			block.call(Zlib::Inflate.inflate(b)) if b.getbyte(0) == 0x78
		end
	rescue Zlib::Error
	end

	def self.repair
		return if File.exist?(MARKER) && File.read(MARKER) == stamp
		require 'zlib' unless defined?(Zlib)
		list = broken
		unless list.empty?
			# A name with nothing but lost letters would match any text.
			wanted = list.map { |_, n| File.basename(n, ".*").b }.uniq
				.select { |s| s.gsub(LOST, "".b).length >= 2 }
			patterns = wanted.map { |s| [s, pattern(s)] }
			names = Hash.new { |h, k| h[k] = {} }
			each_source do |bytes|
				patterns.each { |s, re| bytes.scan(re) { |m| names[s][m] = true } }
			end
			fixed = 0
			list.each do |dir, n|
				stem = File.basename(n, ".*").b
				# Only when the game's data leave no doubt.
				next unless names.key?(stem) && names[stem].size == 1
				right = (names[stem].keys.first + n.b[stem.bytesize..-1]).force_encoding("UTF-8")
				next unless right.valid_encoding?
				next if File.exist?("#{dir}/#{right}")
				File.rename("#{dir}/#{n}", "#{dir}/#{right}")
				fixed += 1
				log("name repaired: #{dir}/#{right}")
			end
			log("names: #{fixed} of #{list.size} repaired")
			# The engine listed the files before this script ran.
			System.reload_cache if fixed > 0 && System.respond_to?(:reload_cache)
		end
		File.write(MARKER, stamp)
	rescue Exception => e
		log("names not repaired: #{e.class}: #{e.message}")
	end
end
RetrodexNames.repair
# <<< retrodex-names

# >>> retrodex-path (tested by modules/retrodex-engine/test/retrodex_path_test.rb)
# Retrodex: Windows does not distinguish upper and lower case in file names,
# Android does. mkxp-z's pathCache already covers what the engine loads
# itself (Bitmap.new, Audio; load_data: see below), but games also check and open files
# from Ruby. Essentials' pbResolveBitmap -> pbTryString -> pbGetFileChar first
# asks FileTest.exist? and then reads one byte with File.open: both must agree
# or the game gets nil (e.g. Re:Union portraits: tag "Guitariste", file
# "guitariste.png" -> "Filename is nil (missing graphic)").
# So every Ruby file call that takes a path uses the real name of the file
# when the exact name does not exist, like Windows does.
module RetrodexPath
	@listings = {}

	def self.log(msg)
		System.puts(msg)
	rescue Exception
	end

	# Directory listing (lowercase name -> real name), refreshed when the
	# directory changes (files created, renamed or deleted).
	def self.listing(dir)
		stamp = File.retrodex_exact_mtime(dir) rescue nil
		cached = @listings[dir]
		return cached[1] if cached && cached[0] == stamp
		h = {}
		Dir.children(dir).each { |n| h[n.downcase] ||= n }
		@listings[dir] = [stamp, h]
		h
	rescue Exception
		{}
	end

	# Logs (capped) game files that are missing even ignoring case.
	@misses = {}
	def self.log_miss(path)
		s = path.to_s
		return unless s =~ /(^|\/)(graphics|audio|fonts|data)\//i
		return if @misses.size >= 100 || @misses[s]
		@misses[s] = true
		log("[Retrodex] missing file: #{s}")
	end

	# Logs (capped) each path that was found only by ignoring case, so the
	# Android log shows that the fix is active and what it resolved.
	@resolved = {}
	def self.log_resolved(from, to)
		return if @resolved.size >= 100 || @resolved[from]
		@resolved[from] = true
		log("[Retrodex] path case: #{from} -> #{to}")
	end

	# Real path of +path+ ignoring letter case, or nil if it does not exist.
	def self.find(path)
		return nil unless path.is_a?(String) && !path.empty?
		p = path.tr("\\", "/")
		dir = p.start_with?("/") ? "/" : "."
		parts = p.split("/").reject { |s| s.empty? || s == "." }
		return nil if parts.empty?
		parts.each do |part|
			candidate = (dir == "/" ? "/#{part}" : "#{dir}/#{part}")
			unless File.retrodex_exact_exist?(candidate)
				real = (part == ".." ? nil : listing(dir)[part.downcase])
				return nil unless real
				candidate = (dir == "/" ? "/#{real}" : "#{dir}/#{real}")
			end
			dir = candidate
		end
		p.start_with?("/") ? dir : dir.sub(/\A\.\//, "")
	end

	# The path to use for +path+: itself if it exists exactly (or is not a
	# plain path), otherwise the real file found ignoring case. If nothing
	# matches, the original path is returned unchanged, so a missing file
	# still raises Errno::ENOENT as before.
	def self.real(path)
		path = path.to_path if !path.is_a?(String) && path.respond_to?(:to_path)
		return path unless path.is_a?(String) && !path.empty?
		return path if File.retrodex_exact_exist?(path)
		found = find(path)
		if found.nil?
			log_miss(path)
			return path
		end
		log_resolved(path, found)
		found
	rescue Exception
		path
	end

	# Games ask for the same pictures and sounds again and again, some on every
	# frame (Xenoverse: about 30% of its scripts' time went here, and it ran
	# slowly on an iPhone). For the game's own pictures, sounds and archives the
	# answer is kept for a moment; anything the scripts write or rename has it
	# checked again.
	KEEP = 1.0
	ASSET = /\A(?:\.[\\\/])?(?:(?:Graphics|Audio|Fonts)[\\\/]|Game\.rgss)/i
	# A file straight in one of those folders, with a plain name: letters
	# outside ASCII, "~" and a last dot or space can stand for another name.
	PLAIN = /\A((?:Graphics|Audio|Fonts)(?:[\\\/][\w \-]*[\w\-])*)[\\\/]([\x20-\x7d&&[^\\\/:*?"<>|]]*[\x21-\x7d&&[^\\\/:*?"<>|.]])\z/i
	# Two changes this near each other can leave a folder with the same time.
	SAME_TIME = 2.0
	Folder = Struct.new(:real, :stamp, :names, :known, :checked)
	@known = {}
	@known_until = 0.0
	@folders = {}

	# With the paths that were written, when known: a save changes none of the
	# game's own folders. All is listed again, not only what has a new time: on
	# a FAT card a folder keeps its time when a file is added.
	def self.forget(*paths)
		@known = {}
		return if !paths.empty? && paths.none? { |p| /graphics|audio|fonts/i.match?(p.to_s) }
		forget_folders
	rescue ArgumentError, EncodingError
		forget_folders
	end

	def self.forget_folders
		@folders = {}
		@listings = {}
		@forgotten = (@forgotten || 0) + 1
	end

	# Dir.chdir with a block comes back to the same folder: what was known of
	# the game's folders holds again after it, unless something there changed
	# in the meantime. Essentials enters the temporary folder for every picture
	# it cannot find, events with no picture included (Sevii: 18 times on a
	# walk across three maps), and all of the game's folders were listed again.
	def self.elsewhere
		kept = [@folders, @listings]
		forget_folders
		mark = @forgotten
		yield
	ensure
		@folders, @listings = kept if mark && @forgotten == mark
		@known = {}
	end

	# A folder of the game and what was found in it. While its time does not
	# change no file has come or gone, so all of that still holds: one look at
	# the folder a second, instead of several at the disk for every name. Games
	# try each sound with .mid, .midi, .ogg... at every step (Re:Union).
	def self.folder(dir, now)
		f = @folders[dir]
		return f if f && f.checked && now - f.checked < KEEP
		@folders = {} if @folders.size > 300
		f ||= (@folders[dir] = Folder.new)
		f.real ||= retrodex_folder(dir)
		stamp = f.real && (File.retrodex_exact_mtime(f.real) rescue nil)
		unless stamp && f.names && f.stamp == stamp
			f.real = retrodex_folder(dir)
			stamp = f.real && (File.retrodex_exact_mtime(f.real) rescue nil)
			f.names = nil
			if stamp && Time.now - stamp > SAME_TIME
				names = listing(f.real)
				kept = @listings[f.real]
				f.names = names if kept && kept[0] == stamp && kept[1].equal?(names)
			end
			f.stamp = stamp
			f.known = {}
		end
		f.checked = now
		f
	end

	def self.retrodex_folder(dir)
		to = real(dir)
		File.retrodex_exact_directory?(to) ? to : nil
	end

	# [path to use, exists?] for one of those files, nil for any other path.
	def self.asset(path)
		return nil unless path.is_a?(String) && ASSET.match?(path)
		now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
		if (plain = PLAIN.match(path))
			f = folder(plain[1], now)
			f.known = {} if f.known.size > 5000
			return f.known[path] ||= begin
				if f.names && !f.names.key?(plain[2].downcase)
					log_miss(path)
					[path.dup.freeze, false].freeze
				else
					look_up(path)
				end
			end
		end
		if now >= @known_until || @known.size > 5000
			@known = {}
			@known_until = now + KEEP
		end
		@known[path] ||= look_up(path)
	rescue ArgumentError, EncodingError
		nil
	end

	def self.look_up(path)
		to = real(path)
		[to.dup.freeze, File.retrodex_exact_exist?(to)].freeze
	end

	# real(path), remembered for the game's own files.
	def self.real_known(path)
		known = asset(path)
		known ? known[0] : real(path)
	end

	# For files being written: if only the folder differs in case, write
	# into the real folder (a new file keeps the name the game asked for).
	def self.real_for_write(path)
		r = real(path)
		return r unless r.equal?(path) || r == path
		return path unless path.is_a?(String) && path.include?("/")
		dir, base = File.split(path)
		rdir = real(dir)
		rdir == dir ? path : File.join(rdir, base)
	rescue Exception
		path
	end
end

class << File
	alias_method :retrodex_exact_exist?, :exist?
	alias_method :retrodex_exact_file?, :file?
	alias_method :retrodex_exact_directory?, :directory?
	alias_method :retrodex_exact_mtime, :mtime
	def exist?(p)
		known = RetrodexPath.asset(p)
		known ? known[1] : retrodex_exact_exist?(RetrodexPath.real(p))
	end
	def file?(p)
		retrodex_exact_file?(RetrodexPath.real_known(p))
	end
	def directory?(p)
		retrodex_exact_directory?(RetrodexPath.real_known(p))
	end
	# Read-only queries that take a path.
	[:size, :size?, :zero?, :empty?, :readable?, :mtime, :atime, :ctime,
	 :stat, :lstat, :ftype].each do |m|
		next unless File.respond_to?(m)
		orig = "retrodex_exact_#{m.to_s.sub('?', '_q')}"
		alias_method orig, m
		define_method(m) { |p, *a, **k, &b| send(orig, RetrodexPath.real(p), *a, **k, &b) }
	end
	# Whole-file reads (IO class methods called on File). Text files read
	# without a mode get Windows' CRLF -> LF (see RetrodexTextMode).
	[:read, :binread, :readlines, :foreach].each do |m|
		orig = "retrodex_exact_#{m}"
		alias_method orig, m
		define_method(m) do |p, *a, **k, &b|
			if m != :binread && a.empty? && !k.key?(:mode)
				k = (RetrodexTextMode.read_options(p, nil, k) rescue nil) || k
			end
			send(orig, RetrodexPath.real(p), *a, **k, &b)
		end
	end
end

# Windows opens files in text mode unless the mode says "b": reading turns
# CRLF into LF. Games read their own text files that way (Desolation reads
# Data/!script_order.csv line by line: here every name kept its "\r" and
# no script was found). Text files read without "b" get the same here.
module RetrodexTextMode
	EXT = %w[.txt .csv .ini .rb .json .yaml .yml .cfg].freeze

	def self.text_file?(p)
		EXT.include?(File.extname(p.to_s).downcase)
	end

	# Options for opening p for reading with mode (nil when unchanged).
	def self.read_options(p, mode, k)
		return nil unless text_file?(p)
		return nil if k.key?(:binmode) || k.key?(:textmode) || k.key?(:newline) || k.key?(:universal_newline)
		return nil unless mode.nil? || (mode.is_a?(String) && mode =~ /\Ar[^b+]*\z/ && !mode.include?('t'))
		k.merge(universal_newline: true)
	end
end

# File.open and File.new both go through File#initialize.
module RetrodexFileOpen
	def initialize(p, *a, **k, &b)
		if p.is_a?(String) || (!p.is_a?(Integer) && p.respond_to?(:to_path))
			mode = a.first.is_a?(Hash) ? k[:mode] : (a.first || k[:mode])
			writing = mode.is_a?(Integer) ? (mode & (File::WRONLY | File::RDWR | File::CREAT)) != 0 : mode.to_s =~ /[wa+]/
			if !writing && !a.first.is_a?(Hash) && a.length <= 1
				k = RetrodexTextMode.read_options(p, mode, k) || k
			end
			RetrodexPath.forget(p) if writing
			p = writing ? RetrodexPath.real_for_write(p) : RetrodexPath.real_known(p)
			# Windows refuses to open a folder (EACCES), Linux opens it and fails
			# on read (EISDIR); Essentials' pbGetFileChar only rescues the former.
			raise Errno::EACCES, p.to_s if !writing && File.retrodex_exact_directory?(p)
		end
		super(p, *a, **k, &b)
	ensure
		RetrodexPath.forget(p) if writing
	end
end
File.prepend(RetrodexFileOpen)

# What changes files, or the folder that names start from, clears what
# RetrodexPath remembers.
# Aliases, not prepended modules: a game that wraps one of these in the same
# way would call itself for ever.
module RetrodexPathForget
	def self.on(owner, names)
		names.each do |m|
			hidden = owner.private_method_defined?(m)
			next unless hidden || owner.method_defined?(m)
			before = "retrodex_#{m}_before_forget"
			owner.send(:alias_method, before, m)
			owner.send(:define_method, m) do |*a, **k, &b|
				begin
					send(before, *a, **k, &b)
				ensure
					RetrodexPath.forget(*a)
				end
			end
			owner.send(:private, m) if hidden
		end
	end
end
RetrodexPathForget.on(File.singleton_class, [:delete, :unlink, :rename, :symlink, :link])
RetrodexPathForget.on(IO.singleton_class, [:write, :binwrite, :copy_stream, :sysopen])
# These two do not go through File.open.
RetrodexPathForget.on(Kernel, [:open, :save_data])
RetrodexPathForget.on(Dir.singleton_class, [:mkdir, :rmdir, :delete, :unlink])
# Pictures that the engine itself writes.
RetrodexPathForget.on(Bitmap, [:to_file]) if defined?(Bitmap)
RetrodexPathForget.on(Graphics.singleton_class, [:screenshot]) if defined?(Graphics)
class << Dir
	alias_method :retrodex_chdir_before_forget, :chdir
	def chdir(*a, &b)
		return RetrodexPath.elsewhere { retrodex_chdir_before_forget(*a) { |*d| b.call(*d) } } if b
		begin
			retrodex_chdir_before_forget(*a)
		ensure
			RetrodexPath.forget
		end
	end
end

class << FileTest
	def exist?(p); File.exist?(p); end
	def file?(p); File.file?(p); end
	def directory?(p); File.directory?(p); end
	def size?(p); File.size?(p); end
	def zero?(p); File.zero?(p); end
end

RetrodexPath.log("[Retrodex] preload active: case-insensitive file names on")
# <<< retrodex-path

# >>> retrodex-newpictures (tested by modules/retrodex-engine/test/retrodex_new_pictures_test.rb)
# Retrodex: the engine lists the game's files when it starts, and a picture
# that the game itself makes while it is played is not in that list: it is on
# the disk, and Bitmap.new says that it does not exist. Infinite Fusion makes
# icons of the fusions, shiny colours, tiles of the sea and downloaded
# drawings this way, and closed. Reading the list again takes seconds in a
# game with many files, so the new picture is copied over one that the engine
# already knows, and is read from there.
module RetrodexNewPictures
	SLOT = 'Graphics/retrodex_new.png'
	EXTENSIONS = ['', '.png', '.gif', '.jpg', '.jpeg', '.bmp'].freeze

	# The file for a picture's name, when it exists on the disk.
	def self.file(name)
		return nil unless name.is_a?(String) && !name.empty? && name != SLOT
		EXTENSIONS.each do |ext|
			path = RetrodexPath.find(name + ext)
			return path if path && File.file?(path) && File.size?(path)
		end
		nil
	end

	# The engine must know the slot. It does from the second start on; the
	# list is read again only when a new picture is needed in the first one.
	def self.prepare
		@known = !!File.size?(SLOT) if @known.nil?
		File.binwrite(SLOT, "\0") unless @known || File.exist?(SLOT)
	rescue Exception => e
		RetrodexPath.log("[Retrodex] new pictures: #{e.class}: #{e.message}")
	end

	# Copies the picture over the slot. The slot's name, or nil.
	def self.open(name)
		path = file(name) or return nil
		prepare
		File.binwrite(SLOT, File.binread(path))
		unless @known
			System.reload_cache
			@known = true
		end
		RetrodexPath.log("[Retrodex] picture made while playing: #{path}")
		SLOT
	rescue Exception => e
		RetrodexPath.log("[Retrodex] new pictures: #{e.class}: #{e.message}")
		nil
	end

	# With alias, not prepend: games alias Bitmap's initialize too.
	def self.wrap(klass)
		return if klass.private_method_defined?(:retrodex_listed_initialize)
		klass.class_eval do
			alias_method :retrodex_listed_initialize, :initialize
			private :retrodex_listed_initialize
			def initialize(*args)
				retrodex_listed_initialize(*args)
			rescue StandardError
				raise unless args.length == 1 && (slot = RetrodexNewPictures.open(args[0]))
				retrodex_listed_initialize(slot)
			end
		end
	end
end
RetrodexNewPictures.wrap(Bitmap) if defined?(Bitmap)
# <<< retrodex-newpictures


# >>> retrodex-whole-save (tested by modules/retrodex-engine/test/retrodex_whole_save_test.rb)
# Games empty the old save and then write the new one in its place: an app
# closed in that moment, or a full storage, leaves half a save and no old one.
# The new save is written beside it and takes its place only when complete.
module RetrodexWholeSave
	NAME = /\.(rxdata|rvdata2?)\z/i

	def self.save?(path, args, opts)
		opts.empty? && args.length == 1 && args[0].is_a?(String) && args[0] =~ /\Aw[bt]?\z/ &&
			path.is_a?(String) && path =~ NAME
	end

	# Calls the block with the name to write to, then puts the file in its place.
	def self.write(to)
		part = "#{to}.part"
		failed = false
		begin
			yield part
		rescue Exception
			failed = true
			raise
		ensure
			# Also after a "return" or "break" in the game's block: only an error leaves the old save.
			# Not told from $!: it changes by itself in a game that saves while it closes (at_exit).
			failed ? (File.delete(part) rescue nil) : put(part, to)
		end
	end

	def self.put(part, to)
		File.rename(part, to)
	rescue SystemCallError
		# Something is reading the old file (an antivirus on Windows): written over it.
		IO.binwrite(to, IO.binread(part))
		File.delete(part)
	end
end

# An alias and not prepend: a game that aliases File.open and calls the old one
# from its own would never come to an end.
class << File
	alias_method :retrodex_whole_open, :open unless method_defined?(:retrodex_whole_open)
	def open(path, *args, **opts, &block)
		to = RetrodexPath.real_for_write(path) if block && RetrodexWholeSave.save?(path, args, opts)
		return retrodex_whole_open(path, *args, **opts, &block) unless to && retrodex_exact_file?(to)
		RetrodexWholeSave.write(to) do |part|
			retrodex_whole_open(part, *args) do |f|
				begin
					block.call(f)
				ensure
					unless f.closed?
						f.flush
						f.fsync rescue nil
					end
				end
			end
		end
	end
end
# <<< retrodex-whole-save

# Windows always has %TEMP%; Android has no TEMP/TMP (Essentials does
# Dir.chdir(ENV["TEMP"]) and stops with a TypeError).
begin
	tmp = ENV['TMPDIR'].to_s
	if tmp.empty? || !File.directory?(tmp)
		base = ENV['RETRODEX_PRELOAD'].to_s
		tmp = base.empty? ? Dir.pwd : File.join(File.dirname(base), 'tmp')
		Dir.mkdir(tmp) unless File.directory?(tmp)
	end
	%w[TEMP TMP].each { |k| ENV[k] = tmp if ENV[k].to_s.empty? }
rescue Exception => e
	RetrodexPath.log("[Retrodex] temp folder not set: #{e.class}: #{e.message}")
end

# >>> retrodex-pc (tested by modules/retrodex-engine/test/retrodex_pc_test.rb)
# The Windows app only ($RETRODEX_DESKTOP, set by desktop/). Two things that a
# phone never needs:
# - old games look for "Saved Games" through these variables and would write to
#   the real one: without them they save in their own folder, as on a phone,
#   where Retrodex finds the saves. Reborn, Desolation and the games made like
#   them would stop there (nil + "/Saved Games/"): their save folder is chosen as
#   on every other system, System.data_directory, which is Retrodex's own;
# - a 512x384 window is tiny on today's screens: it opens at the biggest zoom
#   that fits (1, 1.5, 2...). The size asked by the game when it starts is its default,
#   not a choice, and is skipped; another one (its Options) is the player's.
module RetrodexPC
	USER_FOLDERS = %w[USERPROFILE APPDATA LOCALAPPDATA HOMEPATH HOMEDRIVE]

	def self.zoom(width, height, screen)
		return 1 unless screen && width > 0 && height > 0
		# 60 pixels: title bar and borders.
		fits = [screen[0] * 0.95 / width, (screen[1] - 60) * 0.95 / height].min
		((fits * 2).floor / 2.0).clamp(1, 4)
	end

	def self.fit
		w, h = @size.map(&:call)
		z = zoom(w, h, $RETRODEX_SCREEN)
		return if z == 1 || !Graphics.respond_to?(:resize_window)
		Graphics.resize_window((w * z).to_i, (h * z).to_i, true)
	rescue Exception => e
		RetrodexPath.log("[Retrodex] window size not changed: #{e.class}: #{e.message}")
	end

	# Aliases, not a prepended module: games that keep the engine's resize_screen
	# under another name and write their own (This Gym of Mine) would get this
	# one calling theirs again.
	def self.watch_window
		class << Graphics
			alias_method(:retrodex_resize_screen, :resize_screen)
			def resize_screen(width, height)
				# Also with the same size (Reborn): the engine puts the window back to 1x.
				retrodex_resize_screen(width, height).tap { RetrodexPC.fit }
			end

			if method_defined?(:scale=)
				alias_method(:retrodex_scale=, :scale=)
				def scale=(factor)
					@retrodex_game_scale ||= factor
					self.retrodex_scale = factor unless factor == @retrodex_game_scale
				end
			end
		end
	end

	module SaveFolder
		def platform
			caller_locations(1, 1)&.first&.base_label == 'getSaveFolder' ? 'Linux' : super
		end
	end

	def self.run
		USER_FOLDERS.each { |k| ENV.delete(k) }
		System.singleton_class.prepend(SaveFolder) if defined?(System) && System.respond_to?(:platform)
		return unless defined?(Graphics) && Graphics.respond_to?(:resize_screen)
		# The engine's own: old games give another size through Graphics.width.
		@size = [Graphics.method(:width), Graphics.method(:height)]
		watch_window
		fit
	end
end
RetrodexPC.run if $RETRODEX_DESKTOP
# <<< retrodex-pc

# >>> retrodex-exit (tested by modules/retrodex-engine/test/retrodex_games_test.rb)
# Kernel.exit! with nothing else ends the program with status 1, which the app
# takes for a crash (Anil's VSync option and its forced update close the game
# this way). A game that closes itself on purpose ends well, and the log says
# where. exit too goes back to the Library without a word (Xenoverse: a common
# event that calls itself too deep): on Android stderr is kept for the next
# report, and a game that ends this way while on screen is reported
# (ErrorReports.gameEnded). The engine's own quit, when the player leaves,
# does not come through here.
module RetrodexExit
	def exit!(status = true)
		RetrodexExit.tell('exit!', caller(1, 1)&.first)
		super(status)
	end

	def exit(status = true)
		RetrodexExit.tell('exit', caller(1, 1)&.first)
		super(status)
	end

	def self.tell(how, where)
		line = "[Retrodex] the game closed itself (#{how}) at #{where}"
		System.puts(line) rescue nil
		$stderr.puts(line) rescue nil
	end
end
[Kernel.singleton_class, Process.singleton_class, Object].each { |k| k.prepend(RetrodexExit) }
# <<< retrodex-exit

# >>> retrodex-hidden-scripts (tested by modules/retrodex-engine/test/retrodex_games_test.rb)
# OneShot: The Pancake Episode keeps its scripts in Data/xScripts.rxdata, a name
# written in its own engine: the Scripts.rxdata that Game.ini names holds one
# empty script, so the game ended at once without a word. Here the real scripts
# take the place of the empty ones. The engine has already counted those and
# runs only the first: a loader is put there, which runs all the others. The
# array is the engine's own and must stay the same object.
module RetrodexHiddenScripts
	FILE = 'Data/xScripts.rxdata'
	LOADER = ['', 'Retrodex loader', '', 'RetrodexHiddenScripts.play']

	def self.active?
		@active ? true : false
	end

	def self.empty?(scripts)
		scripts.is_a?(Array) && !scripts.empty? && scripts.all? { |s| s.is_a?(Array) && s[3].to_s.strip.empty? }
	end

	def self.read(file)
		require 'zlib' unless defined?(Zlib)
		File.open(file, 'rb') { |f| Marshal.load(f) }.map do |id, name, code|
			[id, name.to_s, code, Zlib::Inflate.inflate(code).force_encoding(Encoding::UTF_8)]
		end
	end

	def self.run(file = FILE)
		return unless empty?($RGSS_SCRIPTS) && File.file?(file)
		$RGSS_SCRIPTS.replace([LOADER] + read(file))
		@active = true
		System.puts("[Retrodex] #{$RGSS_SCRIPTS.length - 1} scripts read from #{file}")
	rescue StandardError => e
		System.puts("[Retrodex] #{file} not read: #{e.class}: #{e.message}") rescue nil
	end

	# Each script has its own local variables, as in the engine. Errors go through
	# with the script's name; after a reset (F12) the engine calls this again.
	def self.play
		keep_at_exit if one_ruby?
		$RGSS_SCRIPTS.drop(1).each_with_index do |s, i|
			eval(s[3], TOPLEVEL_BINDING.dup, format('%03d:%s', i, s[1]), 1)
		end
	ensure
		run_at_exit
	end

	# On iPhone every game runs in the same Ruby (engine patch 0102), which does
	# not end with the game: what the game leaves for at_exit (its save on
	# closing) would never run. There it runs when the scripts end.
	def self.one_ruby?
		RUBY_PLATFORM =~ /darwin/ && !$RETRODEX_DESKTOP ? true : false
	end

	def self.keep_at_exit
		@at_exit = []
		kept = @at_exit
		Kernel.send(:define_method, :at_exit) { |&block| kept << block; block }
		Kernel.send(:private, :at_exit)
	end

	# The last one first, as Ruby does; one that fails does not stop the others.
	def self.run_at_exit
		while (block = @at_exit&.pop)
			begin
				block.call
			rescue Exception => e
				System.puts("[Retrodex] on closing: #{e.class}: #{e.message}") rescue nil
			end
		end
	end
end
RetrodexHiddenScripts.run
# <<< retrodex-hidden-scripts

# >>> retrodex-script-names (tested by modules/retrodex-engine/test/retrodex_games_test.rb)
# Two things RPG Maker XP let a game do that the engine and Retrodex do not
# expect, made regular before anything else looks at the scripts.
module RetrodexScriptNames
	# Ruby 1.8 took any byte in a script. One Windows-1252 letter (the "e" with
	# an accent in Uranium's Battle Tower) makes the text invalid UTF-8, and every
	# search in it raises ArgumentError: Retrodex's own fixes stopped there.
	def self.fix_encoding(src)
		return nil if src.encoding == Encoding::UTF_8 && src.valid_encoding?
		text = src.dup.force_encoding(Encoding::UTF_8)
		return text if text.valid_encoding?
		text.scrub do |bytes|
			bytes.force_encoding(Encoding::Windows_1252).encode(Encoding::UTF_8, invalid: :replace, undef: :replace)
		end
	end

	# Game.ini as readable text. RPG Maker XP saves it in Windows-1252: the title
	# "Pokemon Solar Light & Lunar Dark" has an accented e that is not valid UTF-8,
	# and looking anything up in it ended the game before it started.
	def self.game_ini
		text = File.binread('Game.ini')
		fix_encoding(text) || text
	rescue SystemCallError
		''
	end

	# A game whose program is not called Game (Uranium.exe, with Uranium.ini and
	# Uranium.rgssad): when it is added, the app gives those files the names that
	# every other game has, and leaves the original .ini next to Game.ini. Here
	# the scripts that look for them by name find them.
	def self.program_names
		Dir.entries('.').filter_map do |f|
			next unless f =~ /\A(.+)\.ini\z/i
			name = $1
			next if name.casecmp?('Game')
			name if File.binread(f, 4096) =~ /^[ \t]*Scripts[ \t]*=/i
		end
	rescue SystemCallError
		[]
	end

	def self.fix_names(src, names)
		out = names.reduce(src) do |text, name|
			text.gsub(/(?<![\w ])#{Regexp.escape(name)}\.(?=(?:ini|rgssad|rgss2a|rgss3a)\b)/i, 'Game.')
		end
		out == src ? nil : out
	end

	def self.run
		names = program_names
		$RGSS_SCRIPTS.each do |s|
			next unless s.is_a?(Array) && s[3].is_a?(String)
			if (text = fix_encoding(s[3]))
				System.puts("[Retrodex] #{s[1]}: old accented letters fixed") if text.b != s[3].b
				s[3] = text
			end
			next if names.empty? || !(text = fix_names(s[3], names))
			s[3] = text
			System.puts("[Retrodex] #{s[1]}: reads the files of #{names.join(', ')} by their new names")
		end
	rescue Exception => e
		System.puts("[Retrodex] script names not fixed: #{e.class}: #{e.message}") rescue nil
	end
end
RetrodexScriptNames.run
# <<< retrodex-script-names

# The engine's own Ruby files (rbconfig.rb), installed by the app: on PC every
# Ruby finds RbConfig, here the folder must be on the load path. Games made for
# mkxp-z (e.g. Pokemon Reborn) load rubygems, which needs it.
begin
	lib = ENV['RETRODEX_RUBYLIB'].to_s
	if !lib.empty? && File.file?(File.join(lib, 'rbconfig.rb')) && !$LOAD_PATH.include?(lib)
		$LOAD_PATH.push(lib)
	end
rescue Exception => e
	RetrodexPath.log("[Retrodex] Ruby library folder not set: #{e.class}: #{e.message}")
end

# Ruby 1.8 names that old games still call (removed or deprecated in Ruby 3).
class << File
	def exists?(p); exist?(p); end
end
class << Dir
	def exists?(p); File.directory?(p); end
end
class << FileTest
	def exists?(p); File.exist?(p); end
end
class Thread
	class << self
		def critical; false; end unless method_defined?(:critical)
		def critical=(v); v; end unless method_defined?(:critical=)
	end
end

# Retrodex: very old Essentials games were written for the Ruby 1.8 that ships
# with RPG Maker XP. Ruby 1.8 accepted "when 0: foo" (colon instead of "then"),
# which current Ruby rejects, so the whole game would stop with a SyntaxError.
# Before the game scripts run, fix only the lines that the parser rejects, and
# only when the fix is the 1.8 colon. Scripts that already parse are untouched.
module RetrodexRuby18
	KEYWORD = /\A(\s*(?:when|if|elsif|unless)\s)/

	# Returns the line with the Ruby 1.8 colon replaced by "then", or nil.
	def self.fix_line(line)
		m = KEYWORD.match(line)
		return nil unless m
		i = m[1].length
		ternary = 0
		while i < line.length
			c = line[i]
			case c
			when '"', "'", '`'
				i += 1
				i += (line[i] == '\\' ? 2 : 1) while i < line.length && line[i] != c
			when '#'
				return nil
			when '?'
				nxt = line[i + 1]
				if nxt && nxt =~ /\S/ && (line[i + 2].nil? || line[i + 2] !~ /\w/) && line[i - 1] =~ /[\s(,]/
					i += 1 # character literal such as ?a
				else
					ternary += 1
				end
			when ':'
				if line[i + 1] == ':'
					i += 1
				elsif ternary > 0
					ternary -= 1
				elsif line[i + 1] =~ /[\w"'@$]/ && (i == 0 || line[i - 1] =~ /[\s(,\[{|=!<>+\-*\/&]/)
					# a symbol such as :foo
				else
					return line[0...i].rstrip + ' then' + line[(i + 1)..-1].sub(/\A(?=\S)/, ' ')
				end
			end
			i += 1
		end
		nil
	end

	# Ruby 1.8 allowed "retry" inside a block to call the iterator again. For
	# "loop do" that is the same as "next"; any other iterator is left alone.
	def self.fix_retry(lines, n)
		line = lines[n - 1]
		return nil unless line =~ /(?<![\w.])retry(?![\w?!])/
		indent = line[/\A\s*/].length
		(n - 2).downto(0) do |i|
			l = lines[i]
			next if l.strip.empty? || l.strip.start_with?('#')
			ind = l[/\A\s*/].length
			next if ind >= indent
			indent = ind
			return nil if l =~ /\A\s*(?:rescue|def)\b/
			if l =~ /(?:\bdo|\{)\s*(?:\|[^|]*\|)?\s*(?:#.*)?\z/
				return nil unless l =~ /\A\s*loop\s*(?:do|\{)/
				return line.sub(/(?<![\w.])retry(?![\w?!])/, 'next')
			end
		end
		nil
	end

	# Ruby 1.8 read "\x80".."\xff" in a regexp as bytes; in UTF-8 scripts
	# current Ruby rejects them. Read them as the characters U+0080..U+00FF.
	def self.fix_hex(line)
		out = line.gsub(/(?<!\\)((?:\\\\)*)\\x([89a-fA-F][0-9a-fA-F])/) { "#{$1}\\u00#{$2.upcase}" }
		out == line ? nil : out
	end

	# Ruby 1.8 read "_INTL (\"{1}\", x)" as a call with two arguments (GS
	# Vitro's Dynamax); current Ruby reads "(...)" as one value and rejects
	# the comma. Join the method name to its parenthesis, only on the line
	# the parser rejected and only before a parenthesis that holds a comma.
	PAREN_SPACE = /(?<![\w.:@$])([a-z_]\w*[?!]?)[ \t]+\((?=[^()\n]*,)/
	NOT_CALLS = %w[if elsif unless while until and or not return when case in then do yield super defined?].freeze

	def self.fix_paren_space(line)
		return nil if line.nil? || line =~ /\A\s*#/
		out = line.gsub(PAREN_SPACE) { NOT_CALLS.include?($1) ? $& : "#{$1}(" }
		out == line ? nil : out
	end

	# The same call as an argument of another one, "Quest.new(1, _INTL (\"x\"))"
	# (Africanvs' quests): current Ruby stops at the parenthesis ("unexpected
	# ( arg"), with or without a comma in it.
	PAREN_ARG = /([,(][ \t]*)([a-z_]\w*[?!]?)[ \t]+\(/

	def self.fix_paren_arg(line)
		return nil if line.nil? || line =~ /\A\s*#/
		out = line.gsub(PAREN_ARG) { NOT_CALLS.include?($2) ? $& : "#{$1}#{$2}(" }
		out == line ? nil : out
	end

	# Ruby 1.8 only warned about "begin ... else ... end" without a rescue, and
	# ran the else part after the rest; current Ruby rejects the script (the
	# online battles, "Cable Club", of HGSS Sevii Islands). Without the word
	# "else" the same lines run in the same order.
	ELSE_ALONE = /:(\d+): else without rescue is useless/
	BEGIN_WORD = /(?<![\w.:@$])begin(?![\w?!:])/
	ELSE_LINE = /^[ \t]*else(?![\w?!:])/

	def self.fix_else(line)
		out = line.to_s.sub(/\A([ \t]*)else(?![\w?!:])/, '\\1')
		out == line.to_s ? nil : out
	end

	def self.error_at(src, name)
		RubyVM::InstructionSequence.compile(src, name)
		nil
	rescue SyntaxError => e
		[e.message[/:(\d+):/, 1].to_i, e.message]
	end

	SUSPECT = /^\s*(?:when|if|elsif|unless)\s[^\n#]*[^:\s]\s*:(?!:)(?=\s|$)|(?<![\w.])retry(?![\w?!])|\\x[89a-fA-F][0-9a-fA-F]|[a-z_]\w*[?!]?[ \t]+\([^()\n]*,|[,(][ \t]*[a-z_]\w*[?!]?[ \t]+\(/

	def self.fix_script(src, name)
		return nil unless src =~ SUSPECT || (src =~ BEGIN_WORD && src =~ ELSE_LINE)
		err = error_at(src, name)
		return nil if err.nil?
		lines = src.split("\n", -1)
		fixed = 0
		300.times do
			break if err.nil? || err[0] < 1
			n, msg = err
			new_line = nil
			if (at = msg[ELSE_ALONE, 1]) && lines[at.to_i - 1] && (new_line = fix_else(lines[at.to_i - 1]))
				n = at.to_i
			elsif msg.include?('Invalid retry')
				new_line = fix_retry(lines, n)
			elsif msg.include?('invalid multibyte escape')
				new_line = lines[n - 1] && fix_hex(lines[n - 1])
			elsif msg =~ /unexpected ',', expecting '\)'/ && (new_line = fix_paren_space(lines[n - 1]))
				# the line keeps its number
			elsif msg.include?('unexpected ( arg') && (new_line = fix_paren_arg(lines[n - 1]))
				# so does this one
			else
				[n, n - 1].each do |k|
					next if k < 1 || lines[k - 1].nil?
					new_line = fix_line(lines[k - 1])
					if new_line
						n = k
						break
					end
				end
			end
			break unless new_line
			lines[n - 1] = new_line
			fixed += 1
			err = error_at(lines.join("\n"), name)
		end
		return nil if fixed == 0
		[lines.join("\n"), fixed, err && err[0]]
	end

	# Event scripts (the "Script" command of an event) run with eval while the
	# game plays, so fix_script never sees them. Ruby 1.8 read "foo\\" at the
	# end of a line followed by "(a, b)" on the next one as foo(a, b) (Xenoverse:
	# "fbNewMugshot\\" + "(\"Matilde\",...)"); current Ruby sees "foo (a, b)" and
	# rejects the comma. Only a script the parser rejects is changed, and only
	# if the changed one parses. Returns the fixed script or nil.
	# Also typing slips that break the script in the original game too: the
	# script box wraps long lines, and Xenoverse has calls cut there without
	# the backslash ("_I" + "(\"Bzz...\",...)", map 94), a symbol cut in two
	# (":le" + "ft)", the Sagittopoli shop, map 360) and ":INTL(" for
	# "_INTL(" (map 63). Africanvs: ":MA" + "STERBALL" + "])" (a shop, map 174)
	# and 080, not a number in Ruby. Same rule: only when it does not parse.
	EVENT_SUSPECT = /\w[?!]?\\?\r?\n[ \t]*\(|[a-z_]\w*[?!]?[ \t]+\([^()\n]*,|:INTL\(|:[A-Za-z_]\w*\r?\n[A-Za-z_]\w*\s*[,)\]]|(?<![\w.:#"'])0\d*[89]|[a-z_]\w*[?!]?[ \t]+\([ \t]*\)/
	# "enable_random ()" (Africanvs' random mode): no arguments for Ruby 1.8,
	# one (nil) for current Ruby, and the game stopped. It parses in both.
	EVENT_EMPTY_CALL = /((?:^|[=(,;!])[ \t]*)([a-z_]\w*[?!]?)[ \t]+\([ \t]*\)/
	EVENT_CONTINUED_CALL = /(\w[?!]?)\\\r?\n[ \t]*\(/
	KEYWORDS = %w[and begin case do else elsif end ensure if in not or rescue return then unless until when while yield]
	EVENT_SLIPS = [
		[/\b([a-z_]\w*[?!]?)\r?\n[ \t]*\(/, ->(md) { KEYWORDS.include?(md[1]) ? md[0] : "#{md[1]}(" }],
		[/(?<![\w:]):INTL\(/, '_INTL('],
		[/(,[ \t]*:[A-Za-z_]\w*)\r?\n([A-Za-z_]\w*\s*[,)\]])/, '\\1\\2'],
		[/(?<![\w.:#"'])0+(\d*[89]\d*)\b(?!\.\d)/, '\\1'],
	]

	def self.fix_event_script(src)
		return nil unless src.is_a?(String) && src =~ EVENT_SUSPECT
		@event_cache ||= {}
		return @event_cache[src] if @event_cache.key?(src)
		plain = src
		src = src.gsub(EVENT_EMPTY_CALL) { KEYWORDS.include?($2) ? $& : "#{$1}#{$2}()" }
		fixed = src == plain ? nil : src
		if error_at(src, '(eval)')
			out = src.gsub(EVENT_CONTINUED_CALL, '\\1(')
			EVENT_SLIPS.each do |re, to|
				break unless error_at(out, '(eval)')
				out = to.is_a?(Proc) ? out.gsub(re) { to.call($~) } : out.gsub(re, to)
			end
			if error_at(out, '(eval)')
				r = fix_script(out, '(eval)')
				out = r && r[2].nil? ? r[0] : nil
			end
			fixed = out if out && out != src
		end
		@event_cache.clear if @event_cache.size > 500
		@event_cache[plain.dup.freeze] = fixed
	end

	# Ruby 1.8: "io.read(1)[0]" was the byte as an Integer, now it is a
	# one-character String (e.g. Essentials' OGG length reader used for cries).
	# Only for games that needed the 1.8 syntax fixes (see run_bytes).
	BYTE_READ = /(\.read\(\s*\d+\s*\))\[(\d+)\](?!\s*(?:=[^=]|,|\.\.))/

	# Essentials' StringInput#getc ("ch = @string[@pos]", Ruby 1.8 idiom):
	# read the byte, as 1.8 did. Fixed in the source so it holds whatever the
	# game does to the class later.
	STRING_POS = /@string\[@pos\](?!\s*(?:,|\.\.|=[^=]))/

	# Some 1.8 games add Ruby 1.9 names to String for their own code
	# ("alias getbyte []"): on current Ruby that breaks getbyte everywhere.
	BYTE_ALIAS = /^([ \t]*)(alias[ \t]+(?:getbyte[ \t]+\[\]|setbyte[ \t]+\[\]=|bytesize[ \t]+size)[ \t]*\r?)$/

	# Byte regexps for UTF-8 text (/\xC3[\x80-\x9E]/n: accented capitals) do
	# not match UTF-8 strings any more: use the same characters.
	BYTE_REGEXP = /\/\\x(C[23])\[\\x([89AB]\h)-\\x([89AB]\h)\]\/n\b/i

	def self.utf8_range(lead, first, last)
		base = (lead.hex & 0x1F) << 6
		format('/[\\u%04X-\\u%04X]/', base | (first.hex & 0x3F), base | (last.hex & 0x3F))
	end

	def self.fix_bytes(src)
		count = 0
		src = src.gsub(BYTE_ALIAS) { count += 1; "#{$1}# #{$2}" }
		src = src.gsub(BYTE_REGEXP) { count += 1; utf8_range($1, $2, $3) }
		out = src.gsub(BYTE_READ) { count += 1; "#{$1}.getbyte(#{$2})" }
		out = out.gsub(STRING_POS) { count += 1; '@string.getbyte(@pos)' }
		count > 0 ? [out, count] : nil
	end

	# In Ruby 1.8 "proc { }" was a lambda: "return" inside it ended the block.
	# Now it raises LocalJumpError (Opalo: PField_RoamingPokemon and 73 more,
	# e.g. Cut, Surf, Fly, items in battle). Turn the ones that use return
	# into lambdas, still accepting any number of arguments as 1.8 did.
	# Procs without arguments too: Solar Light's pause menu asks each entry
	# with "proc{ return $Trainer.party.length > 0 }" and closed the game.
	PROC_OPEN = /(?<![\w.:@$])proc(\s*\{\s*+)(?:\|\s*(\w+(?:\s*,\s*\w+)*)\s*\||(?!\|))/

	def self.block_end(src, i)
		depth = 1
		while i < src.length
			case src[i]
			when '"', "'", '`'
				q = src[i]
				i += 1
				i += (src[i] == '\\' ? 2 : 1) while i < src.length && src[i] != q
			when '#'
				i += 1 while i < src.length && src[i] != "\n"
			when '{'
				depth += 1
			when '}'
				depth -= 1
				return i + 1 if depth == 0
			end
			i += 1
		end
		nil
	end

	# On bytes: in a text with accented letters each src[i] counts from the
	# start, and Gadir Deluxe spent minutes here before its first screen.
	def self.fix_procs(src)
		enc = src.encoding
		src = src.b
		count = 0
		out = ''.b
		pos = 0
		while (m = PROC_OPEN.match(src, pos))
			out << src[pos...m.begin(0)]
			stop = block_end(src, m.end(0))
			if stop && src[m.end(0)...stop] =~ /^[^#\n]*\breturn\b/
				args = m[2].to_s.split(',').map { |x| "#{x.strip}=nil," }.join
				out << "lambda#{m[1]}|#{args}*|#{' ' unless m[2]}"
				count += 1
			else
				out << m[0]
			end
			pos = m.end(0)
		end
		count > 0 ? [(out << src[pos..-1]).force_encoding(enc), count] : nil
	end

	def self.run_procs
		$RGSS_SCRIPTS.each_with_index do |s, idx|
			next unless s.is_a?(Array) && s[3].is_a?(String)
			result = fix_procs(s[3])
			next unless result
			name = format('%03d:%s', idx, s[1].to_s)
			if (err = error_at(result[0], name))
				System.puts("[Retrodex] #{name}: proc fix skipped (line #{err[0]})") rescue nil
				next
			end
			s[3] = result[0]
			System.puts("[Retrodex] #{name}: #{result[1]} procs with return fixed (Ruby 1.8)") rescue nil
		end
	rescue Exception => e
		System.puts("[Retrodex] Ruby 1.8 proc fix skipped: #{e.class}: #{e.message}") rescue nil
	end

	# "sprite.opacity -= 32 rescue nil": Ruby 1.8 skipped the whole line when it
	# failed, current Ruby only guards the 32. The quest log of the Easy Questing
	# Interface (Sevii Islands, Africanvs, Solar Light) stopped the game there,
	# on pictures that are not made yet.
	RESCUED = /\A([ \t]*)([@$A-Za-z_](?:[^\n#=]|#\{)*(?:\.\w+|\])[ \t]*(?:\*\*|\|\||&&|<<|>>|[-+*\/%|&^])=(?:[^\n#]|#\{)*?)([ \t]rescue[ \t])/n

	def self.fix_rescues(src)
		bytes = src.b
		out = ''.b
		count = done = pos = 0
		# Only the lines with a rescue in the middle: this runs at every start.
		while (pos = bytes.index(' rescue ', pos))
			first = (bytes.rindex("\n", pos) || -1) + 1
			last = bytes.index("\n", pos) || bytes.length
			if (m = RESCUED.match(bytes[first...last]))
				out << bytes[done...first] << "#{m[1]}(#{m[2]})#{m[3]}" << m.post_match
				done = last
				count += 1
			end
			pos = last
		end
		count > 0 ? [(out << bytes[done..-1]).force_encoding(src.encoding), count] : nil
	end

	def self.run_rescues
		$RGSS_SCRIPTS.each_with_index do |s, idx|
			next unless s.is_a?(Array) && s[3].is_a?(String)
			result = fix_rescues(s[3])
			next unless result
			name = format('%03d:%s', idx, s[1].to_s)
			if (err = error_at(result[0], name))
				System.puts("[Retrodex] #{name}: rescue fix skipped (line #{err[0]})") rescue nil
				next
			end
			s[3] = result[0]
			System.puts("[Retrodex] #{name}: #{result[1]} lines with rescue fixed (Ruby 1.8)") rescue nil
		end
	rescue Exception => e
		System.puts("[Retrodex] Ruby 1.8 rescue fix skipped: #{e.class}: #{e.message}") rescue nil
	end

	# No PC keyboard on a phone (Opalo confirms names only with Enter): use
	# Essentials' on-screen grid of letters, driven by the d-pad.
	# On a PC only while a controller is connected: checked each time.
	KEYBOARD_ENTRY = /^([ \t]*USEKEYBOARDTEXTENTRY[ \t]*=[ \t]*)true\b/
	KEYBOARD_ENTRY_USED = /^([ \t]*(?:els)?if[ \t(]*)USEKEYBOARDTEXTENTRY\b/

	def self.run_text_entry
		$RGSS_SCRIPTS.each do |s|
			next unless s.is_a?(Array) && s[3].is_a?(String)
			fixed = if $RETRODEX_DESKTOP
				s[3].gsub(KEYBOARD_ENTRY_USED) { "#{$1}(USEKEYBOARDTEXTENTRY && RetrodexControls.keyboard?)" }
			else
				s[3].sub(KEYBOARD_ENTRY) { "#{$1}false" }
			end
			next if fixed == s[3]
			s[3] = fixed
			System.puts("[Retrodex] names are entered with the letter grid#{' when a controller is connected' if $RETRODEX_DESKTOP}") rescue nil
		end
	rescue Exception => e
		System.puts("[Retrodex] letter grid not set: #{e.class}: #{e.message}") rescue nil
	end

	# Essentials' FontInstaller copies the game's fonts into the Windows font
	# folder and says the text "will not be optimal" when they are not there.
	# The engine only reads the game's own Fonts folder, so this is never of
	# use: This Gym of Mine and Xenoverse asked for it, and on a PC, where
	# Windows refuses the copy, Xenoverse asked again at every start.
	FONT_INSTALL = /^([ \t]*)def self\.install[ \t]*\r?\n/

	def self.fix_fonts(src)
		return nil unless src.include?('module FontInstaller') && src =~ FONT_INSTALL
		src.sub(FONT_INSTALL) { "#{$&}#{$1}  return\n" }
	end

	def self.run_bytes
		$RGSS_SCRIPTS.each_with_index do |s, idx|
			next unless s.is_a?(Array) && s[3].is_a?(String)
			result = fix_bytes(s[3])
			next unless result
			s[3] = result[0]
			System.puts(format('[Retrodex] %03d:%s: %d byte reads fixed (Ruby 1.8)', idx, s[1].to_s, result[1])) rescue nil
		end
	rescue Exception => e
		System.puts("[Retrodex] Ruby 1.8 byte fix skipped: #{e.class}: #{e.message}") rescue nil
	end

	def self.run
		scripts = $RGSS_SCRIPTS
		return unless scripts.is_a?(Array)
		scripts.each_with_index do |s, idx|
			next unless s.is_a?(Array) && s[3].is_a?(String)
			name = format('%03d:%s', idx, s[1].to_s)
			result = fix_script(s[3], name)
			next unless result
			s[3] = result[0]
			$RETRODEX_RUBY18 = true
			msg = "[Retrodex] #{name}: #{result[1]} Ruby 1.8 lines fixed"
			msg += ", syntax error still at line #{result[2]}" if result[2]
			System.puts(msg) rescue nil
		end
	rescue Exception => e
		System.puts("[Retrodex] Ruby 1.8 fix skipped: #{e.class}: #{e.message}") rescue nil
	end
end

RetrodexRuby18.run

# >>> retrodex-nil-self (tested by modules/retrodex-engine/test/retrodex_nil_self_test.rb)
# The engine runs the game's scripts with self = nil, where RPG Maker XP had
# its "main" object. A method defined outside any class and called from there
# (a handler, another such method) runs on nil too, and nil is frozen since
# Ruby 2.2: writing an @variable stops the game. Opalo's Fly (KleinStudio's
# animation, "@initialy = ..." in pbFlyAnimation) closed the game with
# "can't modify frozen NilClass". Those methods, when they write @variables,
# run on one shared object instead of nil, as they all shared main on RPG
# Maker XP. Called on a real object (from inside a class) nothing changes.
module RetrodexNilSelf
	MAIN = Object.new
	def MAIN.to_s; 'main'; end
	def MAIN.inspect; 'main'; end
	WRITE = /(?<![@\w])@[A-Za-z_]\w*[ \t]*(?:\*\*|<<|>>|\|\||&&|[-+*\/%|&^])?=(?![=~>])/
	TOP_DEF = /^def[ \t]+([A-Za-z_]\w*[?!]?)(?=[ \t(;\r\n])(.*?)^end\b/m
	@wrapped = {}

	# Methods defined at the left margin whose body writes an @variable.
	# Read as bytes: a script with a broken letter must not stop the search.
	def self.names(src)
		src = src.b
		return [] unless src.include?('@') && src.include?('def')
		src.scan(TOP_DEF).select { |_, body| body =~ WRITE }.map { |n, _| n.force_encoding('UTF-8') }.uniq
	end

	def self.wrap(*names)
		names.each do |name|
			sym = name.to_sym
			hidden = Object.private_method_defined?(sym)
			next unless hidden || Object.method_defined?(sym)
			current = Object.instance_method(sym)
			next if current.owner != Object || @wrapped[sym] == current
			old = :"retrodex_nil_self_#{name.to_s.sub(/[?!]\z/) { |c| c == '?' ? '_p' : '_b' }}"
			Object.send(:alias_method, old, sym)
			Object.send(:define_method, sym) do |*args, &block|
				(nil.equal?(self) ? MAIN : self).__send__(old, *args, &block)
			end
			Object.send(:ruby2_keywords, sym)
			Object.send(:private, old)
			Object.send(:private, sym) if hidden
			@wrapped[sym] = Object.instance_method(sym)
		end
	rescue Exception => e
		System.puts("[Retrodex] nil self fix skipped: #{e.class}: #{e.message}") rescue nil
	end

	# Each script wraps its own methods right after defining them.
	def self.run
		return unless $RGSS_SCRIPTS.is_a?(Array)
		$RGSS_SCRIPTS.each_with_index do |s, idx|
			next unless s.is_a?(Array) && s[3].is_a?(String)
			found = names(s[3])
			next if found.empty?
			s[3] = "#{s[3]}\nRetrodexNilSelf.wrap(#{found.map(&:inspect).join(', ')})\n"
			System.puts(format('[Retrodex] %03d:%s: %s run on main, not nil', idx, s[1].to_s, found.join(', '))) rescue nil
		end
	rescue Exception => e
		System.puts("[Retrodex] nil self fix skipped: #{e.class}: #{e.message}") rescue nil
	end
end
RetrodexNilSelf.run
# <<< retrodex-nil-self

# Ruby 1.8: String#[] with one index returned the byte as an Integer; since
# 1.9 it returns a one-character String. Old Essentials reads its binary data
# (dexdata.dat: growth rate, base stats...) through its own StringInput class,
# whose getc is "@string[@pos]", so the values arrive as Strings and the game
# stops with "comparison of String with 6 failed" (PBExperience). Give that
# class its Ruby 1.8 behaviour back when the game script defines it.
module RetrodexStringInput18
	def getc
		c = super
		unless RetrodexStringInput18.instance_variable_get(:@logged)
			RetrodexStringInput18.instance_variable_set(:@logged, true)
			System.puts("[Retrodex] StringInput#getc first value: #{c.inspect} (#{c.class}), " \
				"ancestors #{self.class.ancestors[0, 3].inspect}") rescue nil
		end
		c.is_a?(String) ? c.getbyte(0) : c
	end

	# Marshal.load of current Ruby reads with getbyte (1.8 used getc). In
	# Uranium the class is an IO, whose own getbyte reads a file it never opened.
	def getbyte
		defined?(super) && !is_a?(IO) ? super : getc
	end

	# String#each (lines) no longer exists.
	def each(*args, &block)
		return super if !@string.is_a?(String) || @string.respond_to?(:each)
		begin
			@string.each_line(*args, &block)
		ensure
			@pos = 0
		end
	end

	def self.watch
		@tp = TracePoint.new(:end) do |tp|
			klass = tp.self
			next unless klass.is_a?(Class) && klass.name == 'StringInput'
			next unless klass.method_defined?(:getc)
			klass.prepend(self) unless klass.ancestors.include?(self)
			System.puts("[Retrodex] StringInput#getc returns bytes (Ruby 1.8), getc from " \
				"#{klass.instance_method(:getc).owner}") rescue nil
			@tp.disable
		end
		@tp.enable
	end
end

# Runs Interpreter#pbExecuteScript (Essentials' event scripts) through
# RetrodexRuby18.fix_event_script, for the Ruby 1.8 games only.
module RetrodexEventScript18
	def pbExecuteScript(script, *args, **more)
		fixed = RetrodexRuby18.fix_event_script(script) rescue nil
		if fixed
			unless (@retrodex_event18_logged ||= {})[script.hash]
				@retrodex_event18_logged[script.hash] = true
				System.puts("[Retrodex] event script fixed for Ruby 1.8: #{script[0, 60].inspect}") rescue nil
			end
			script = fixed
		end
		super(script, *args, **more)
	end

	def self.watch
		@tp = TracePoint.new(:end) do |tp|
			klass = tp.self
			next unless klass.is_a?(Class) && klass.name == 'Interpreter'
			next unless klass.method_defined?(:pbExecuteScript)
			klass.prepend(self) unless klass.ancestors.include?(self)
			@tp.disable
		end
		@tp.enable
	end
end

# Xenoverse is a Ruby 1.8 game too, but its scripts are files
# (Data/Scripts/*.rb): RetrodexXeno fixes them as the game reads them.
$RETRODEX_RUBY18_FILES = (RetrodexScriptNames.game_ini =~ /^\s*Title\s*=\s*Xenoverse/i) ? true : false

# Methods that Ruby 1.8 had and current Ruby removed. Added only for games that
# needed the 1.8 syntax fix above, so newer games see standard Ruby.
if $RETRODEX_RUBY18 || $RETRODEX_RUBY18_FILES
	RetrodexRuby18.run_bytes
	RetrodexRuby18.run_procs
	RetrodexRuby18.run_rescues
	RetrodexRuby18.run_text_entry
	RetrodexStringInput18.watch
	RetrodexEventScript18.watch
	class Hash
		alias_method :index, :key unless method_defined?(:index)
	end
	class Object
		TRUE = true unless const_defined?(:TRUE)
		FALSE = false unless const_defined?(:FALSE)
		NIL = nil unless const_defined?(:NIL)
		alias_method :id, :object_id unless method_defined?(:id)
		alias_method :type, :class unless method_defined?(:type)
	end
	class Array
		def nitems; count { |x| !x.nil? }; end unless method_defined?(:nitems)
		alias_method :choice, :sample unless method_defined?(:choice)
		alias_method :indexes, :values_at unless method_defined?(:indexes)
		alias_method :indices, :values_at unless method_defined?(:indices)
	end
	class Hash
		alias_method :indexes, :values_at unless method_defined?(:indexes)
		alias_method :indices, :values_at unless method_defined?(:indices)
	end
end

# >>> retrodex-sprintf (tested by modules/retrodex-engine/test/retrodex_sprintf_test.rb)
# Ruby 1.8 (RPG Maker XP) printed a "%" at the end of a format as it is:
# sprintf("%d%", 95) was "95%". Current Ruby stops the game with
# "incomplete format specifier" (This Gym of Mine, move accuracy in the
# summary screen when learning a move). Only the format that Ruby rejects
# for that reason is retried, with the last "%" doubled.
module RetrodexSprintf
	def self.retry?(e, fmt)
		e.message.start_with?('incomplete format specifier') && fmt.is_a?(String) &&
			fmt[/%+\z/].to_s.length.odd?
	end
end
module Kernel
	alias_method :retrodex_sprintf18, :sprintf
	alias_method :retrodex_format18, :format
	private :retrodex_sprintf18, :retrodex_format18
	private def sprintf(fmt, *args)
		retrodex_sprintf18(fmt, *args)
	rescue ArgumentError => e
		raise unless RetrodexSprintf.retry?(e, fmt)
		retrodex_sprintf18(fmt + '%', *args)
	end
	private def format(fmt, *args)
		retrodex_format18(fmt, *args)
	rescue ArgumentError => e
		raise unless RetrodexSprintf.retry?(e, fmt)
		retrodex_format18(fmt + '%', *args)
	end
end
class String
	alias_method :retrodex_percent18, :%
	def %(args)
		retrodex_percent18(args)
	rescue ArgumentError => e
		raise unless RetrodexSprintf.retry?(e, self)
		(self + '%').retrodex_percent18(args)
	end
end
# <<< retrodex-sprintf

# >>> retrodex-save-check (tested by modules/retrodex-engine/test/retrodex_save_check_test.rb)
# A save made by another version of the game (or by another game) holds
# classes this game does not define: Marshal.load stops with "undefined
# class/module X". Essentials catches it in its own Marshal.load wrapper
# (SpriteWindow) and prints the whole backtrace with p, once for every object
# of the file (8-9 long technical popups on Xenoverse), then offers to delete
# the save and start a new game. Here the player gets ONE clear message in the
# app's language instead, and the technical popups of that file are only
# logged. Nothing is moved or deleted: what happens to the save is still the
# game's choice. Defined on Marshal itself (no prepend) so that the game's
# "alias oldload load" wraps it.
module RetrodexSaveCheck
	TEXTS = {
		'it' => "Salvataggio non compatibile\n\nIl salvataggio di questo gioco \u00e8 stato creato con un'altra versione del gioco (o con un altro gioco): contiene dati che questa versione non conosce (%s), quindi non si pu\u00f2 caricare.\n\nSe il gioco chiede di cancellarlo, rispondi S\u00ec per iniziare una nuova partita.",
		'en' => "Incompatible save\n\nThis game's save was made with another version of the game (or with another game): it holds data this version does not know (%s), so it cannot be loaded.\n\nIf the game asks to delete it, answer Yes to start a new game.",
		'es' => "Partida guardada no compatible\n\nLa partida guardada de este juego se cre\u00f3 con otra versi\u00f3n del juego (o con otro juego): contiene datos que esta versi\u00f3n no conoce (%s), as\u00ed que no se puede cargar.\n\nSi el juego pide borrarla, responde S\u00ed para empezar una partida nueva.",
		'fr' => "Sauvegarde incompatible\n\nLa sauvegarde de ce jeu a \u00e9t\u00e9 cr\u00e9\u00e9e avec une autre version du jeu (ou avec un autre jeu) : elle contient des donn\u00e9es que cette version ne conna\u00eet pas (%s), elle ne peut donc pas \u00eatre charg\u00e9e.\n\nSi le jeu propose de la supprimer, r\u00e9ponds Oui pour commencer une nouvelle partie.",
	}
	UNDEFINED = /\Aundefined class\/module (\S+)/
	@bad = {}      # save path => true once it held an unknown class
	@hidden = []   # messages of those errors (the game prints them with p)
	@told = false
	class << self
		attr_accessor :show
	end
	# How the message is shown (print = the engine's message box).
	self.show = ->(text) { Kernel.instance_method(:print).bind_call(Object.new, text) }

	def self.lang
		code = $RETRODEX_LANG.to_s.downcase
		TEXTS.key?(code) ? code : 'en'
	end

	# A save file: an .rxdata/.rvdata/.rvdata2 outside the game's Data folder.
	def self.save_path(port)
		return nil unless port.is_a?(File)
		path = port.path.to_s
		return nil unless path =~ /\.(rxdata|rvdata2?)\z/i
		return nil if path =~ %r{(\A|[/\\])Data[/\\]}i
		path
	end

	def self.failed(port, e)
		path = save_path(port)
		return unless path
		m = e.message.to_s[UNDEFINED, 1]
		if m
			@bad[path] = true
			unless @told
				@told = true
				System.puts("[Retrodex] save made by another game version: #{path} (#{e.message})") if defined?(System) && System.respond_to?(:puts)
				show.call(format(TEXTS[lang], m)) rescue nil
			end
		end
		return unless @bad[path]
		@hidden << e.message.to_s
		@hidden.shift while @hidden.size > 50
	end

	# p([ExceptionClass, message, backtrace]) of an error already explained.
	def self.hide?(args)
		return false unless args.size == 1 && args[0].is_a?(Array)
		a = args[0]
		a[0].is_a?(Class) && a[0] <= Exception && a[1].is_a?(String) && @hidden.include?(a[1])
	end
end
class << Marshal
	alias_method :retrodex_save_load, :load unless method_defined?(:retrodex_save_load)
	def load(port, *args)
		retrodex_save_load(port, *args)
	rescue Exception => e
		RetrodexSaveCheck.failed(port, e) rescue nil
		raise
	end
end
module Kernel
	alias_method :retrodex_save_p, :p unless method_defined?(:retrodex_save_p) || private_method_defined?(:retrodex_save_p)
	private :retrodex_save_p
	private def p(*args)
		if RetrodexSaveCheck.hide?(args)
			System.puts("[Retrodex] hidden: #{args[0][0]}: #{args[0][1]}") if defined?(System) && System.respond_to?(:puts)
			return args[0]
		end
		retrodex_save_p(*args)
	end
end
# <<< retrodex-save-check

# >>> retrodex-silent-midi (tested by modules/retrodex-engine/test/retrodex_games_test.rb)
# A MIDI file with no length at all (only meta events, e.g. Xenoverse's
# Audio/BGM/blank.mid, played to silence the music) makes the engine's MIDI
# player loop forever without advancing when it is played as looped music:
# the next bgm_stop then waits for it and the game hangs. Engine patch 0013
# fixes the player; until every installed engine has it, such a file is
# played as what it is, silence: the music stops.
module RetrodexSilentMidi
	OTHER = %w[.ogg .mp3 .wav .wma .flac .opus]

	def self.silent?(name)
		@cache ||= {}
		key = name.to_s
		return @cache[key] if @cache.key?(key)
		@cache[key] = check(key)
	end

	def self.check(name)
		path = name if name =~ /\.midi?\z/i
		unless path
			return false if OTHER.any? { |e| File.file?(name + e) }
			path = %w[.mid .midi].map { |e| name + e }.find { |f| File.file?(f) }
		end
		path && File.file?(path) ? no_length?(File.binread(path)) : false
	rescue Exception
		false
	end

	# true when every track is made of events at delta 0 only.
	def self.no_length?(d)
		return false unless d.byteslice(0, 4) == 'MThd'
		pos = 8 + d.byteslice(4, 4).unpack1('N')
		tracks = 0
		while pos + 8 <= d.bytesize
			id = d.byteslice(pos, 4)
			len = d.byteslice(pos + 4, 4).unpack1('N')
			pos += 8
			if id == 'MTrk'
				tracks += 1
				return false unless track_no_length?(d, pos, [pos + len, d.bytesize].min)
			end
			pos += len
		end
		tracks > 0
	end

	def self.vlq(d, i)
		v = 0
		4.times do
			b = d.getbyte(i)
			return [nil, i] unless b
			i += 1
			v = (v << 7) | (b & 0x7f)
			return [v, i] if b < 0x80
		end
		[v, i]
	end

	def self.track_no_length?(d, i, stop)
		status = 0
		while i < stop
			delta, i = vlq(d, i)
			return false if delta.nil? || delta > 0
			b = d.getbyte(i)
			return true unless b
			if b == 0xFF
				len, i = vlq(d, i + 2)
				return false if len.nil?
				i += len
			elsif b == 0xF0 || b == 0xF7
				len, i = vlq(d, i + 1)
				return false if len.nil?
				i += len
			else
				if b >= 0x80
					status = b
					i += 1
				end
				i += [0xC0, 0xD0].include?(status & 0xF0) ? 1 : 2
			end
		end
		true
	end

	# Wrapped the RGSS way (alias + new method), not with prepend: a game
	# that does "alias old_bgm_play bgm_play" and calls old_bgm_play from its
	# own bgm_play (Pokemon Insurgence, 038:Audio, report 78) made the
	# prepended super call the game's method again, without end
	# (SystemStackError at the first music).
	def self.wrap(audio)
		k = audio.singleton_class
		[[:bgm_play, :bgm_stop], [:bgs_play, :bgs_stop]].each do |play, stop|
			old = :"retrodex_#{play}"
			next if k.method_defined?(old) || !k.method_defined?(play)
			k.send(:alias_method, old, play)
			k.send(:define_method, play) do |name, *args, &block|
				return send(stop) if RetrodexSilentMidi.silent?(name)
				send(old, name, *args, &block)
			end
		end
	end
end

RetrodexSilentMidi.wrap(Audio) if defined?(Audio)
# <<< retrodex-silent-midi

# >>> retrodex-discord
# Discord Rich Presence does not exist on Android. Games made for mkxp-z on PC
# (e.g. Pokemon Reborn) ship the Discord Ruby extension as a Windows DLL
# (gems/discord.so) and load it with require 'discord'. On a phone that raises
# LoadError, which their script loaders do not rescue, so the game would close
# at start. When, and only when, the real extension cannot be loaded, provide
# the same Discord module doing nothing and never connected (as on JoiPlay).
module RetrodexDiscord
	module Offline
		def self.connected?; false; end
		def self.connect(*); false; end
		def self.disconnect(*); nil; end
		def self.update(*); nil; end
		def self.update_activity(*); nil; end
		def self.clear_activity(*); nil; end
		def self.method_missing(*); nil; end
		def self.respond_to_missing?(*); true; end
	end

	def self.name?(feature)
		File.basename(feature.to_s).sub(/\.(so|rb|bundle|dll)\z/i, '') == 'discord'
	end

	def self.install
		Object.const_set(:Discord, Offline) unless Object.const_defined?(:Discord)
		System.puts('[Retrodex] Discord is not available on Android: rich presence off') rescue nil
		false
	end
end

module Kernel
	alias_method :__retrodex_require, :require
	private :__retrodex_require
	def require(feature)
		# The Windows app: the game's extension is made for another Ruby build.
		return RetrodexDiscord.install if $RETRODEX_DESKTOP && RetrodexDiscord.name?(feature)
		__retrodex_require(feature)
	rescue LoadError
		raise unless RetrodexDiscord.name?(feature)
		RetrodexDiscord.install
	end
	private :require
end
# <<< retrodex-discord

# >>> retrodex-ruby-library (tested by modules/retrodex-engine/test/retrodex_ruby_library_test.rb)
# Ruby's Pathname is half in C, inside the engine, and half in pathname.rb,
# which phones have only if the game brings it. Without it a Pathname has no
# parent, no "+" and no children: Rejuvenation 14 in its JoiPlay edition stopped
# at the title, looking for the saves of the author's other game (report 274).
# This is that half, from Ruby 3.1 (pathname.rb, Copyright (C) Akinori MUSHA and
# Tanaka Akira; Ruby's licence).
# The same game asks for rubygems when it opens a save, only to compare two
# versions (report 277): a game that did not bring it gets Gem::Version, also
# from Ruby 3.1 (rubygems/version.rb; Ruby's licence or MIT).
module RetrodexRubyLibrary
	def self.complete(feature)
		return if !defined?(::Pathname) || ::Pathname.method_defined?(:parent)
		# pathname.rb asks for the C half first: it is about to bring its own.
		return if feature.to_s == 'pathname.so' && ($LOAD_PATH.resolve_feature_path('pathname') rescue nil)&.first == :rb
		TOPLEVEL_BINDING.eval(SOURCE, 'retrodex/pathname.rb')
	end

	# Only for a rubygems that is not there: one that fails inside says so.
	def self.gems?(feature, error)
		feature.to_s.match?(%r{\Arubygems(/version)?(\.rb)?\z}) && error.path == feature.to_s
	end

	def self.gems
		return false if defined?(::Gem::Version)
		TOPLEVEL_BINDING.eval(VERSION, 'retrodex/rubygems/version.rb')
		true
	end

	SOURCE = <<'PATHNAME'
class Pathname
	TO_PATH = :to_path
	SAME_PATHS = if File::FNM_SYSCASE.nonzero?
		proc {|a, b| a.casecmp(b) == 0}
	else
		proc {|a, b| a == b}
	end
	if File::ALT_SEPARATOR
		SEPARATOR_LIST = "#{Regexp.quote File::ALT_SEPARATOR}#{Regexp.quote File::SEPARATOR}"
		SEPARATOR_PAT = /[#{SEPARATOR_LIST}]/
	else
		SEPARATOR_LIST = "#{Regexp.quote File::SEPARATOR}"
		SEPARATOR_PAT = /#{Regexp.quote File::SEPARATOR}/
	end
	if File.dirname('A:') == 'A:.' # DOSish drive letter
		ABSOLUTE_PATH = /\A(?:[A-Za-z]:|#{SEPARATOR_PAT})/o
	else
		ABSOLUTE_PATH = /\A#{SEPARATOR_PAT}/o
	end
	private_constant :ABSOLUTE_PATH
	def chop_basename(path)
		base = File.basename(path)
		if /\A#{SEPARATOR_PAT}?\z/o.match?(base)
			return nil
		else
			return path[0, path.rindex(base)], base
		end
	end
	private :chop_basename
	def split_names(path)
		names = []
		while r = chop_basename(path)
			path, basename = r
			names.unshift basename
		end
		return path, names
	end
	private :split_names
	def prepend_prefix(prefix, relpath)
		if relpath.empty?
			File.dirname(prefix)
		elsif /#{SEPARATOR_PAT}/o.match?(prefix)
			prefix = File.dirname(prefix)
			prefix = File.join(prefix, "") if File.basename(prefix + 'a') != 'a'
			prefix + relpath
		else
			prefix + relpath
		end
	end
	private :prepend_prefix
	def cleanpath(consider_symlink=false)
		if consider_symlink
			cleanpath_conservative
		else
			cleanpath_aggressive
		end
	end
	def cleanpath_aggressive
		path = @path
		names = []
		pre = path
		while r = chop_basename(pre)
			pre, base = r
			case base
			when '.'
			when '..'
				names.unshift base
			else
				if names[0] == '..'
					names.shift
				else
					names.unshift base
				end
			end
		end
		pre.tr!(File::ALT_SEPARATOR, File::SEPARATOR) if File::ALT_SEPARATOR
		if /#{SEPARATOR_PAT}/o.match?(File.basename(pre))
			names.shift while names[0] == '..'
		end
		self.class.new(prepend_prefix(pre, File.join(*names)))
	end
	private :cleanpath_aggressive
	def has_trailing_separator?(path)
		if r = chop_basename(path)
			pre, basename = r
			pre.length + basename.length < path.length
		else
			false
		end
	end
	private :has_trailing_separator?
	def add_trailing_separator(path)
		if File.basename(path + 'a') == 'a'
			path
		else
			File.join(path, "") # xxx: Is File.join is appropriate to add separator?
		end
	end
	private :add_trailing_separator
	def del_trailing_separator(path)
		if r = chop_basename(path)
			pre, basename = r
			pre + basename
		elsif /#{SEPARATOR_PAT}+\z/o =~ path
			$` + File.dirname(path)[/#{SEPARATOR_PAT}*\z/o]
		else
			path
		end
	end
	private :del_trailing_separator
	def cleanpath_conservative
		path = @path
		names = []
		pre = path
		while r = chop_basename(pre)
			pre, base = r
			names.unshift base if base != '.'
		end
		pre.tr!(File::ALT_SEPARATOR, File::SEPARATOR) if File::ALT_SEPARATOR
		if /#{SEPARATOR_PAT}/o.match?(File.basename(pre))
			names.shift while names[0] == '..'
		end
		if names.empty?
			self.class.new(File.dirname(pre))
		else
			if names.last != '..' && File.basename(path) == '.'
				names << '.'
			end
			result = prepend_prefix(pre, File.join(*names))
			if /\A(?:\.|\.\.)\z/ !~ names.last && has_trailing_separator?(path)
				self.class.new(add_trailing_separator(result))
			else
				self.class.new(result)
			end
		end
	end
	private :cleanpath_conservative
	def parent
		self + '..'
	end
	def mountpoint?
		begin
			stat1 = self.lstat
			stat2 = self.parent.lstat
			stat1.dev != stat2.dev || stat1.ino == stat2.ino
		rescue Errno::ENOENT
			false
		end
	end
	def root?
		chop_basename(@path) == nil && /#{SEPARATOR_PAT}/o.match?(@path)
	end
	def absolute?
		ABSOLUTE_PATH.match? @path
	end
	def relative?
		!absolute?
	end
	def each_filename # :yield: filename
		return to_enum(__method__) unless block_given?
		_, names = split_names(@path)
		names.each {|filename| yield filename }
		nil
	end
	def descend
		return to_enum(__method__) unless block_given?
		vs = []
		ascend {|v| vs << v }
		vs.reverse_each {|v| yield v }
		nil
	end
	def ascend
		return to_enum(__method__) unless block_given?
		path = @path
		yield self
		while r = chop_basename(path)
			path, = r
			break if path.empty?
			yield self.class.new(del_trailing_separator(path))
		end
	end
	def +(other)
		other = Pathname.new(other) unless Pathname === other
		Pathname.new(plus(@path, other.to_s))
	end
	alias / +
	def plus(path1, path2) # -> path
		prefix2 = path2
		index_list2 = []
		basename_list2 = []
		while r2 = chop_basename(prefix2)
			prefix2, basename2 = r2
			index_list2.unshift prefix2.length
			basename_list2.unshift basename2
		end
		return path2 if prefix2 != ''
		prefix1 = path1
		while true
			while !basename_list2.empty? && basename_list2.first == '.'
				index_list2.shift
				basename_list2.shift
			end
			break unless r1 = chop_basename(prefix1)
			prefix1, basename1 = r1
			next if basename1 == '.'
			if basename1 == '..' || basename_list2.empty? || basename_list2.first != '..'
				prefix1 = prefix1 + basename1
				break
			end
			index_list2.shift
			basename_list2.shift
		end
		r1 = chop_basename(prefix1)
		if !r1 && (r1 = /#{SEPARATOR_PAT}/o.match?(File.basename(prefix1)))
			while !basename_list2.empty? && basename_list2.first == '..'
				index_list2.shift
				basename_list2.shift
			end
		end
		if !basename_list2.empty?
			suffix2 = path2[index_list2.first..-1]
			r1 ? File.join(prefix1, suffix2) : prefix1 + suffix2
		else
			r1 ? prefix1 : File.dirname(prefix1)
		end
	end
	private :plus
	def join(*args)
		return self if args.empty?
		result = args.pop
		result = Pathname.new(result) unless Pathname === result
		return result if result.absolute?
		args.reverse_each {|arg|
			arg = Pathname.new(arg) unless Pathname === arg
			result = arg + result
			return result if result.absolute?
		}
		self + result
	end
	def children(with_directory=true)
		with_directory = false if @path == '.'
		result = []
		Dir.foreach(@path) {|e|
			next if e == '.' || e == '..'
			if with_directory
				result << self.class.new(File.join(@path, e))
			else
				result << self.class.new(e)
			end
		}
		result
	end
	def each_child(with_directory=true, &b)
		children(with_directory).each(&b)
	end
	def relative_path_from(base_directory)
		base_directory = Pathname.new(base_directory) unless base_directory.is_a? Pathname
		dest_directory = self.cleanpath.to_s
		base_directory = base_directory.cleanpath.to_s
		dest_prefix = dest_directory
		dest_names = []
		while r = chop_basename(dest_prefix)
			dest_prefix, basename = r
			dest_names.unshift basename if basename != '.'
		end
		base_prefix = base_directory
		base_names = []
		while r = chop_basename(base_prefix)
			base_prefix, basename = r
			base_names.unshift basename if basename != '.'
		end
		unless SAME_PATHS[dest_prefix, base_prefix]
			raise ArgumentError, "different prefix: #{dest_prefix.inspect} and #{base_directory.inspect}"
		end
		while !dest_names.empty? &&
					!base_names.empty? &&
					SAME_PATHS[dest_names.first, base_names.first]
			dest_names.shift
			base_names.shift
		end
		if base_names.include? '..'
			raise ArgumentError, "base_directory has ..: #{base_directory.inspect}"
		end
		base_names.fill('..')
		relpath_names = base_names + dest_names
		if relpath_names.empty?
			Pathname.new('.')
		else
			Pathname.new(File.join(*relpath_names))
		end
	end
end
class Pathname
	def find(ignore_error: true) # :yield: pathname
		return to_enum(__method__, ignore_error: ignore_error) unless block_given?
		require 'find'
		if @path == '.'
			Find.find(@path, ignore_error: ignore_error) {|f| yield self.class.new(f.sub(%r{\A\./}, '')) }
		else
			Find.find(@path, ignore_error: ignore_error) {|f| yield self.class.new(f) }
		end
	end
end
class Pathname
	autoload(:FileUtils, 'fileutils')
	def mkpath(mode: nil)
		FileUtils.mkpath(@path, mode: mode)
		nil
	end
	def rmtree
		FileUtils.rm_r(@path)
		nil
	end
end
PATHNAME

	VERSION = <<'VERSION'
module Gem
end
class Gem::Version
	include Comparable
	VERSION_PATTERN = '[0-9]+(?>\.[0-9a-zA-Z]+)*(-[0-9A-Za-z-]+(\.[0-9A-Za-z-]+)*)?'.freeze
	ANCHORED_VERSION_PATTERN = /\A\s*(#{VERSION_PATTERN})?\s*\z/.freeze
	def version
		@version.dup
	end
	alias to_s version
	def self.correct?(version)
		!!(version.to_s =~ ANCHORED_VERSION_PATTERN)
	end
	def self.create(input)
		if self === input
			input
		elsif input.nil?
			nil
		else
			new input
		end
	end
	@@all = {}
	@@bump = {}
	@@release = {}
	def self.new(version)
		return super unless Gem::Version == self
		@@all[version] ||= super
	end
	def initialize(version)
		unless self.class.correct?(version)
			raise ArgumentError, "Malformed version number string #{version}"
		end
		version = 0 if version.is_a?(String) && version =~ /\A\s*\Z/
		@version = version.to_s.strip.gsub("-",".pre.")
		@segments = nil
	end
	def bump
		@@bump[self] ||= begin
			segments = self.segments
			segments.pop while segments.any? {|s| String === s }
			segments.pop if segments.size > 1
			segments[-1] = segments[-1].succ
			self.class.new segments.join(".")
		end
	end
	def eql?(other)
		self.class === other && @version == other._version
	end
	def hash
		canonical_segments.hash
	end
	def inspect
		"#<#{self.class} #{version.inspect}>"
	end
	def marshal_dump
		[version]
	end
	def marshal_load(array)
		initialize array[0]
	end
	def prerelease?
		unless instance_variable_defined? :@prerelease
			@prerelease = !!(@version =~ /[a-zA-Z]/)
		end
		@prerelease
	end
	def release
		@@release[self] ||= if prerelease?
			segments = self.segments
			segments.pop while segments.any? {|s| String === s }
			self.class.new segments.join(".")
		else
			self
		end
	end
	def segments
		_segments.dup
	end
	def <=>(other)
		return self <=> self.class.new(other) if (String === other) && self.class.correct?(other)
		return unless Gem::Version === other
		return 0 if @version == other._version || canonical_segments == other.canonical_segments
		lhsegments = canonical_segments
		rhsegments = other.canonical_segments
		lhsize = lhsegments.size
		rhsize = rhsegments.size
		limit  = (lhsize > rhsize ? lhsize : rhsize) - 1
		i = 0
		while i <= limit
			lhs, rhs = lhsegments[i] || 0, rhsegments[i] || 0
			i += 1
			next      if lhs == rhs
			return -1 if String  === lhs && Numeric === rhs
			return  1 if Numeric === lhs && String  === rhs
			return lhs <=> rhs
		end
		return 0
	end
	def canonical_segments
		@canonical_segments ||=
			_split_segments.map! do |segments|
				segments.reverse_each.drop_while {|s| s == 0 }.reverse
			end.reduce(&:concat)
	end
	def freeze
		prerelease?
		canonical_segments
		super
	end
	protected
	def _version
		@version
	end
	def _segments
		@segments ||= @version.scan(/[0-9]+|[a-z]+/i).map do |s|
			/^\d+$/ =~ s ? s.to_i : s
		end.freeze
	end
	def _split_segments
		string_start = _segments.index {|s| s.is_a?(String) }
		string_segments = segments
		numeric_segments = string_segments.slice!(0, string_start || string_segments.size)
		return numeric_segments, string_segments
	end
end
VERSION
end

module Kernel
	alias_method :__retrodex_library_require, :require
	private :__retrodex_library_require
	def require(feature)
		loaded = __retrodex_library_require(feature)
		RetrodexRubyLibrary.complete(feature)
		loaded
	rescue LoadError => e
		raise unless RetrodexRubyLibrary.gems?(feature, e)
		RetrodexRubyLibrary.gems
	end
	private :require
end
RetrodexRubyLibrary.complete(nil)
# <<< retrodex-ruby-library

# >>> retrodex-linked (tested by modules/retrodex-engine/test/retrodex_linked_test.rb)
# On iPhone Ruby's own extensions (socket, io/wait, stringio...) are part of the
# engine, and Ruby can set up each of them only once per process. After a game
# engine patch 0105 takes away what the game had loaded, so in the next game
# require 'socket' stopped with "cannot load such file -- socket.so" (Anil,
# opened again without closing Retrodex: report 196). Here what an extension
# adds to Ruby is kept aside when it is loaded, and given back, as it was then,
# to the next game that asks for it. The store is in the engine's
# $__retrodex_base, which outlives the games; on Android and on computers there
# is none, each game has its own Ruby, and nothing changes.
module RetrodexLinked
	STORE = $__retrodex_base.is_a?(Hash) && $__retrodex_base[:meths] ? ($__retrodex_base[:retrodex_linked] ||= {}) : nil

	def self.key(feature)
		feature.to_s.sub(/\.so\z/, '')
	end

	# Only what can be an extension: the rest is Ruby files.
	def self.candidate?(feature)
		f = feature.to_s
		return false if f.start_with?('/', '.') || f.end_with?('.rb') || $LOADED_FEATURES.include?("#{key(f)}.so")
		return true if f.end_with?('.so')
		found = ($LOAD_PATH.resolve_feature_path(f) rescue nil)
		!(found && found[0] == :rb)
	end

	def self.modules
		ObjectSpace.each_object(Module).reject(&:singleton_class?)
	end

	# Constants, methods and class methods of each module.
	def self.picture(mods)
		meths = $__retrodex_base[:meths]
		mods.each_with_object({}.compare_by_identity) do |m, h|
			h[m] = [m.constants(false), meths.(m), meths.(m.singleton_class)]
		end
	end

	def self.record(feature)
		loaded = $LOADED_FEATURES.dup
		there = {}.compare_by_identity
		modules.each { |m| there[m] = true }
		before = picture($__retrodex_base[:mods].keys)
		result = yield
		return result unless result && ($LOADED_FEATURES - loaded).any? { |f| f.end_with?('.so') }
		added = picture(before.keys).map do |m, (consts, im, sm)|
			was = before[m]
			[m, (consts - was[0]).map { |c| [c, m.const_get(c, false)] }, changed(im, was[1]), changed(sm, was[2])]
		end
		STORE[key(feature)] = {
			features: $LOADED_FEATURES - loaded,
			added: added.reject { |_, *what| what.all?(&:empty?) },
			own: picture(modules.reject { |m| there[m] })
		}
		result
	end

	def self.changed(now, was)
		now.reject { |n, (v, um)| was[n] && was[n][0] == v && was[n][1] == um }
	end

	def self.define(mod, methods)
		methods.each do |n, (v, um)|
			mod.send(:define_method, n, um)
			mod.send(v, n)
		end
	end

	def self.give_back(feature)
		kept = STORE[key(feature)] or return false
		# The extension's own classes, without what the previous game put in them.
		kept[:own].each do |m, (consts, im, sm)|
			(m.constants(false) - consts).each { |c| m.send(:remove_const, c) }
			[[m, im], [m.singleton_class, sm]].each do |k, saved|
				now = $__retrodex_base[:meths].(k)
				(now.keys - saved.keys).each { |n| k.send(:remove_method, n) }
				define(k, changed(saved, now))
			end
		end
		kept[:added].each do |m, consts, im, sm|
			consts.each { |c, value| m.const_set(c, value) unless m.const_defined?(c, false) }
			define(m, im)
			define(m.singleton_class, sm)
		end
		$LOADED_FEATURES.concat(kept[:features] - $LOADED_FEATURES)
		System.puts("[Retrodex] #{feature}: given back from the previous game") if defined?(System)
		true
	end
end

if RetrodexLinked::STORE
	module Kernel
		alias_method :__retrodex_linked_require, :require
		private :__retrodex_linked_require
		def require(feature)
			return __retrodex_linked_require(feature) unless RetrodexLinked.candidate?(feature)
			begin
				RetrodexLinked.record(feature) { __retrodex_linked_require(feature) }
			rescue LoadError
				raise unless RetrodexLinked.give_back(feature)
				true
			end
		end
		private :require
	end
end
# <<< retrodex-linked

# >>> retrodex-controls (drawn by modules/retrodex-engine/test/render_pages.rb)
# Pages that Retrodex draws inside games to show the phone buttons, in the
# app's language ($RETRODEX_LANG, set by the app before the preload; English
# when the language has no texts). Used by Opalo, Reborn and Fire Ash.
module RetrodexControls
	BG = Color.new(27, 19, 64)
	STAR = Color.new(61, 47, 126)
	FRAME = Color.new(91, 63, 217)
	INNER = Color.new(51, 38, 110)
	MINT = Color.new(124, 255, 196)
	DARK = Color.new(22, 11, 58)
	WHITE = Color.new(248, 248, 248)
	SHADOW = Color.new(11, 6, 32)
	PILL = Color.new(86, 70, 160)

	BUTTON_COLORS = {
		'A' => [Color.new(124, 255, 196), DARK],
		'B' => [Color.new(255, 122, 168), DARK],
		'X' => [Color.new(122, 98, 240), WHITE],
		'Y' => [Color.new(255, 209, 102), DARK],
	}

	# Texts shared by every page. Game texts live in each game's module.
	TEXTS = {
		'it' => { title: 'COMANDI', back: 'Premi A o B per tornare al gioco', continue: 'Premi A per continuare' },
		'en' => { title: 'CONTROLS', back: 'Press A or B to go back to the game', continue: 'Press A to continue' },
		'es' => { title: 'CONTROLES', back: 'Pulsa A o B para volver al juego', continue: 'Pulsa A para continuar' },
		'fr' => { title: 'COMMANDES', back: 'Appuie sur A ou B pour revenir au jeu', continue: 'Appuie sur A pour continuer' },
	}

	def self.lang
		code = $RETRODEX_LANG.to_s.downcase
		TEXTS.key?(code) ? code : 'en'
	end

	# table: { 'it' => ..., 'en' => ..., 'es' => ..., 'fr' => ... }; the app's
	# language, else English.
	def self.pick(table)
		keys(table[lang] || table['en'])
	end

	# "{A}" in a text is a phone button: its name here, or its key on a PC.
	def self.keys(text)
		return text.map { |t| keys(t) } if text.is_a?(Array)
		return text unless text.is_a?(String)
		text.gsub(/\{(A|B|X|Y|L|R|SELECT|START)\}/) { label($1) }
	end

	# The title's "PRESS ENTER".
	PRESS = { 'it' => 'PREMI {A}', 'en' => 'PRESS {A}', 'es' => 'PULSA {A}', 'fr' => 'APPUIE SUR {A}' }
	PC_PRESS = { 'it' => 'PREMI INVIO', 'en' => 'PRESS ENTER', 'es' => 'PULSA INTRO', 'fr' => "APPUIE SUR ENTR\u00c9E" }

	def self.press
		pick(keyboard? ? PC_PRESS : PRESS)
	end

	# On a PC without a controller the pages show the keys instead of the phone
	# buttons they stand for.
	PC_KEYS = { 'A' => 'C', 'B' => 'X', 'X' => 'Z', 'Y' => 'D', 'L' => 'Q', 'R' => 'W', 'SELECT' => 'A', 'START' => 'Z' }
	PC_TEXTS = {
		'it' => { title: 'COMANDI', back: 'Premi C o X per tornare al gioco', continue: 'Premi C per continuare' },
		'en' => { title: 'CONTROLS', back: 'Press C or X to go back to the game', continue: 'Press C to continue' },
		'es' => { title: 'CONTROLES', back: 'Pulsa C o X para volver al juego', continue: 'Pulsa C para continuar' },
		'fr' => { title: 'COMMANDES', back: 'Appuie sur C ou X pour revenir au jeu', continue: 'Appuie sur C pour continuer' },
	}
	# Page with both columns: the title of each, and the keys with two names.
	PC_COLUMNS = {
		'it' => %w[Tastiera Telefono], 'en' => %w[Keyboard Phone],
		'es' => ['Teclado', "Tel\u00e9fono"], 'fr' => ['Clavier', "T\u00e9l\u00e9phone"],
	}
	PC_LONG = {
		'it' => { :dpad => 'Frecce', 'A' => 'C / Invio', 'B' => 'X / Esc' },
		'en' => { :dpad => 'Arrows', 'A' => 'C / Enter', 'B' => 'X / Esc' },
		'es' => { :dpad => 'Flechas', 'A' => 'C / Intro', 'B' => 'X / Esc' },
		'fr' => { :dpad => "Fl\u00e8ches", 'A' => "C / Entr\u00e9e", 'B' => "X / \u00c9chap" },
	}
	PC_TYPE_HELP = {
		'it' => ["Scrivi con la tastiera.\nInvio conferma, Esc annulla.", "Scrivi con la tastiera.\nInvio per confermare."],
		'en' => ["Type with the keyboard.\nEnter confirms, Esc cancels.", "Type with the keyboard.\nEnter to confirm."],
		'es' => ["Escribe con el teclado.\nIntro confirma, Esc cancela.", "Escribe con el teclado.\nIntro para confirmar."],
		'fr' => ["\u00c9cris avec le clavier.\nEntr\u00e9e confirme, \u00c9chap annule.", "\u00c9cris avec le clavier.\nEntr\u00e9e pour confirmer."],
	}
	# Remarks true only on a phone: START is a second button for the menu, A
	# confirms typed texts too (on a PC, Enter).
	PHONE_ONLY = /[ ]?\([^()]*(?:START|anche i testi|typed text|textos|textes)[^()]*\)/

	def self.keyboard?
		$RETRODEX_DESKTOP && !RetrodexPad.connected?
	end

	# Text with the phone's buttons, or the game's own where its keys are played.
	def self.keys_or(phone, pc)
		keyboard? ? pc : phone
	end

	# The key's own name: on a French keyboard the key at Q's place is A. The app
	# reads the names from the keyboard in use ($RETRODEX_KEYS).
	def self.label(name)
		return name unless keyboard?
		($RETRODEX_KEYS.is_a?(Hash) && $RETRODEX_KEYS[name]) || PC_KEYS.fetch(name, name)
	end

	def self.texts
		(keyboard? ? PC_TEXTS : TEXTS)[lang]
	end

	# A full 512x384 page: title, one row per [label, text] (label :dpad for
	# the cross, 'A'.. 'Y' round buttons, other labels as pills) and, when
	# footer is :back or :continue, a last line with its own space under the
	# rows (it never covers them).
	# height < 384 leaves the bottom of the picture empty, for pages that the
	# game shows under a message box (Desolation's intro).
	# note replaces the footer's text. phone: on a keyboard, a column at the right
	# with the phone's button of each row, for who comes from the phone.
	def self.draw_page(b, rows, footer = nil, height: 384, note: nil, phone: false)
		phone &&= keyboard?
		h = height
		b.fill_rect(0, 0, 512, h, BG)
		seed = 7
		70.times do
			seed = (seed * 1103515245 + 12345) & 0x7fffffff
			x = (seed % 256) * 2
			seed = (seed * 1103515245 + 12345) & 0x7fffffff
			y = (seed % 192) * 2
			b.fill_rect(x, y, 2, 2, STAR) if y < h - 4
		end
		frame(b, 0, 0, 512, h, 4, FRAME)
		frame(b, 6, 6, 500, h - 12, 2, INNER)
		[[10, 10], [496, 10], [10, h - 16], [496, h - 16]].each { |x, y| b.fill_rect(x, y, 6, 6, MINT) }

		compact = rows.length > 5 || footer
		b.font.bold = true rescue nil
		b.font.size = compact ? 28 : 32
		title_y = compact ? 12 : 22
		text(b, 0, title_y, 512, 36, texts[:title], MINT, 1)
		line_y = title_y + (compact ? 38 : 42)
		b.fill_rect(200, line_y, 112, 4, MINT)
		b.font.bold = false rescue nil

		if phone
			b.font.size = 16
			text(b, 26, title_y + 10, 108, 24, PC_COLUMNS[lang][0], WHITE, 1)
			text(b, 398, title_y + 10, 90, 24, PC_COLUMNS[lang][1], WHITE, 1)
		end

		top = line_y + 10
		bottom = footer ? h - 44 : h - 18
		step = row_step(rows.length, top, bottom)
		box = step - 4
		size = [[box - 4, 40].min, 24].max
		rows.each_with_index do |(label, desc), i|
			y = top + i * step
			b.fill_rect(28, y, 456, box, DARK)
			ky = y + (box - size) / 2
			desc = desc.sub(PHONE_ONLY, '') if keyboard?
			if label == :speed
				pill(b, 34, ky, 92, size, label, "#{phone ? 'F: ' : ''}#{RetrodexSpeed.speed}x")
				fit_text(b, 138, y, phone ? 266 : 338, box, desc, MINT, phone ? 19 : 22)
			elsif phone
				pill(b, 34, ky, 92, size, label, PC_LONG[lang][label] || label(label))
				symbol(b, 412, ky, 64, size, label, label)
				fit_text(b, 138, y, 266, box, desc, WHITE, 19)
			else
				symbol(b, 34, ky, 64, size, label)
				fit_text(b, 110, y, 366, box, desc, WHITE, compact ? 22 : 24)
			end
		end
		if footer
			b.fill_rect(28, h - 38, 456, 2, INNER)
			fit_text(b, 28, h - 34, 456, 24, note || texts[footer] || texts[:back], MINT, 18, 1)
		end
	end

	def self.row_step(count, top, bottom)
		[(bottom - top) / [count, 1].max, 56].min
	end

	# Where row i of a full page with a footer is: its top and its bottom.
	def self.row_place(count, i)
		top = 60 # title 12, line 38, space 10
		step = row_step(count, top, 384 - 44)
		[top + i * step, top + (i + 1) * step]
	end

	# The cross, a round button or a pill, in the middle of a w wide space.
	def self.symbol(b, x, y, w, size, label, name = nil)
		if label == :dpad
			dpad(b, x + (w - size) / 2, y, size)
		elsif BUTTON_COLORS.key?(label)
			button(b, x + (w - size) / 2, y, label, size, name)
		else
			pill(b, x, y, w, size, label, name)
		end
	end

	# Draws str in one line, shrinking the font until it fits.
	def self.fit_text(b, x, y, w, h, str, color, size, align = 0)
		size = size.to_i
		b.font.size = size
		while size > 12 && (b.text_size(str).width rescue 0) > w
			size -= 1
			b.font.size = size
		end
		text(b, x, y, w, h, str, color, align)
	end

	def self.text(b, x, y, w, h, str, color, align)
		y += ink_offset(b, h)
		b.font.color = SHADOW
		b.draw_text(x + 2, y + 2, w, h, str, align)
		b.font.color = color
		b.draw_text(x, y, w, h, str, align)
	end

	# Each game has its own fonts, and many pixel fonts draw letters well
	# above the middle of the box draw_text centers them in. Draw capitals
	# once in a scratch bitmap, find where the ink is, and return how far to
	# move the text down (or up) so it sits in the middle of a box h high.
	def self.ink_offset(b, h)
		@ink ||= {}
		font = b.font
		key = [font.name.to_s, font.size, !!(font.bold rescue false), h]
		return @ink[key] if @ink.key?(key)
		w = font.size * 3
		tmp = Bitmap.new(w, h)
		tmp.font.name = font.name rescue nil
		tmp.font.size = font.size
		tmp.font.bold = font.bold rescue nil
		tmp.font.color = Color.new(255, 255, 255)
		tmp.draw_text(0, 0, w, h, 'HXE', 0)
		top = (0...h).find { |row| (0...w).step(1).any? { |col| tmp.get_pixel(col, row).alpha > 100 } }
		bottom = (0...h).to_a.reverse.find { |row| (0...w).any? { |col| tmp.get_pixel(col, row).alpha > 100 } }
		tmp.dispose
		@ink[key] = top && bottom ? ((h - 1) / 2.0 - (top + bottom) / 2.0).round : 0
	rescue Exception
		@ink[key] = 0
	end

	def self.frame(b, x, y, w, h, t, c)
		b.fill_rect(x, y, w, t, c)
		b.fill_rect(x, y + h - t, w, t, c)
		b.fill_rect(x, y, t, h, c)
		b.fill_rect(x + w - t, y, t, h, c)
	end

	# A round button of the given size, drawn row by row.
	def self.button(b, x, y, label, size = 40, name = nil)
		fill, ink = BUTTON_COLORS[label]
		shade = Color.new(fill.red * 0.7, fill.green * 0.7, fill.blue * 0.7)
		r = size / 2.0
		size.times do |row|
			dy = row - r + 0.5
			half = Math.sqrt([r * r - dy * dy, 0].max)
			w = (half * 2).round
			next if w <= 0
			b.fill_rect(x + size / 2 - w / 2, y + row, w, 1, SHADOW)
			inner = Math.sqrt([(r - 2) ** 2 - dy * dy, 0].max)
			iw = (inner * 2).round
			next if iw <= 0
			b.fill_rect(x + size / 2 - iw / 2, y + row, iw, 1, row > size * 3 / 4 ? shade : fill)
		end
		b.font.bold = true rescue nil
		b.font.size = (size * 0.6).round
		b.font.color = ink
		b.draw_text(x, y + ink_offset(b, size), size, size, name || self.label(label), 1)
		b.font.bold = false rescue nil
	end

	# The panel of the keys over a computer's game (RetrodexKeysPanel): frame,
	# texts and buttons on an empty bitmap, whose glass is another picture. Rows
	# as in draw_page; small: only which key is which button of the phone.
	CAP = Color.new(143, 131, 201)
	PANEL_TOP = { false => 32, true => 6 }

	def self.panel_step(count, small)
		[(384 - 16 - PANEL_TOP[small] - (small ? 24 : 6)) / [count, 1].max, 30].min
	end

	def self.panel_size(count, small)
		[small ? 138 : 330, PANEL_TOP[small] + count * panel_step(count, small) + (small ? 24 : 6)]
	end

	def self.draw_panel(b, rows, small, hint)
		w, h = panel_size(rows.length, small)
		frame(b, 0, 0, w, h, 2, FRAME)
		if small
			fit_text(b, 6, h - 24, w - 12, 20, hint, WHITE, 14, 1)
		else
			b.font.bold = true rescue nil
			fit_text(b, 12, 6, 190, 24, texts[:title], MINT, 20)
			b.font.bold = false rescue nil
			fit_text(b, w - 122, 6, 112, 24, hint, WHITE, 14, 2)
		end
		step = panel_step(rows.length, small)
		size = step - 5
		rows.each_with_index do |(label, desc), i|
			y = PANEL_TOP[small] + i * step + 2
			name = label == :speed ? "#{RetrodexSpeed.speed}x" : label
			name = RetrodexFilter::SHORT[RetrodexFilter.name] if label == :filter
			if keyboard?
				cap = { speed: 'F', filter: RetrodexKeysPage::APPLE ? 'Fn + F3' : 'F3', full: RetrodexFullScreen.key }[label] || PC_LONG[lang][label] || label(label)
				pill(b, 10, y, 74, size, label, cap, WHITE, DARK, CAP)
				symbol(b, 88, y, 40, size, label, label == :full ? '' : name)
				frame(b, 99, y + 4, 18, size - 10, 2, WHITE) if label == :full
			else
				symbol(b, 10, y, 64, size, label, name)
			end
			next if small
			x = keyboard? ? 134 : 80
			two_lines(b, x, y - 2, w - x - 8, step, keyboard? ? desc.sub(PHONE_ONLY, '') : desc)
		end
	end

	# In one line or, when it is too long, in two smaller ones.
	def self.two_lines(b, x, y, w, h, str)
		b.font.size = 16
		return fit_text(b, x, y, w, h, str, WHITE, 16) if (b.text_size(str).width rescue 0) <= w
		b.font.size = 14
		words = str.split(' ')
		first = [words.shift]
		first << words.shift while words.any? && (b.text_size((first + words[0, 1]).join(' ')).width rescue 0) <= w
		fit_text(b, x, y, w, h / 2 + 1, first.join(' '), WHITE, 14)
		fit_text(b, x, y + h / 2 - 1, w, h / 2 + 1, words.join(' '), WHITE, 14)
	end

	# A rounded label for L, R, SELECT, START.
	def self.pill(b, x, y, w, h, label, name = nil, fill = PILL, ink = WHITE, edge = SHADOW)
		label = name || self.label(label)
		r = 6
		h.times do |row|
			d = [row, h - 1 - row].min
			cut = d < r ? (r - Math.sqrt(r * r - (r - d - 0.5) ** 2)).round : 0
			b.fill_rect(x + cut, y + row, w - cut * 2, 1, row >= h - 3 ? edge : fill)
		end
		b.font.bold = true rescue nil
		b.font.color = ink
		size = (h * 0.6).round
		b.font.size = size
		while size > 10 && (b.text_size(label).width rescue 0) > w - 8
			size -= 1
			b.font.size = size
		end
		b.draw_text(x, y + ink_offset(b, h - 2), w, h - 2, label, 1)
		b.font.bold = false rescue nil
	end

	def self.dpad(b, x, y, size = 44)
		k = size / 44.0
		s = lambda { |v| (v * k).round }
		b.fill_rect(x + s[14], y, s[16], s[40], SHADOW)
		b.fill_rect(x, y + s[12], s[44], s[16], SHADOW)
		b.fill_rect(x + s[16], y + s[2], s[12], s[36], INNER)
		b.fill_rect(x + s[2], y + s[14], s[40], s[12], INNER)
		3.times do |i|
			b.fill_rect(x + s[20 - i * 2], y + s[5 + i * 2], s[4 + i * 4], 2, MINT)
			b.fill_rect(x + s[20 - i * 2], y + s[33 - i * 2], s[4 + i * 4], 2, MINT)
			b.fill_rect(x + s[5 + i * 2], y + s[18 - i * 2], 2, s[4 + i * 4], MINT)
			b.fill_rect(x + s[37 - i * 2], y + s[18 - i * 2], 2, s[4 + i * 4], MINT)
		end
	end

	# Replaces a game picture (by file name) with a page that Retrodex draws.
	# A block with two parameters also gets what the regexp's first group matched.
	# pictures: { regexp => lambda { |bitmap| ... } } with the size to use.
	# Wrapped the RGSS way (alias + new method), not with prepend: a game that
	# does "alias_method :mkxp_initialize, :initialize" on Bitmap (Pokemon
	# Insurgence 2.0.3, 002:Platform) made the prepended super call the game's
	# method again, without end (SystemStackError at the first picture).
	def self.wrap_pictures(klass)
		return if klass.private_method_defined?(:retrodex_picture_initialize)
		klass.class_eval do
			alias_method :retrodex_picture_initialize, :initialize
			private :retrodex_picture_initialize
			def initialize(*args)
				if args.length == 1 && args[0].is_a?(String)
					RetrodexControls.pictures.each do |re, (w, h, draw)|
						next unless args[0] =~ re
						name = Regexp.last_match(1)
						w ? retrodex_picture_initialize(w, h) : retrodex_picture_initialize(*args)
						(draw.arity == 2 ? draw.call(self, name) : draw.call(self)) rescue System.puts("[Retrodex] picture not drawn: #{$!.message}")
						return
					end
				end
				retrodex_picture_initialize(*args)
			end
		end
	end

	def self.pictures
		@pictures ||= {}
	end

	def self.replace_picture(re, w, h, &draw)
		wrap_pictures(Bitmap)
		pictures[re] = [w, h, draw]
	end

	# Loads the game's picture, then lets draw change parts of it.
	def self.modify_picture(re, &draw)
		replace_picture(re, nil, nil, &draw)
	end

	# Gamepad A confirms typed text. A letter typed on the phone keyboard also
	# presses the C key, but only for one frame (down and up together): count
	# A as pressed once C has been held for two frames in a row, from a new
	# press (A still held from the message before the name does not count).
	# On a PC, Enter and Esc do it, or the controller's own A and B: C and X are
	# letters.
	def self.confirm_text?
		$RETRODEX_DESKTOP ? RetrodexPad.trigger?(:A) : new_press?(Input::C)
	end

	# Gamepad B cancels typed text, the same way (a typed "x" presses B).
	def self.cancel_text?
		$RETRODEX_DESKTOP ? RetrodexPad.trigger?(:B) : new_press?(Input::B)
	end

	def self.new_press?(button)
		@held ||= {}
		if Input.trigger?(button)
			@held[button] = 1
			false
		elsif @held[button].to_i > 0 && Input.press?(button)
			@held[button] += 1
			@held[button] == 2
		else
			@held[button] = 0
			false
		end
	end

	def self.game_title
		@game_title ||= RetrodexScriptNames.game_ini[/^\s*Title\s*=(.*)$/i, 1].to_s.strip
	end
end

# <<< retrodex-controls

# >>> retrodex-snapshot (tested by modules/retrodex-engine/test/retrodex_games_test.rb)
# Screen captures of old games. Some RMXP scripts replace
# Graphics.snap_to_bitmap with one made of Windows calls (Opalo: Essentials'
# rubyscreen.dll and KleinStudio's map exporter, with BitBlt). Here those
# calls do nothing, so every effect that starts from a picture of the screen
# (battle intros, badges, menus) worked on an empty image. Those scripts get
# the engine's own capture, at the size the game draws.
module RetrodexSnapshot
	ENGINE = Graphics.method(:snap_to_bitmap)
	WINDOWS_CAPTURE = /rubyscreen\.dll|BitBlt\.call/
	OLD_DEF = /^([ \t]*)def self\.snap_to_bitmap[ \t]*\r?$/

	def self.capture(width, height)
		full = RetrodexKeysPanel.hidden { ENGINE.call }
		f = $ResizeFactor.is_a?(Numeric) ? $ResizeFactor : 1
		x = ($ResizeOffsetX.to_f * f).round
		y = ($ResizeOffsetY.to_f * f).round
		return full if x == 0 && y == 0 && full.width == width && full.height == height
		part = Bitmap.new(width, height)
		part.stretch_blt(part.rect, full, Rect.new(x, y, full.width - 2 * x, full.height - 2 * y))
		full.dispose
		part
	end

	# GS Vitro (PSystem_System) stubs the capture when it finds no resize
	# script: "def self.snap_to_bitmap; return nil; end". Trainer battle
	# intros then stopped on the nil picture.
	NIL_DEF = /def self\.snap_to_bitmap;[ \t]*return nil;[ \t]*end/

	# The game's script with its Windows capture renamed (or its empty
	# capture replaced), or nil if it has none.
	def self.fix(src)
		if src =~ NIL_DEF
			return src.gsub(NIL_DEF, 'def self.snap_to_bitmap; RetrodexSnapshot.capture(width, height); end')
		end
		return nil unless src.b =~ WINDOWS_CAPTURE && src =~ OLD_DEF
		src.gsub(OLD_DEF) do
			"#{$1}def self.snap_to_bitmap; RetrodexSnapshot.capture(width, height); end\n" \
			"#{$1}def self.retrodex_windows_capture"
		end
	end

	def self.run
		$RGSS_SCRIPTS.each do |s|
			next unless s.is_a?(Array) && s[3].is_a?(String)
			out = fix(s[3]) rescue nil
			next unless out
			s[3] = out
			System.puts("[Retrodex] #{s[1]}: screen captures made by the engine") rescue nil
		end
	end
end
# <<< retrodex-snapshot

# >>> retrodex-delta (tested by modules/retrodex-engine/test/retrodex_games_test.rb)
# Essentials 20.x was written for mkxp-z builds where Graphics.delta and
# System.delta count microseconds (Integer); this engine counts seconds
# (Float). "delta.to_f / 1_000_000" made every timed animation stand still
# (This Gym of Mine RankUp: the fade at the end of the controls page never
# ended; weather in Fire Ash and Unbreakable Ties) and the error window
# waited 500000 seconds. The scripts read both units, in memory.
module RetrodexDelta
	CHANGES = [
		[/self\.delta\.to_f \/ 1_000_000/, 'RetrodexDelta.seconds(self.delta)'],
		[/\bSystem\.delta\b/, 'RetrodexDelta.micro(System.delta)'],
	]

	def self.seconds(d)
		d.is_a?(Integer) ? d / 1_000_000.0 : d.to_f
	end

	def self.micro(d)
		d.is_a?(Integer) ? d : (d.to_f * 1_000_000).to_i
	end

	def self.fix(src)
		return nil unless src.is_a?(String) && src.include?('delta') && !src.include?('RetrodexDelta')
		out = src
		CHANGES.each { |re, to| out = out.gsub(re, to) }
		out == src ? nil : out
	rescue Exception
		nil
	end

	def self.run
		n = 0
		$RGSS_SCRIPTS.each do |s|
			next unless s.is_a?(Array) && s[3].is_a?(String)
			out = fix(s[3])
			next unless out
			s[3] = out
			n += 1
		end
		System.puts("[Retrodex] #{n} scripts read the frame time in seconds") rescue nil if n > 0
		RetrodexSource.install_file_hooks
	end
end
# <<< retrodex-delta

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

# Opalo (old Essentials, its own keyboard Input): phone buttons like the other
# games. X/START (keyboard Z, unused by Opalo) open the menu on the map, B goes
# back and runs when held (A used to), Y is the turbo key (Alt), and the yellow
# PC-keyboard help picture shown at the start becomes one with the phone
# buttons. Game files untouched.
module RetrodexOpalo
	RUN_ON_C = /(\$PokemonGlobal\.runtoggle\) : )Input\.press\?\(Input::C\)/
	MENU_ON_B = /if Input\.trigger\?\(Input::B\)(\s*\n\s*unless pbMapInterpreterRunning\? or \$game_system\.menu_disabled)/
	HELP_PICTURE = %r{(\A|[/\\])Graphics[/\\]Pictures[/\\]helpbg(\.png)?\z}i

	ROWS = {
		'it' => [
			[:dpad, 'Muoviti e scorri gli elenchi'],
			['A', 'Interagisci e conferma (anche i testi)'],
			['B', 'Indietro. Tienilo premuto per correre'],
			['X', 'Apri il menu (anche START)'],
			['Y', 'Turbo: accelera il gioco'],
			['L', 'Pagina su negli elenchi'],
			['R', "Pagina gi\u00f9 negli elenchi"],
			['SELECT', "Strumento registrato. Pok\u00e9dex: cerca"],
		],
		'en' => [
			[:dpad, 'Move and scroll through lists'],
			['A', 'Interact and confirm (typed text too)'],
			['B', 'Back. Hold it to run'],
			['X', 'Open the menu (START too)'],
			['Y', 'Turbo: speed up the game'],
			['L', 'Page up in lists'],
			['R', 'Page down in lists'],
			['SELECT', "Registered item. Pok\u00e9dex: search"],
		],
		'es' => [
			[:dpad, "Mu\u00e9vete y recorre las listas"],
			['A', "Interact\u00faa y confirma (textos tambi\u00e9n)"],
			['B', "Atr\u00e1s. Mantenlo pulsado para correr"],
			['X', "Abre el men\u00fa (tambi\u00e9n START)"],
			['Y', "Turbo: acelera el juego"],
			['L', "P\u00e1gina arriba en las listas"],
			['R', "P\u00e1gina abajo en las listas"],
			['SELECT', "Objeto registrado. Pok\u00e9dex: buscar"],
		],
		'fr' => [
			[:dpad, "D\u00e9place-toi et parcours les listes"],
			['A', "Interagis et confirme (textes aussi)"],
			['B', "Retour. Maintiens-le pour courir"],
			['X', "Ouvre le menu (START aussi)"],
			['Y', "Turbo : acc\u00e9l\u00e8re le jeu"],
			['L', "Page pr\u00e9c\u00e9dente dans les listes"],
			['R', 'Page suivante dans les listes'],
			['SELECT', "Objet enregistr\u00e9. Pok\u00e9dex : chercher"],
		],
	}

	def self.game?
		RetrodexControls.game_title =~ /Opalo/i ? true : false
	end

	# Opalo's own Input (OpaloCard's buttonToKey) reads F5 (registered item,
	# Pokedex search, letter-grid tabs, skipping scenes) and R (page down in
	# lists, next Purify Chamber set) from keys the phone lacks: F5 is phone
	# SELECT (Input::X) too, R is phone R (Input::W) too.
	def self.phone_button(b)
		if defined?(Input::F5) && b == Input::F5 && defined?(Input::X)
			Input::X
		elsif defined?(Input::R) && b == Input::R && defined?(Input::W)
			Input::W
		end
	end

	module Buttons
		%i[trigger? press? repeat?].each do |m|
			define_method(m) do |b, *rest|
				alt = RetrodexOpalo.phone_button(b)
				super(b, *rest) || (alt ? super(alt) : false)
			end
		end
	end

	# Keyboard Z (0x5A), read through Opalo's own Input module.
	def self.menu_trigger?
		Input.updateKeyState(0x5A)
		states = Input.instance_variable_get(:@triggerstate)
		states ? !!states[0x5A] : false
	rescue Exception
		false
	end

	def self.run
		return unless game?
		$RETRODEX_Y_IS_ALT = true
		Input.singleton_class.prepend(Buttons)
		$RGSS_SCRIPTS.each do |s|
			next unless s.is_a?(Array) && s[3].is_a?(String) && s[3] =~ MENU_ON_B
			s[3] = s[3].sub(MENU_ON_B) { "if RetrodexOpalo.menu_trigger?#{$1}" }
			System.puts('[Retrodex] Opalo: X/START open the menu, B goes back') rescue nil
		end
		$RGSS_SCRIPTS.each do |s|
			next unless s.is_a?(Array) && s[3].is_a?(String) && s[3] =~ RUN_ON_C
			s[3] = s[3].sub(RUN_ON_C) { "#{$1}Input.press?(Input::B)" }
			System.puts('[Retrodex] Opalo: hold B to run') rescue nil
		end
		tilemap = $RGSS_SCRIPTS.find { |e| e.is_a?(Array) && e[3].is_a?(String) && e[3] =~ /^class CustomTilemap\r?$/ }
		RetrodexSource.patch_script(tilemap[1].to_s, 'Opalo: map ground drawn a row at a time', RetrodexMapLayer::CHANGES) if tilemap
		RetrodexControls.replace_picture(HELP_PICTURE, 512, 384) do |b|
			RetrodexControls.draw_page(b, RetrodexControls.pick(ROWS))
		end
		System.puts('[Retrodex] Opalo: phone controls help picture ready') rescue nil
	rescue Exception => e
		System.puts("[Retrodex] Opalo controls not set: #{e.class}: #{e.message}") rescue nil
	end
end

# >>> retrodex-source (tested by modules/retrodex-engine/test/retrodex_games_test.rb)
# Exact-text changes to a game's scripts, made in memory when they are read:
# the game files stay as they are. Each change names the text it expects;
# when one of a group is missing (e.g. a game update changed that script),
# the whole group is left out and the game keeps its own behaviour.
module RetrodexSource
	def self.log(msg)
		System.puts("[Retrodex] #{msg}")
	rescue Exception
	end

	# changes: [[old, new], ...], old a text or a Regexp. Returns the changed
	# text, or nil when some old text is missing. Works on LF and CRLF scripts alike.
	def self.apply(src, changes, what)
		crlf = src.include?("\r\n")
		text = crlf ? src.gsub("\r\n", "\n") : src.dup
		changes.each do |old, new|
			unless old.is_a?(Regexp) ? text.match?(old) : text.include?(old)
				log("#{what}: script differs (\"#{(old.is_a?(Regexp) ? old.source : old).strip[0, 50]}\" not found), left as it is")
				return nil
			end
			text = text.sub(old) { new }
		end
		log("#{what}: changed")
		crlf ? text.gsub("\n", "\r\n") : text
	end

	# Scripts the game loads from .rb files (Reborn): name => [changes, what, extra].
	def self.files
		@files ||= {}
	end

	# Several groups can change the same file; each applies (or is left out)
	# on its own.
	def self.patch_file(name, what, changes, append = nil)
		(files[name.downcase] ||= []) << [changes, what, append]
		install_file_hooks
	end

	def self.for_path(path)
		return nil if files.empty? || !path.is_a?(String)
		parts = path.tr('\\', '/').split('/')
		return nil unless parts.length >= 2 && (parts[0...-1].any? { |d| d.casecmp?('Scripts') } || parts[-2].casecmp?('export'))
		files[parts[-1].downcase]
	end

	def self.patched(path, text)
		if text.is_a?(String) && path.is_a?(String) && path =~ /\.rb\z/i && defined?(RetrodexDelta)
			text = RetrodexDelta.fix(text) || text
		end
		text = patched_entries(path, text)
		if text.is_a?(String) && path.is_a?(String) && path =~ /\.rb\z/i && defined?(RetrodexEssentialsFixes)
			text = RetrodexEssentialsFixes.fix_script(text, File.basename(path)) || text
		end
		text
	end

	def self.patched_entries(path, text)
		entries = for_path(path)
		return text unless entries && text.is_a?(String)
		entries.each do |changes, what, append|
			if changes == :replace
				log("#{what}: replaced")
				text = append
				next
			end
			out = apply(text, changes, what)
			next unless out
			text = append ? "#{out}\n#{append}\n" : out
		end
		text
	end

	# Hooks on load_data: [regexp, block taking the loaded data].
	def self.data_hooks
		@data_hooks ||= []
	end

	def self.on_load_data(re, &blk)
		data_hooks << [re, blk]
	end

	# Plugins of Essentials' PluginManager (Data/PluginScripts.rxdata):
	# [[name, meta, [[path, zlib code], ...]], ...]. groups: [[what, changes]];
	# a group applies to every plugin script that holds its first old text.
	def self.patch_plugins(data, groups)
		require 'zlib' unless defined?(Zlib)
		data.each do |plugin|
			next unless plugin.is_a?(Array) && plugin[2].is_a?(Array)
			plugin[2].each do |scr|
				code = Zlib::Inflate.inflate(scr[1]).force_encoding(Encoding::UTF_8) rescue next
				changed = code
				groups.each do |what, changes|
					first = changes[0][0]
					next unless changed.gsub("\r\n", "\n").include?(first)
					changed = apply(changed, changes, "#{what} (#{plugin[0]})") || changed
				end
				scr[1] = Zlib::Deflate.deflate(changed) unless changed.equal?(code)
			end
		end
		data
	end

	# Event commands of a map (RPG::Map): yields each command list of each
	# event page.
	def self.each_list(map)
		(map.events || {}).each_value do |ev|
			(ev.pages || []).each { |page| yield page.list if page && page.list }
		end
	end

	module FileRead
		def read(*args, **kw)
			data = super
			args.empty? && kw.empty? ? RetrodexSource.patched(path, data) : data
		end
	end

	module FileClassRead
		def read(p, *args, **kw)
			data = super
			args.empty? && kw.empty? ? RetrodexSource.patched(p.to_s, data) : data
		end
	end

	def self.install_file_hooks
		return if @hooks
		@hooks = true
		File.prepend(FileRead)
		File.singleton_class.prepend(FileClassRead)
	end

	# Scripts inside Data/Scripts.rxdata ($RGSS_SCRIPTS): by script name.
	def self.patch_script(name, what, changes = nil, replace: nil)
		named = $RGSS_SCRIPTS.select { |s| s.is_a?(Array) && s[1].to_s == name && s[3].is_a?(String) }
		# Two scripts can have one name (Essentials 19 has two "Trainer"): the one
		# with the text to change goes first.
		if changes && named.length > 1
			old = changes[0][0]
			named = named.partition { |s| text = s[3].gsub("\r\n", "\n"); old.is_a?(Regexp) ? text.match?(old) : text.include?(old) }.flatten(1)
		end
		named.each do |s|
			if replace
				s[3] = replace
				log("#{what}: replaced")
			else
				out = apply(s[3], changes, what)
				s[3] = out if out
			end
			return !!(replace || out)
		end
		log("#{what}: script #{name} not found")
		false
	end
end
# Names of the files inside the game's archive (Game.rgssad, .rgss2a, .rgss3a).
# Windows' RGSS finds them ignoring case; load_data here does not. Essentials'
# pbResolveBitmap checks archived pictures with load_data, so Solar Light's
# "Graphics/windowskins/frlgtextskin" (folder: Windowskins) was "missing" and
# its speech bubbles had no window. Read once, and only when a name is missing.
module RetrodexArchive
	MASK = 0xFFFFFFFF

	def self.find(path)
		return nil unless path.is_a?(String)
		key = path.tr("\\", "/").sub(/\A(\.\/)+/, "")
		names[key.downcase]
	end

	def self.names
		@names ||= begin
			file = Dir.children(".").find { |n| n =~ /\.(rgssad|rgss2a|rgss3a)\z/i }
			list = file ? read(file) : []
			RetrodexSource.log("archive #{file}: #{list.length} names") if file
			list.each_with_object({}) { |n, h| h[n.downcase] ||= n }
		rescue Exception => e
			RetrodexSource.log("archive names not read: #{e.class}: #{e.message}")
			{}
		end
	end

	def self.read(file)
		File.open(file, "rb") do |f|
			head = f.read(8).to_s
			next [] unless head.start_with?("RGSSAD\0".b)
			(head.getbyte(7) == 3 ? read_v3(f) : read_v1(f)).map { |n| n.force_encoding(Encoding::UTF_8).tr("\\", "/") }
		end
	end

	def self.read_v1(f)
		key = 0xDEADCAFE
		size = f.size
		out = []
		while f.pos + 4 <= size
			len = f.read(4).unpack1("V") ^ key
			key = (key * 7 + 3) & MASK
			break if len <= 0 || len > 4096
			name = f.read(len).bytes.map do |b|
				c = b ^ (key & 255)
				key = (key * 7 + 3) & MASK
				c
			end
			out << name.pack("C*")
			bytes = f.read(4).unpack1("V") ^ key
			key = (key * 7 + 3) & MASK
			f.seek(bytes, IO::SEEK_CUR)
		end
		out
	end

	def self.read_v3(f)
		key = (f.read(4).unpack1("V") * 9 + 3) & MASK
		pad = [key].pack("V").bytes
		out = []
		while (entry = f.read(16)) && entry.length == 16
			offset, _size, _key, len = entry.unpack("V4").map { |n| n ^ key }
			break if offset == 0 || len > 4096
			out << f.read(len).bytes.each_with_index.map { |b, i| b ^ pad[i % 4] }.pack("C*")
		end
		out
	end
end

# mkxp-z's load_data opens files without its path cache: names that differ
# only in case (Desolation: "Data/tilesets.rxdata" for Tilesets.rxdata) are
# missing here and found on Windows. Retry with the real name.
def load_data(file, *rest)
	data = begin
		super
	rescue Errno::ENOENT
		real = file.is_a?(String) ? RetrodexPath.real(file) : file
		real = RetrodexArchive.find(file) || file if real == file
		raise if real == file
		super(real, *rest)
	end
	# load_data(file, true), or the engine's own reading: the file's bytes, not its data.
	return data if rest[0] || data.is_a?(String)
	RetrodexSource.data_hooks.each do |re, blk|
		next unless file.to_s =~ re
		begin
			blk.call(data)
		rescue Exception => e
			RetrodexSource.log("change to #{file} not made: #{e.class}: #{e.message}")
		end
	end
	data
end
# <<< retrodex-source

# >>> retrodex-map-layer (tested by modules/retrodex-engine/test/retrodex_map_layer_test.rb)
# Games made with Essentials 16 to 19 draw the ground tile by tile in one large
# picture, the screen and 320 pixels more. A walk of a few tiles reaches its
# edge, and it was all drawn again within one frame, thousands of copies; the
# water and flowers of the whole picture too, every 15 frames. On a phone's
# graphics chip each copy costs much more than on a PC's: frames came late
# while walking, on Android and iPhone alike. On maps over 100 tiles wide or
# high all of the ground was drawn over itself every 15 frames.
# Now the picture moves along a tile at a time: one copy of what stays, and
# only the new row or column is drawn. What moves on the ground is drawn first
# where it is seen, the rest over the next frames. The result is the same.
module RetrodexMapLayer
	TILE = 32
	# Tiles out of sight drawn in one frame.
	A_FRAME = 40

	CHANGES = [
		["class CustomTilemap\n", "class CustomTilemap\n  include RetrodexMapLayer\n"],
		["    if @layer0\n      @layer0.bitmap.dispose if !@layer0.disposed?\n",
		 "    retrodex_drop_spare\n    if @layer0\n      @layer0.bitmap.dispose if !@layer0.disposed?\n"],
		# Pictures of ground that does not move stay as they are.
		["      next if !@autotileInfo[i]\n      frame=autotileFrame(i)\n",
		 "      next if !@autotileInfo[i] || autotileNumFrames(i)==1\n      frame=autotileFrame(i)\n"],
		["  def refreshLayer0(autotiles=false)\n    if autotiles\n      return true if !shown?\n    end\n",
		 "  def refreshLayer0(autotiles=false)\n    if autotiles\n      return true if !shown?\n      return true if retrodex_moving_ground\n    else\n      retrodex_follow\n    end\n"],
		["    @nowshown=false\n    @autotiles.changed=false\n",
		 "    retrodex_ground_out_of_sight\n    @nowshown=false\n    @autotiles.changed=false\n"],
	]
	# Some games draw their tallest tilesets, cut in columns, with a second copy
	# of that method (VWrap). Xenoverse does so on its large outdoor maps.
	WRAPPED = [
		["      return old_rlayer0(autotiles) if @tileset.width <= VWrap::TILESET_WIDTH\n      if autotiles\n        return true if !shown?\n      end\n",
		 "      return old_rlayer0(autotiles) if @tileset.width <= VWrap::TILESET_WIDTH\n      if autotiles\n        return true if !shown?\n        return true if is_a?(RetrodexMapLayer) && retrodex_moving_ground\n      elsif is_a?(RetrodexMapLayer)\n        retrodex_follow\n      end\n"],
	]

	def retrodex_layer_ready?
		!@retrodex_as_before && !@firsttime && !@usedsprites && !@diffsizes && !@tilesetChanged && !@autotiles.changed &&
			@layer0 && @layer0.bitmap && @tileWidth == TILE && @tileHeight == TILE
	end

	# How far to move the picture on one axis: at its edge, by a tile.
	def retrodex_step(at, seen, size)
		return nil if at < 0 || at + seen > size # it has jumped: all of it is drawn again
		return -1 if at < TILE
		at + seen > size - TILE ? 1 : 0
	end

	# What of the old picture stays, from one edge of a tile to another.
	def retrodex_kept(origin, step, size)
		first = -origin % TILE
		return [0, size] if step == 0
		return [0, first + (size - TILE - first) / TILE * TILE] if step > 0
		[first == 0 ? TILE : first + TILE, size]
	end

	def retrodex_follow
		return unless retrodex_layer_ready?
		old = @layer0.bitmap
		w, h = old.width, old.height
		dx = retrodex_step(@ox - @oxLayer0, @viewport.rect.width, w)
		dy = retrodex_step(@oy - @oyLayer0, @viewport.rect.height, h)
		return if dx.nil? || dy.nil? || (dx == 0 && dy == 0)
		left, top = @oxLayer0 + dx * TILE, @oyLayer0 + dy * TILE
		x1, x2 = retrodex_kept(left, dx, w)
		y1, y2 = retrodex_kept(top, dy, h)
		fresh = @retrodex_spare || Bitmap.new(w, h)
		@retrodex_spare = nil
		fresh.clear
		fresh.blt(x1, y1, old, Rect.new(x1 + dx * TILE, y1 + dy * TILE, x2 - x1, y2 - y1))
		@oxLayer0, @oyLayer0 = left, top
		@layer0.bitmap = fresh
		@retrodex_spare = old
		retrodex_cells(w, h) do |x, y|
			px, py = x * TILE - left, y * TILE - top
			retrodex_draw(fresh, x, y, px, py) unless px + TILE > x1 && px < x2 && py + TILE > y1 && py < y2
		end
	rescue StandardError => e
		retrodex_as_before(e)
	end

	# The game's own way from now on, starting with all of the picture.
	def retrodex_as_before(error)
		@retrodex_as_before = @firsttime = true
		@retrodex_waiting = nil
		System.puts("[Retrodex] map ground drawn as before: #{error.class}: #{error.message}") rescue nil
		false
	end

	def retrodex_cells(w, h)
		x1, y1 = [@oxLayer0 / TILE, 0].max, [@oyLayer0 / TILE, 0].max
		x2, y2 = [(@oxLayer0 + w - 1) / TILE, @map_data.xsize - 1].min, [(@oyLayer0 + h - 1) / TILE, @map_data.ysize - 1].min
		y1.upto(y2) { |y| x1.upto(x2) { |x| yield x, y } }
	end

	def retrodex_draw(bitmap, x, y, px, py)
		rect = (@retrodex_rect ||= Rect.new(0, 0, TILE, TILE))
		# Insurgence keeps a picture of each stack of tiles.
		if respond_to?(:layer0Composite, true)
			stack = layer0Stack(x, y, 48)
			rect.set(0, 0, TILE, TILE)
			bitmap.blt(px, py, layer0Composite(stack), rect) if stack
			return
		end
		@map_data.zsize.times do |z|
			id = @map_data[x, y, z]
			next if !id || id < 48 || @priorities[id] != 0 || retrodex_under?(x, y, id)
			if id >= 384
				next if @kleinTilesInfo && retrodex_klein(bitmap, px, py, id)
				tileset = @tileset
				# Opalo cuts its tallest tilesets in parts.
				if respond_to?(:MKXP_Kyu)
					tileset = self.MKXP_Kyu(rect, id)
				else
					rect.set(((id - 384) & 7) * TILE, ((id - 384) >> 3) * TILE, TILE, TILE)
				end
				if defined?(TileWrap) && TileWrap.respond_to?(:blitWrappedPixels)
					TileWrap.blitWrappedPixels(px, py, bitmap, tileset, rect)
				elsif defined?(VWrap) && tileset.width > VWrap::TILESET_WIDTH
					VWrap.blitVWrappedPixels(px, py, bitmap, tileset, rect) # changes the rect
				else
					tileset = retrodex_small(tileset, rect) if tileset.respond_to?(:mega?) && tileset.mega?
					bitmap.blt(px, py, tileset, rect)
				end
			else
				@visibleAutotileIds[id] = true if @visibleAutotileIds # Fire Ash repaints only these
				tile = @autotileInfo[id]
				if !tile
					frame = autotileFrame(id)
					next if frame < 0
					frame = 0 if (@framecount[id / 48 - 1] || 0) < 2 # animations off (Unbreakable Ties)
					tile = Bitmap.new(TILE, TILE)
					bltAutotile(tile, 0, 0, id, frame)
					@autotileInfo[id] = tile
				end
				rect.set(0, 0, TILE, TILE)
				bitmap.blt(px, py, tile, rect)
			end
		end
	end

	# A tileset taller than the graphics chip takes (Sevii: 17888) stays in
	# memory, and each copy from it sends the tile to the chip: 0.85 ms on a PC,
	# where one from a picture takes 0.02. Each tile is sent once, to a picture
	# of 256 tiles, and copied from there. Changes the rect.
	SHEET = 16

	def retrodex_small(tileset, rect)
		unless @retrodex_sheets && @retrodex_sheets_of.equal?(tileset)
			retrodex_drop_sheets
			@retrodex_sheets, @retrodex_sheets_of, @retrodex_places = [], tileset, {}
		end
		at = [rect.x, rect.y]
		n = @retrodex_places[at]
		unless n
			n = @retrodex_places.size
			@retrodex_sheets << Bitmap.new(SHEET * TILE, SHEET * TILE) if n >= @retrodex_sheets.size * SHEET * SHEET
			@retrodex_sheets[-1].blt(n % SHEET * TILE, n / SHEET % SHEET * TILE, tileset, rect)
			@retrodex_places[at] = n
		end
		rect.set(n % SHEET * TILE, n / SHEET % SHEET * TILE, TILE, TILE)
		@retrodex_sheets[n / (SHEET * SHEET)]
	end

	# The same when the game draws all of the picture, on entering a map.
	module FromSheets
		attr_accessor :retrodex_ground

		def blt(x, y, from, rect, *more)
			return super unless @retrodex_ground && from.equal?(@retrodex_ground.retrodex_tall) && rect.width == TILE && rect.height == TILE
			at = (@retrodex_rect ||= Rect.new(0, 0, TILE, TILE))
			at.set(rect.x, rect.y, TILE, TILE)
			super(x, y, @retrodex_ground.retrodex_small(from, at), at, *more)
		end
	end

	def retrodex_tall
		@tileset if @tileset.respond_to?(:mega?) && !@tileset.disposed? && @tileset.mega?
	end

	def retrodex_from_sheets
		picture = @layer0 && @layer0.bitmap
		return yield unless picture && retrodex_tall
		picture.extend(FromSheets) unless picture.is_a?(FromSheets)
		picture.retrodex_ground = self
		begin
			yield
		ensure
			picture.retrodex_ground = nil
		end
	end

	def retrodex_drop_sheets
		@retrodex_sheets.each(&:dispose) if @retrodex_sheets
		@retrodex_sheets = @retrodex_sheets_of = nil
	end

	# Water that mirrors is not on the ground: it goes under the reflections.
	# Solar Light draws it on the ground too where nothing moves.
	def retrodex_under?(x, y, id)
		return false unless @terrain_tags
		unless @retrodex_tags.equal?(@terrain_tags)
			@retrodex_tags = @terrain_tags
			@retrodex_mirrors = {}
		end
		mirrors = @retrodex_mirrors.fetch(id) { @retrodex_mirrors[id] = retrodex_mirrors?(@terrain_tags[id]) }
		mirrors && (!@kleinTilesInfo || retrodex_moves?(x, y))
	end

	def retrodex_mirrors?(tag)
		if defined?(GameData::TerrainTag)
			GameData::TerrainTag.try_get(tag).shows_reflections
		elsif defined?(PBTerrain) && PBTerrain.respond_to?(:hasReflections?)
			PBTerrain.hasReflections?(tag)
		end ? true : false
	end

	# Solar Light: ground of the tileset that moves, from a tileset of its own.
	def retrodex_klein(bitmap, px, py, id)
		_, frames = @kleinTilesInfo.reverse_each.find { |tile, _| tile + 384 == id }
		return false unless frames
		bitmap.blt(px, py, @animateTilesetBitmap, kleinTileRects(kleinTileFrame(frames) + 384))
		true
	end

	def retrodex_moves?(x, y)
		@map_data.zsize.times.any? do |z|
			id = @map_data[x, y, z]
			next if !id || id < 48 || @priorities[id] != 0
			id < 384 ? (@framecount[id / 48 - 1] || 0) >= 2 : @kleinTilesInfo && isKleinTile?(id)
		end
	end

	# Water, flowers: what is seen (and a tile around it) at once.
	def retrodex_moving_ground
		return false unless retrodex_layer_ready?
		@retrodex_waiting = nil
		return true if @fullyrefreshedautos && @prioautotiles.empty?
		b = @layer0.bitmap
		cells = []
		if @fullyrefreshedautos
			x1, y1 = @oxLayer0 / TILE, @oyLayer0 / TILE
			x2, y2 = (@oxLayer0 + b.width - 1) / TILE, (@oyLayer0 + b.height - 1) / TILE
			at = [@prioautotiles.size, x1, y1]
			unless @retrodex_moving_at == at
				@retrodex_moving_at = at
				places = @prioautotiles.is_a?(Hash) ? @prioautotiles.keys : @prioautotiles
				@retrodex_moving = places.select { |x, y| x >= x1 && x <= x2 && y >= y1 && y <= y2 }
			end
			cells = @retrodex_moving
		else
			retrodex_cells(b.width, b.height) { |x, y| cells << [x, y] if retrodex_moves?(x, y) }
		end
		seen, @retrodex_waiting = retrodex_by_sight(cells)
		retrodex_draw_again(b, seen)
		@retrodex_painted = Graphics.frame_count
		true
	rescue StandardError => e
		retrodex_as_before(e)
	end

	# What is on the screen or about to be, and the rest.
	def retrodex_by_sight(cells)
		right, bottom = @ox + @viewport.rect.width + TILE, @oy + @viewport.rect.height + TILE
		cells.partition do |x, y|
			x * TILE > @ox - 2 * TILE && x * TILE < right && y * TILE > @oy - 2 * TILE && y * TILE < bottom
		end
	end

	# All cleared first: the engine draws faster in places it knows are empty,
	# and one cleared just before its own picture does not count as such.
	def retrodex_draw_again(bitmap, cells)
		none = Color.new(0, 0, 0, 0)
		cells = cells.map { |x, y| [x, y, x * TILE - @oxLayer0, y * TILE - @oyLayer0] }
		cells.reject! { |_, _, px, py| px <= -TILE || py <= -TILE || px >= bitmap.width || py >= bitmap.height }
		cells.each { |_, _, px, py| bitmap.fill_rect(px, py, TILE, TILE, none) }
		cells.each { |x, y, px, py| retrodex_draw(bitmap, x, y, px, py) }
	end

	# The step of each moving tile at this frame.
	def retrodex_steps
		(1..7).map { |i| autotileFrame(i * 48) }
	end

	# The game moves its moving tiles on only at a frame that divides by 15 or so.
	# When it jumps over that frame they stay behind, and the ground that comes
	# in can be a step ahead of the rest: all of it moves on now. Not where they
	# had stopped before the jump: some games can keep them still.
	def retrodex_catch_up
		before, @retrodex_at = @retrodex_at, Graphics.frame_count
		return unless before && @retrodex_at - before > 1 && @retrodex_moved_at && before - @retrodex_moved_at < A_FRAME
		return unless shown? && retrodex_layer_ready? && @retrodex_moved_to != retrodex_steps
		repaintAutotiles
		refresh(true)
	end

	def retrodex_ground_out_of_sight
		return if !@retrodex_waiting || @retrodex_waiting.empty? || @retrodex_painted == Graphics.frame_count
		return @retrodex_waiting = nil unless retrodex_layer_ready?
		seen, @retrodex_waiting = retrodex_by_sight(@retrodex_waiting)
		retrodex_draw_again(@layer0.bitmap, seen + @retrodex_waiting.shift([A_FRAME - seen.size, 0].max))
	rescue StandardError => e
		retrodex_as_before(e)
	end

	def retrodex_drop_spare
		@retrodex_spare.dispose if @retrodex_spare
		@retrodex_spare = nil
		retrodex_drop_sheets
	end

	# The other games. The methods go in front of the game's when its first map
	# is made: by then every script that changes the class again has been read.
	NEEDED = %i[refreshLayer0 refresh update dispose shown? autotileFrame autotileNumFrames bltAutotile repaintAutotiles]

	module Moves
		def refreshLayer0(autotiles = false, *)
			if autotiles
				@retrodex_moved_at, @retrodex_moved_to = Graphics.frame_count, retrodex_steps if shown?
				return true if shown? && retrodex_moving_ground
			else
				retrodex_follow
			end
			retrodex_from_sheets { super }
		end

		def update(*)
			super
			retrodex_catch_up
			retrodex_ground_out_of_sight
		end

		# Pictures of ground that does not move stay as they are.
		def repaintAutotiles
			return super unless @autotileInfo.is_a?(Array)
			still = {}
			@autotileInfo.each_with_index do |tile, id|
				next if !tile || autotileNumFrames(id) != 1
				still[id] = tile
				@autotileInfo[id] = nil
			end
			super
		ensure
			still.each { |id, tile| @autotileInfo[id] = tile } if still
		end

		def dispose(*)
			retrodex_drop_spare
			super
		end
	end

	# Trees and roofs, in front of the characters, are one sprite a tile that
	# shows its piece of the tileset. When the tileset is taller than the
	# graphics chip takes (Sevii: 17888), the engine sends each piece to the
	# chip again to draw it: up to 90 a frame on Sevii's routes, and every few
	# steps a frame waited 50 to 160 thousandths of a second on a PC. They show
	# the same piece from the pictures of 256 tiles instead, sent once.
	module Tiles
		def getRegularTile(sprite, *rest)
			done = super
			retrodex_tile_sprite(sprite) unless @retrodex_tiles_off
			done
		end
	end

	def retrodex_tile_sprite(sprite)
		tall = retrodex_tall or return
		return unless sprite.bitmap.equal?(tall)
		at = sprite.src_rect
		return unless at.width == TILE && at.height == TILE
		rect = Rect.new(at.x, at.y, TILE, TILE)
		sheet = retrodex_small(tall, rect)
		sprite.bitmap = sheet
		sprite.src_rect.set(rect.x, rect.y, TILE, TILE)
	rescue StandardError => e
		@retrodex_tiles_off = true
		System.puts("[Retrodex] trees and roofs drawn as before: #{e.class}: #{e.message}") rescue nil
	end

	module Start
		def new(*args)
			RetrodexMapLayer.start(self) unless include?(RetrodexMapLayer)
			super
		end
	end

	def self.start(map)
		missing = NEEDED.reject { |m| map.method_defined?(m) || map.private_method_defined?(m) }
		return map.include(self) && System.puts("[Retrodex] map ground left as it is: no #{missing.join(', ')}") unless missing.empty?
		map.include(self)
		map.prepend(Moves)
		map.prepend(Tiles) if map.method_defined?(:getRegularTile) || map.private_method_defined?(:getRegularTile)
		System.puts('[Retrodex] map ground drawn a row at a time')
	rescue StandardError => e
		System.puts("[Retrodex] map ground left as it is: #{e.class}: #{e.message}") rescue nil
	end

	CLASS = /^[ \t]*class CustomTilemap\b[^\r\n#;]*/

	def self.fix(src)
		return nil if !src.is_a?(String) || src.include?('RetrodexMapLayer') || !src.include?('def refreshLayer0')
		src =~ CLASS ? src.sub(CLASS) { "#{$&}; extend RetrodexMapLayer::Start" } : nil
	end
end
# <<< retrodex-map-layer

# >>> retrodex-darkness (tested by modules/retrodex-engine/test/retrodex_darkness_test.rb)
# The dark of the caves (DarknessSprite): GS Vitro paints it again at every
# frame of a walk, a column at a time, 172 of them for the smallest light. Its
# strokes are now noted first: the same ones as last time are not painted
# again, and neighbours of the same height go in one.
module RetrodexDarkness
	class Strokes
		attr_reader :list

		def initialize(bitmap)
			@bitmap = bitmap
			@list = []
			@noted = true
		end

		def clear
			@list << [:clear] if @noted
			@bitmap.clear unless @noted
			self
		end

		def fill_rect(*args)
			return @bitmap.fill_rect(*args) unless @noted
			color = args.last
			rect = args[0]
			x, y, w, h = args.size == 2 ? [rect.x, rect.y, rect.width, rect.height] : args
			rgba = [color.red, color.green, color.blue, color.alpha]
			last = @list.last
			if last && last[2] == y && last[4] == h && last[5] == rgba && x.is_a?(Integer) && w.is_a?(Integer) &&
			   w > 0 && last[3].is_a?(Integer) && last[3] > 0 && last[1].is_a?(Integer) && last[1] + last[3] == x
				last[3] += w
			else
				@list << [:fill_rect, x, y, w, h, rgba]
			end
			self
		end

		# Anything else (a picture, a text) is not noted: what came before goes
		# on the bitmap, and so does the rest, as the game does it.
		def method_missing(name, *args, &block)
			paint if @noted
			@bitmap.__send__(name, *args, &block)
		end

		def respond_to_missing?(name, all = false)
			@bitmap.respond_to?(name, all)
		end

		def noted?
			@noted
		end

		def paint
			@noted = false
			@list.each do |what, x, y, w, h, rgba|
				what == :clear ? @bitmap.clear : @bitmap.fill_rect(x, y, w, h, Color.new(*rgba))
			end
		end
	end

	module Paint
		def refresh(*args)
			real = @darkness
			return super if !real || real.is_a?(Strokes) || real.disposed?
			strokes = Strokes.new(real)
			begin
				@darkness = strokes
				super
			ensure
				@darkness = real if @darkness.equal?(strokes)
				if strokes.noted?
					same = @retrodex_painted && @retrodex_painted[0].equal?(real) && @retrodex_painted[1] == strokes.list
					unless same || strokes.list.empty? || real.disposed?
						@retrodex_painted = nil
						strokes.paint
						@retrodex_painted = [real, strokes.list]
					end
				else
					@retrodex_painted = nil
				end
			end
		end
	end

	# In front of the game's method once all its scripts are read: some change
	# the class again further on.
	module Start
		def new(*args, &block)
			unless include?(Paint)
				prepend(Paint)
				System.puts('[Retrodex] dark of the caves painted only when it changes') rescue nil
			end
			super
		end
	end

	CLASS = /^[ \t]*class DarknessSprite\b[^\r\n#;]*/

	def self.fix(src)
		return nil if !src.is_a?(String) || src.include?('RetrodexDarkness') || !src.include?('@darkness.fill_rect')
		src =~ CLASS ? src.sub(CLASS) { "#{$&}; extend RetrodexDarkness::Start" } : nil
	end
end
# <<< retrodex-darkness

# >>> retrodex-reborn
# Pokemon Reborn (and its framework): it loads its scripts from Scripts/*.rb.
# Phone buttons like every other game: X/START menu (was B), B back and run
# when held, A also confirms typed names, Y turbo (was E), L quick save (was
# Z), R registered items (was Y); one "Phone controls" page in the app's
# language instead of the keyboard and gamepad pages and the F1 window.
module RetrodexReborn
	ROWS = {
		'it' => [
			[:dpad, 'Muoviti e scorri gli elenchi'],
			['A', 'Interagisci e conferma (anche i testi)'],
			['B', 'Indietro. Tienilo premuto per correre'],
			['X', 'Apri il menu (anche START). In lotta: Appunti campo'],
			['Y', "Turbo. In lotta: stadi di tutti i Pok\u00e9mon"],
			['L', 'Salvataggio rapido'],
			['R', 'Oggetti registrati (Usa oggetto)'],
			['SELECT', 'In lotta: Megaevoluzione e PULSE Dex'],
		],
		'en' => [
			[:dpad, 'Move and scroll through lists'],
			['A', 'Interact and confirm (typed text too)'],
			['B', 'Back. Hold it to run'],
			['X', 'Open the menu (START too). Battle: Field Notes'],
			['Y', 'Turbo. In battle: everyone\'s stat stages'],
			['L', 'Quick save'],
			['R', 'Registered items (Use Item)'],
			['SELECT', 'Battle: Mega Evolution and PULSE Dex'],
		],
		'es' => [
			[:dpad, "Mu\u00e9vete y recorre las listas"],
			['A', "Interact\u00faa y confirma (textos tambi\u00e9n)"],
			['B', "Atr\u00e1s. Mantenlo pulsado para correr"],
			['X', "Abre el men\u00fa (tambi\u00e9n START). Combate: Notas de campo"],
			['Y', "Turbo. En combate: niveles de todos"],
			['L', "Guardado r\u00e1pido"],
			['R', "Objetos registrados (Usar objeto)"],
			['SELECT', "Combate: Megaevoluci\u00f3n y PULSE Dex"],
		],
		'fr' => [
			[:dpad, "D\u00e9place-toi et parcours les listes"],
			['A', "Interagis et confirme (textes aussi)"],
			['B', "Retour. Maintiens-le pour courir"],
			['X', "Ouvre le menu (START aussi). Combat : notes de terrain"],
			['Y', "Turbo. En combat : niveaux de tous"],
			['L', "Sauvegarde rapide"],
			['R', "Objets enregistr\u00e9s (Utiliser un objet)"],
			['SELECT', "Combat : M\u00e9ga-\u00e9volution et PULSE Dex"],
		],
	}
	# Battle: Field Notes were on Y (S on a PC, no phone button) and the PULSE
	# Dex on Z (phone Y is the turbo here): X/START and SELECT instead (SELECT
	# is Mega Evolution in the moves list, so only the notes there).
	BATTLE_MENU = [
		["        cw.index += 2\n        tts(texts[cw.index + 1])\n        update_menu = true\n" \
		 "      elsif Input.trigger?(Input::Y) && canCheckFieldApp?(fieldnotes)\n" \
		 "        pbPlayCursorSE()\n        infoscene = Scene_FieldNotes_Battle.new\n" \
		 "        pbCheckPokegearScene(infoscene, fieldnotes)\n        update_menu = true\n" \
		 "      elsif Input.trigger?(Input::Z) && canCheckPulseDex?(pulsenotes)\n",
		 "        cw.index += 2\n        tts(texts[cw.index + 1])\n        update_menu = true\n" \
		 "      elsif (Input.trigger?(Input::Y) || Input.trigger?(Input::A)) && canCheckFieldApp?(fieldnotes)\n" \
		 "        pbPlayCursorSE()\n        infoscene = Scene_FieldNotes_Battle.new\n" \
		 "        pbCheckPokegearScene(infoscene, fieldnotes)\n        update_menu = true\n" \
		 "      elsif (Input.trigger?(Input::Z) || Input.trigger?(Input::X)) && canCheckPulseDex?(pulsenotes)\n"],
	]
	BATTLE_MOVES = [
		["        ttsMove(battler, cw.index, cw.zButton == 2)\n        update_menu = true\n" \
		 "      elsif Input.trigger?(Input::Y) && canCheckFieldApp?(fieldnotes)\n",
		 "        ttsMove(battler, cw.index, cw.zButton == 2)\n        update_menu = true\n" \
		 "      elsif (Input.trigger?(Input::Y) || Input.trigger?(Input::A)) && canCheckFieldApp?(fieldnotes)\n"],
	]
	BATTLE_INSPECT = [
		["          if Input.trigger?(Input::Y) && canCheckFieldApp?(fieldnotes)\n",
		 "          if (Input.trigger?(Input::Y) || Input.trigger?(Input::A)) && canCheckFieldApp?(fieldnotes)\n"],
		["        elsif Input.trigger?(Input::Z) && canCheckPulseDex?(pulsenotes)\n",
		 "        elsif (Input.trigger?(Input::Z) || Input.trigger?(Input::X)) && canCheckPulseDex?(pulsenotes)\n"],
	]
	# Bag: moving an item to another place started with Y (S on a PC; R and
	# L page the list): a "Move" entry in the item's menu starts it instead.
	SHOW_ITEM_COMMANDS = "      command = @scene.pbShowCommands(_INTL(\"{1} is selected.\", itemname), commands)\n"
	BAG_MOVE_CHOSEN = "      command = @scene.pbShowCommands(_INTL(\"{1} is selected.\", itemname), commands) # Retrodex\n" \
		"      @scene.instance_variable_set(:@retrodex_move, true) if defined?(cmdRetrodexMove) && command == cmdRetrodexMove\n"
	BAG_MOVE = [
		["        # Select item for switching if A is pressed\n        if Input.trigger?(Input::Y)\n",
		 "        # Select item for switching if A is pressed\n        if Input.trigger?(Input::Y) || RetrodexReborn.take_move(self)\n"],
		["      commands[commands.length] = _INTL(\"Cancel\")\n      # Show commands generated above\n",
		 "      cmdRetrodexMove = commands.length\n      commands[cmdRetrodexMove] = RetrodexControls.pick(RetrodexReborn::MOVE_TEXT)\n" \
		 "      commands[commands.length] = _INTL(\"Cancel\")\n      # Show commands generated above\n"],
		[SHOW_ITEM_COMMANDS, BAG_MOVE_CHOSEN],
		# The same line comes first in pbWithdrawItemScreen (no "Move" entry
		# there, hence defined?) and then in the Bag's menu: a change only
		# touches the first match, and the changed line no longer matches,
		# so the second change reaches the Bag's line.
		[SHOW_ITEM_COMMANDS, BAG_MOVE_CHOSEN],
	]
	MOVE_TEXT = { 'it' => 'Sposta', 'en' => 'Move', 'es' => 'Mover', 'fr' => "D\u00e9placer" }

	# The Bag scene starts moving the chosen item once, after "Move".
	def self.take_move(scene)
		return false unless scene.instance_variable_get(:@retrodex_move)
		scene.instance_variable_set(:@retrodex_move, false)
		true
	end
	CHOICE = $RETRODEX_DESKTOP ? { 'it' => 'Comandi', 'en' => 'Controls', 'es' => 'Controles', 'fr' => 'Commandes' } : {
		'it' => 'Comandi telefono',
		'en' => 'Phone controls',
		'es' => "Controles del tel\u00e9fono",
		'fr' => "Commandes du t\u00e9l\u00e9phone",
	}
	AFTER = {
		'it' => ['Puoi rivedere i comandi quando vuoi dal menu, ', 'alla voce Controls.'],
		'en' => ['You can see the controls again anytime from the ', 'menu, under Controls.'],
		'es' => ["Puedes volver a ver los controles cuando quieras ", "desde el men\u00fa, en Controls."],
		'fr' => ["Tu peux revoir les commandes quand tu veux depuis ", "le menu, dans Controls."],
	}
	PC_CHOICES = ['Keyboard Controls', 'Gamepad Controls', 'Discord Activity', 'Continue']

	SCENE_MAP = [
		# Pause menu on X/START (Input::A) instead of B.
		["    # Pause Menu\n    if Input.trigger?(Input::B)\n",
		 "    # Pause Menu\n    if Input.trigger?(Input::A)\n"],
		# Input::A held was smart travel, released it switched autorun: now menu.
		["    if Input.time?(Input::A) >= 0.5\n      unless pbMapInterpreterRunning?\n        smartTravel()\n",
		 "    if false\n      unless pbMapInterpreterRunning?\n        smartTravel()\n"],
		["    elsif Input.release?(Input::A) && !Input.press?(Input::A)\n",
		 "    elsif false\n"],
		# Quick save on L (was Z: held = coordinates, released = save).
		["    if Input.time?(Input::Z) >= 0.5\n", "    if false\n"],
		["    elsif Input.release?(Input::Z) && !Input.press?(Input::Z)\n",
		 "    elsif Input.trigger?(Input::L)\n"],
		# Ready menu (registered items) on R.
		["    # Ready menu\n    if Input.trigger?(Input::Y)\n",
		 "    # Ready menu\n    if Input.trigger?(Input::R)\n"],
	]
	WALK_RUN = [
		# Hold B to run (was the D key / R2), like in the other games. Reborn
		# runs by itself by default (autorunning 0): here B alone decides.
		["    autorunning = $Settings.autorunning == 0 ? true : false\n",
		 "    autorunning = false\n"],
		["Input.press?(Input::D))\n      autorunning = !autorunning",
		 "Input.press?(Input::B))\n      autorunning = !autorunning"],
	]
	TEXT_ENTRY = [
		# Gamepad A confirms a typed name or password (was Enter only).
		["elsif (Input.triggerex?(Input::KEY_RETURN) || ($joiplay && Input.trigger?(Input::C))) && @sprites[\"entry\"].text.length >= @minlength",
		 "elsif (Input.triggerex?(Input::KEY_RETURN) || RetrodexReborn.confirm_text?) && @sprites[\"entry\"].text.length >= @minlength"],
	]
	# The help under the name box names PC keys.
	TEXT_HELP = [
		# The source writes the line break as backslash + n inside the string.
		['Enter text using the keyboard.  Press\nESC to cancel, or ENTER to confirm.',
		 'Type with the phone keyboard.\nEnter (or A) confirms, B cancels.'],
		['Enter text using the keyboard.\nPress ENTER to confirm.',
		 'Type with the phone keyboard.\nEnter (or A) confirms.'],
	]
	TEXT_CANCEL = [
		# Gamepad B cancels a name that may be left empty (was Esc only).
		["if (Input.triggerex?(Input::KEY_ESCAPE) || ($joiplay && Input.trigger?(Input::B))) && @minlength == 0",
		 "if (Input.triggerex?(Input::KEY_ESCAPE) || RetrodexControls.cancel_text?) && @minlength == 0"],
	]
	# Kernel.pbFreeText (passwords and other free text): same A and B.
	FREE_TEXT = [
		["Input.triggerex?(Input::KEY_ESCAPE) || ($joiplay && Input.trigger?(Input::B))\n",
		 "Input.triggerex?(Input::KEY_ESCAPE) || RetrodexControls.cancel_text?\n"],
		["Input.triggerex?(Input::KEY_RETURN) || ($joiplay && Input.trigger?(Input::C))\n",
		 "Input.triggerex?(Input::KEY_RETURN) || RetrodexReborn.confirm_text?\n"],
	]
	CONTROLS = <<~'RUBY'
		# Retrodex: one page with the phone buttons.
		class RetrodexRebornControlsScene
			def pbRender
				viewport = Viewport.new(0, 0, Graphics.width, Graphics.height)
				viewport.z = 99999
				sprite = Sprite.new(viewport)
				sprite.bitmap = Bitmap.new(512, 384)
				RetrodexControls.draw_page(sprite.bitmap, RetrodexControls.pick(RetrodexReborn::ROWS), :back)
				sprite.x = (Graphics.width - 512) / 2
				sprite.y = (Graphics.height - 384) / 2
				loop do
					Graphics.update
					Input.update
					break if Input.trigger?(Input::B) || Input.trigger?(Input::C)
				end
				Input.update
				sprite.bitmap.dispose
				sprite.dispose
				viewport.dispose
			end
		end
		class DefaultKeyboardControlsScene
			def pbRender; RetrodexRebornControlsScene.new.pbRender; end
		end
		class DefaultGamepadControlsScene
			def pbRender; RetrodexRebornControlsScene.new.pbRender; end
		end
		def controlsDialogue
			pbFadeOutIn(99999) { RetrodexRebornControlsScene.new.pbRender }
		end
	RUBY

	# Reborn never sets $game_temp.in_battle: a battle is the time spent in
	# PokeBattle_Battle#pbStartBattle (recorded battles call it with super).
	def self.in_battle?
		(@battles || 0) > 0
	end

	module Battle
		def pbStartBattle(*args, **more, &block)
			RetrodexReborn.battle_depth(1)
			super
		ensure
			RetrodexReborn.battle_depth(-1)
		end
	end

	def self.battle_depth(d)
		@battles = [(@battles || 0) + d, 0].max
	end

	def self.watch_battle
		@tp = TracePoint.new(:end) do |tp|
			klass = tp.self
			next unless klass.is_a?(Class) && klass.name == 'PokeBattle_Battle'
			klass.prepend(Battle) unless klass.ancestors.include?(Battle)
			@tp.disable
		end
		@tp.enable
	end

	def self.game?
		File.file?('Scripts/Reborn/Bootstrap.rb') && File.file?('Scripts/Controls.rb')
	end

	def self.confirm_text?
		RetrodexControls.confirm_text?
	end

	# Phone Y sends Input::Z: here it is the turbo key (Input::E), and Z's own
	# uses (quick save, PULSE notes) are off, so one press does one thing.
	# In battle phone Y shows everyone's stat stages (Ctrl on a PC) instead
	# of the turbo.
	module Buttons
		%i[trigger? press? repeat? release?].each do |m|
			define_method(m) do |b, *rest|
				return false if b == Input::Z
				battle = RetrodexReborn.in_battle?
				return super(b, *rest) || super(Input::Z, *rest) if b == Input::CTRL && battle
				return false if b == Input::E && battle
				super(b == Input::E ? Input::Z : b, *rest)
			end
		end
		def time?(b, *rest)
			return 0 if b == Input::Z || (b == Input::E && RetrodexReborn.in_battle?)
			super(b == Input::E ? Input::Z : b, *rest)
		end
	end

	# Data/Map051.rxdata, event 1: the opening choice "Keyboard Controls /
	# Gamepad Controls / Discord Activity / Continue" becomes "Phone controls
	# / Continue", and the note on F1 says where to find the page again.
	def self.fix_intro(map)
		ev = map.events[1] rescue nil
		list = ev && ev.pages[0] && ev.pages[0].list
		return false unless list
		i = list.index { |c| c.code == 102 && c.parameters[0] == PC_CHOICES }
		return false unless i
		indent = list[i].indent
		ends = list.index.with_index { |c, k| k > i && c.code == 404 && c.indent == indent }
		return false unless ends
		branch = list[i + 1...ends]
		gamepad = branch.index { |c| c.code == 402 && c.parameters[0] == 1 }
		cont = branch.index { |c| c.code == 402 && c.parameters[0] == 3 }
		return false unless gamepad && cont
		list[i].parameters = [[RetrodexControls.pick(CHOICE), 'Continue'], 2]
		branch[cont].parameters = [1, 'Continue']
		list[i + 1...ends] = branch[0...gamepad] + branch[cont..-1]
		ends = list.index.with_index { |c, k| k > i && c.code == 404 && c.indent == indent }
		note = list[ends + 1]
		if note && note.code == 101 && list[ends + 2] && list[ends + 2].code == 401
			text = RetrodexControls.pick(AFTER)
			note.parameters = [text[0]]
			list[ends + 2].parameters = [text[1]]
		end
		true
	end

	# The update check at start needs Ruby's openssl, which the iPhone engine
	# does not have: there the missing library (a LoadError, not caught by
	# the game) closed Reborn at once. Without openssl the check is skipped,
	# as when the network is down.
	UPDATER = [["Updater.initializeAvailableVersion", "Updater.initializeAvailableVersion if RetrodexReborn.network_check?"]]

	def self.network_check?
		return @network unless @network.nil?
		@network = begin
			require 'openssl'
			true
		rescue LoadError
			RetrodexSource.log('Reborn: no openssl in this engine, update check off')
			false
		end
	end

	# Bug of the game itself: the PC's Item Storage list (Bag.rb,
	# ItemStorageScene#pbChooseItem) returns the storage entry [item, quantity]
	# instead of the item, so Withdraw and Toss stop the game (getItemName /
	# pbIsImportantItem? on an Array). Every player has a Potion stored there
	# from the start. Added after Bag.rb: the chosen entry becomes its item.

	def self.run
		return unless game?
		Input.singleton_class.prepend(Buttons)
		watch_battle
		RetrodexSource.patch_file('Updater.rb', 'Reborn: update check only with openssl', UPDATER)
		RetrodexSource.patch_file('Scene_Map.rb', 'Reborn: X/START menu, L quick save, R items', SCENE_MAP)
		RetrodexSource.patch_file('Walk_Run.rb', 'Reborn: hold B to run', WALK_RUN)
		RetrodexSource.patch_file('TextEntry.rb', 'Reborn: A confirms typed text', TEXT_ENTRY)
		RetrodexSource.patch_file('TextEntry.rb', 'Reborn: typing help names A and B', TEXT_HELP) unless $RETRODEX_DESKTOP
		RetrodexSource.patch_file('TextEntry.rb', 'Reborn: B cancels typed text', TEXT_CANCEL)
		RetrodexSource.patch_file('TextEntry.rb', 'Reborn: A and B in free text', FREE_TEXT)
		RetrodexSource.patch_file('Controls.rb', 'Reborn: phone controls page', [], CONTROLS)
		RetrodexSource.patch_file('Battle_Scene.rb', 'Reborn: Field Notes on X/START, PULSE Dex on SELECT (battle menu)', BATTLE_MENU)
		RetrodexSource.patch_file('Battle_Scene.rb', 'Reborn: Field Notes on X/START (moves)', BATTLE_MOVES)
		RetrodexSource.patch_file('Battle_Inspect.rb', 'Reborn: Field Notes on X/START, PULSE Dex on SELECT (inspect)', BATTLE_INSPECT)
		RetrodexSource.patch_file('Bag.rb', 'Reborn: Move entry in the Bag', BAG_MOVE)
		RetrodexSource.on_load_data(/Map051\.rxdata\z/i) do |map|
			RetrodexSource.log(fix_intro(map) ? 'Reborn: opening choice is now Phone controls' : 'Reborn: opening choice differs, left as it is')
		end
		RetrodexSource.log('Reborn: phone buttons ready, Y = turbo')
	rescue Exception => e
		RetrodexSource.log("Reborn controls not set: #{e.class}: #{e.message}")
	end
end

# <<< retrodex-reborn

# >>> retrodex-fireash
# Pokemon Fire Ash (Essentials 19, Data/Scripts.rxdata): X/START open the
# menu (was B), B runs when held (was X/Z), Y changes the game speed (was R),
# R opens the Ready menu (was Y/D), L quick save as before; the professor's
# four orange PC pages become one page with the phone buttons.
module RetrodexFireAsh
	ROWS = {
		'it' => [
			[:dpad, 'Muoviti e scorri gli elenchi'],
			['A', 'Interagisci e conferma (anche i testi)'],
			['B', 'Indietro. Tienilo premuto per correre'],
			['X', 'Apri il menu (anche START)'],
			['Y', "Velocit\u00e0 del gioco (1x, 2x, 3x)"],
			['L', 'Salvataggio rapido. Database Raid: avanti'],
			['R', 'Menu rapido degli oggetti registrati'],
			['SELECT', 'Salta in cima agli elenchi'],
		],
		'en' => [
			[:dpad, 'Move and scroll through lists'],
			['A', 'Interact and confirm (typed text too)'],
			['B', 'Back. Hold it to run'],
			['X', 'Open the menu (START too)'],
			['Y', 'Game speed (1x, 2x, 3x)'],
			['L', 'Quick save. Raid Database: next'],
			['R', 'Ready menu of registered items'],
			['SELECT', 'Jump to the top of lists'],
		],
		'es' => [
			[:dpad, "Mu\u00e9vete y recorre las listas"],
			['A', "Interact\u00faa y confirma (textos tambi\u00e9n)"],
			['B', "Atr\u00e1s. Mantenlo pulsado para correr"],
			['X', "Abre el men\u00fa (tambi\u00e9n START)"],
			['Y', "Velocidad del juego (1x, 2x, 3x)"],
			['L', "Guardado r\u00e1pido. Incursiones: siguiente"],
			['R', "Men\u00fa r\u00e1pido de objetos registrados"],
			['SELECT', "Ir al principio de las listas"],
		],
		'fr' => [
			[:dpad, "D\u00e9place-toi et parcours les listes"],
			['A', "Interagis et confirme (textes aussi)"],
			['B', "Retour. Maintiens-le pour courir"],
			['X', "Ouvre le menu (START aussi)"],
			['Y', "Vitesse du jeu (1x, 2x, 3x)"],
			['L', "Sauvegarde rapide. Base des Raids : suivant"],
			['R', "Menu rapide des objets enregistr\u00e9s"],
			['SELECT', "Remonte en haut des listes"],
		],
	}
	HELP_PICTURE = %r{(\A|[/\\])Controls help[/\\]help_bg(\.png)?\z}i
	NAMING_PICTURE = %r{(\A|[/\\])Naming[/\\]overlay_controls(\.png)?\z}i
	# Name screen: the labels over the tabs and the BACK and OK buttons named
	# PC controls (SPECIAL, BACK, ACTION): they become the phone buttons.
	# [x, y, w, h, bar colour, label], in the 480x206 picture.
	NAMING_LABELS = [
		[118, 5, 66, 12, [80, 176, 200], 'R'],
		[300, 5, 68, 12, [208, 136, 192], 'B'],
		[380, 5, 72, 12, [184, 144, 224], 'X'],
	]
	CREAM = [248, 240, 208]

	def self.draw_naming(b)
		return unless b.width == 480 && b.height == 206
		NAMING_LABELS.each do |x, y, w, h, bar, label|
			b.fill_rect(x, y, w, h, Color.new(*bar))
			b.font.bold = true rescue nil
			b.font.size = 14
			b.font.color = Color.new(*CREAM)
			b.draw_text(x, y + RetrodexControls.ink_offset(b, h), w, h, RetrodexControls.label(label), 1)
		end
	end

	INPUT = [
		# Input::SPECIAL (Ready menu...) on R, Input::AUX2 (speed) on phone Y.
		["      end\n      \n      return key\n",
		 "      end\n      key = RetrodexFireAsh.swap(key)\n      return key\n"],
	]
	SCENE_MAP = [
		["elsif Input.def_trigger?(Input::BACK) # bypass swapped back/action inputs",
		 "elsif Input.def_trigger?(Input::ACTION) # bypass swapped back/action inputs"],
	]
	PLAYER = [
		["^ Input.def_press?(Input::ACTION)", "^ Input.def_press?(Input::BACK)"],
	]
	PAUSE_MENU = [
		# X/START close the menu they opened, like B.
		["if Input.trigger?(Input::BACK) || Input.def_trigger?(Input::BACK)",
		 "if Input.trigger?(Input::BACK) || Input.def_trigger?(Input::BACK) || Input.def_trigger?(Input::ACTION)"],
	]
	CONTROLS = <<~'RUBY'
		# Retrodex: the four PC pages become one page with the phone buttons
		# (Graphics/Pictures/Controls help/help_bg, drawn by Retrodex).
		class ButtonEventScene < EventScene
			def initialize(viewport = nil)
				super
				Graphics.freeze
				addImage(0, 0, "Graphics/Pictures/Controls help/help_bg")
				Graphics.transition(20)
				onCTrigger.set(method(:pbOnScreenEnd))
			end

			def pbOnScreenEnd(scene, *args, **more)
				Graphics.freeze
				Graphics.transition(20, "fadetoblack")
				scene.dispose
			end
		end
	RUBY

	def self.game?
		RetrodexControls.game_title =~ /\AFire Ash/i ? true : false
	end

	# Max Raid Database (plugin): the next species was on JUMPDOWN (Input::Y,
	# no phone button); L too.
	RAID_DB = [
		["      elsif Input.trigger?(Input::JUMPDOWN)\n        if @raidlist.length>1 && pkmn!=@raidlist.last\n",
		 "      elsif Input.trigger?(Input::JUMPDOWN) || Input.trigger?(Input::L)\n        if @raidlist.length>1 && pkmn!=@raidlist.last\n"],
	]

	def self.swap(key)
		return Input::R if key == Input::Z
		return Input::Z if key == Input::R
		key
	end

	def self.run
		return unless game?
		RetrodexSource.patch_script('Input', 'Fire Ash: Y speed, R Ready menu', INPUT)
		RetrodexSource.patch_script('Scene_Map', 'Fire Ash: X/START menu', SCENE_MAP)
		RetrodexSource.patch_script('Game_Player_Visuals', 'Fire Ash: hold B to run', PLAYER)
		RetrodexSource.patch_script('UI_PauseMenu', 'Fire Ash: X/START close the menu', PAUSE_MENU)
		if RetrodexSource.patch_script('UI_Controls', 'Fire Ash: phone controls page', replace: CONTROLS)
			RetrodexControls.replace_picture(HELP_PICTURE, 512, 384) do |b|
				RetrodexControls.draw_page(b, RetrodexControls.pick(ROWS), :continue)
			end
		end
		RetrodexControls.modify_picture(NAMING_PICTURE) { |b| draw_naming(b) }
		RetrodexSource.on_load_data(/PluginScripts\.rxdata\z/i) do |data|
			RetrodexSource.patch_plugins(data, [['Fire Ash: L next species in the Raid Database', RAID_DB]])
		end
	rescue Exception => e
		RetrodexSource.log("Fire Ash controls not set: #{e.class}: #{e.message}")
	end
end
# <<< retrodex-fireash

# >>> retrodex-ut
# Pokemon Unbreakable Ties (Essentials 19.1, scripts in Data/Scripts/**/*.rb
# read with File.open + read, plugins in Data/PluginScripts.rxdata, map
# texts in Spanish with Data/english.dat for English). Phone buttons like the
# other games: X/START menu (was B), B runs when held (was X), Y turbo (was
# L), R Ready menu (was Y); A also confirms typed names; one controls page;
# game texts that name PC keys name the phone buttons.
module RetrodexUT
	ROWS = {
		'it' => [
			[:dpad, 'Muoviti e scorri gli elenchi'],
			['A', 'Interagisci e conferma (anche i testi)'],
			['B', 'Indietro. Tienilo premuto per correre'],
			['X', 'Apri il menu (anche START)'],
			['Y', 'Turbo: accelera il gioco'],
			['L', "Pagina gi\u00f9 negli elenchi e nei Box"],
			['R', 'Menu rapido degli oggetti registrati'],
			['SELECT', 'Salta in cima agli elenchi'],
		],
		'en' => [
			[:dpad, 'Move and scroll through lists'],
			['A', 'Interact and confirm (typed text too)'],
			['B', 'Back. Hold it to run'],
			['X', 'Open the menu (START too)'],
			['Y', 'Turbo: speed up the game'],
			['L', 'Page down in lists and Boxes'],
			['R', 'Ready menu of registered items'],
			['SELECT', 'Jump to the top of lists'],
		],
		'es' => [
			[:dpad, "Mu\u00e9vete y recorre las listas"],
			['A', "Interact\u00faa y confirma (textos tambi\u00e9n)"],
			['B', "Atr\u00e1s. Mantenlo pulsado para correr"],
			['X', "Abre el men\u00fa (tambi\u00e9n START)"],
			['Y', "Turbo: acelera el juego"],
			['L', "P\u00e1gina abajo en listas y Cajas"],
			['R', "Men\u00fa r\u00e1pido de objetos registrados"],
			['SELECT', "Ir al principio de las listas"],
		],
		'fr' => [
			[:dpad, "D\u00e9place-toi et parcours les listes"],
			['A', "Interagis et confirme (textes aussi)"],
			['B', "Retour. Maintiens-le pour courir"],
			['X', "Ouvre le menu (START aussi)"],
			['Y', "Turbo : acc\u00e9l\u00e8re le jeu"],
			['L', "Page suivante dans les listes et les Bo\u00eetes"],
			['R', "Menu rapide des objets enregistr\u00e9s"],
			['SELECT', "Remonte en haut des listes"],
		],
	}
	TYPE_HELP = $RETRODEX_DESKTOP ? RetrodexControls::PC_TYPE_HELP : {
		'it' => ["Scrivi con la tastiera del telefono.\nA o Invio per confermare.", "Scrivi con la tastiera del telefono.\nA o Invio per confermare."],
		'en' => ["Type with the phone keyboard.\nA or Enter to confirm.", "Type with the phone keyboard.\nA or Enter to confirm."],
		'es' => ["Escribe con el teclado del tel\u00e9fono.\nA o Intro para confirmar.", "Escribe con el teclado del tel\u00e9fono.\nA o Intro para confirmar."],
		'fr' => ["\u00c9cris avec le clavier du t\u00e9l\u00e9phone.\nA ou Entr\u00e9e pour confirmer.", "\u00c9cris avec le clavier du t\u00e9l\u00e9phone.\nA ou Entr\u00e9e pour confirmer."],
	}
	TURBO_TEXT = {
		'it' => "Per attivare il <b>turbo</b> premi il tasto <b>{Y}</b>. Consigliato solo in lotta e fuori dalle scene. Si disattiva premendolo di nuovo.",
		'en' => "To activate <b>turbo</b> mode, press the <b>{Y}</b> button. It's only recommended in battle and outside cutscenes. It deactivates by pressing it a second time.",
		'es' => "Para activar el <b>turbo</b> pulsa el bot\u00f3n <b>{Y}</b>. Solo se recomienda en combate y fuera de las escenas. Se desactiva puls\u00e1ndolo otra vez.",
		'fr' => "Pour activer le <b>turbo</b>, appuie sur le bouton <b>{Y}</b>. Conseill\u00e9 seulement en combat et hors des cin\u00e9matiques. Il se d\u00e9sactive en appuyant une seconde fois.",
	}
	SHOOT_TEXT = {
		'it' => "Il tuo stato cambier\u00e0 temporaneamente in \"trasformato\" e potrai \\c[2]sparare\\c[0] con il \\c[2]tasto {A}\\c[0].",
		'en' => "Your state will temporarily change to \"transformed\" and you'll be able to \\c[2]shoot\\c[0] with the \\c[2]{A} button\\c[0].",
		'es' => "Tu estado cambiar\u00e1 temporalmente a \"transformado\" y podr\u00e1s \\c[2]disparar\\c[0] con el \\c[2]bot\u00f3n {A}\\c[0].",
		'fr' => "Ton \u00e9tat passera temporairement \u00e0 \"transform\u00e9\" et tu pourras \\c[2]tirer\\c[0] avec le \\c[2]bouton {A}\\c[0].",
	}
	HELP_PICTURE = %r{(\A|[/\\])Controls help[/\\]help_bg(\.png)?\z}i
	NAMING_PICTURE = %r{(\A|[/\\])Naming[/\\]overlay_controls(\.png)?\z}i
	DITTO_MAPS = /Map(567|568|570|571|572)\.rxdata\z/i

	SCENE_MAP = [
		["      elsif Input.trigger?(Input::BACK)\n        unless $game_system.menu_disabled || $game_player.moving?\n",
		 "      elsif Input.trigger?(Input::ACTION)\n        unless $game_system.menu_disabled || $game_player.moving?\n"],
	]
	PLAYER = [["    run_key = Input::ACTION\n", "    run_key = Input::BACK\n"]]
	SPEED_UP = [["trigger?(Input::AUX1) && (!$game_switches", "trigger?(Input::AUX2) && (!$game_switches"]]
	TEXT_ENTRY = [
		["_INTL(\"Enter text using the keyboard. Press\\nEnter to confirm, or Esc to cancel.\")",
		 "RetrodexControls.pick(RetrodexUT::TYPE_HELP)[0]"],
		["_INTL(\"Enter text using the keyboard.\\nPress Enter to confirm.\")",
		 "RetrodexControls.pick(RetrodexUT::TYPE_HELP)[1]"],
		["      elsif Input.triggerex?(:RETURN) && @sprites[\"entry\"].text.length>=@minlength\n",
		 "      elsif (Input.triggerex?(:RETURN) || RetrodexControls.confirm_text?) && @sprites[\"entry\"].text.length>=@minlength\n"],
	]
	FREE_TEXT = [
		["    elsif Input.triggerex?(:RETURN)\n      ret=window.text\n",
		 "    elsif Input.triggerex?(:RETURN) || RetrodexControls.confirm_text?\n      ret=window.text\n"],
	]
	SUMMARY = [
		["Press <c3=C60000,FF7373>D or SPECIAL<c3=404040,B0B0B0> for more info", "Press <c3=C60000,FF7373>\#{RetrodexControls.label('R')}<c3=404040,B0B0B0> for more info"],
	]
	SUMMARY_BACK = [
		["Press <c3=C60000,FF7373>X or ESC<c3=404040,B0B0B0> to go back", "Press <c3=C60000,FF7373>\#{RetrodexControls.label('B')}<c3=404040,B0B0B0> to go back"],
	]
	MENU = [
		# X/START close the pause menu they opened, like B.
		["        break if @scene.close || Input.trigger?(Input::B)\n",
		 "        break if @scene.close || Input.trigger?(Input::B) || Input.trigger?(Input::A)\n"],
	]
	CONTROLS = <<~'RUBY'
		# Retrodex: the four PC pages become one page with the phone buttons
		# (Graphics/Pictures/Controls help/help_bg, drawn by Retrodex).
		class ButtonEventScene < EventScene
			def initialize(viewport = nil)
				super
				Graphics.freeze
				addImage(0, 0, "Graphics/Pictures/Controls help/help_bg")
				Graphics.transition(20)
				onCTrigger.set(method(:pbOnScreenEnd))
			end

			def pbOnScreenEnd(scene, *args, **more)
				Graphics.freeze
				Graphics.transition(20, "fadetoblack")
				scene.dispose
			end
		end
	RUBY

	def self.game?
		RetrodexControls.game_title =~ /Unbreakable Ties/i ? true : false
	end

	# Phone Y sends Input::Z (SPECIAL) and phone R Input::R (AUX2): swapped, so
	# Y is the turbo key (AUX2 after the change below) and R the Ready menu.
	# JUMPDOWN (Input::Y, no phone button: page down in lists, next Box,
	# next Purify Chamber set) is phone L too, free everywhere it is read.
	module Buttons
		%i[trigger? press? repeat? release?].each do |m|
			define_method(m) do |b, *rest|
				hit = super(RetrodexUT.swap(b), *rest)
				hit || (b == Input::Y ? super(Input::L, *rest) : hit)
			end
		end
	end

	def self.swap(key)
		return Input::R if key == Input::Z
		return Input::Z if key == Input::R
		key
	end

	# Plugins reading the game's R (AUX2), which the swap puts on phone Y:
	# phone R (the game's SPECIAL, unused there) too.
	EVS = [["        elsif Input.trigger?(Input::R)\n          max_addable",
	        "        elsif Input.trigger?(Input::R) || Input.trigger?(Input::SPECIAL)\n          max_addable"]]
	GACHA = [["      if Input.trigger?(Input::R)\n        changeBanner(0)",
	          "      if Input.trigger?(Input::R) || Input.trigger?(Input::SPECIAL)\n        changeBanner(0)"]]

	def self.fix_turbo_text(map)
		RetrodexSource.each_list(map) do |list|
			list.each do |c|
				next unless c.code == 101 && c.parameters[0].is_a?(String) && c.parameters[0].start_with?('Para activar el <b>turbo</b>')
				c.parameters[0] = RetrodexControls.pick(TURBO_TEXT)
				RetrodexSource.log('Unbreakable Ties: turbo text names Y')
			end
		end
	end

	# Ditto minigame: "transform with the run button" read the X button
	# (11 = Input::A) in the events; running is on B (12) now. Shooting is A.
	def self.fix_ditto(map)
		RetrodexSource.each_list(map) do |list|
			list.each do |c|
				if c.code == 111 && c.parameters == [11, 11]
					c.parameters = [11, 12]
				elsif c.code == 101 && c.parameters[0].is_a?(String) && c.parameters[0].include?("('C' / 'Espacio'")
					c.parameters[0] = RetrodexControls.pick(SHOOT_TEXT)
				end
			end
		end
		RetrodexSource.log('Unbreakable Ties: Ditto minigame on B')
	end

	def self.run
		return unless game?
		Input.singleton_class.prepend(Buttons)
		RetrodexSource.patch_file('002_Scene_Map.rb', 'Unbreakable Ties: X/START menu', SCENE_MAP)
		RetrodexSource.patch_file('010_Game_Player_Visuals.rb', 'Unbreakable Ties: hold B to run', PLAYER)
		RetrodexSource.patch_file('002_Speed_Up.rb', 'Unbreakable Ties: Y turbo', SPEED_UP)
		RetrodexSource.patch_file('024_UI_TextEntry.rb', 'Unbreakable Ties: A confirms typed text', TEXT_ENTRY)
		RetrodexSource.patch_file('011_Messages.rb', 'Unbreakable Ties: A confirms free text', FREE_TEXT)
		RetrodexSource.patch_file('002_UI_Controls.rb', 'Unbreakable Ties: phone controls page', :replace, CONTROLS)
		RetrodexSource.on_load_data(/PluginScripts\.rxdata\z/i) do |data|
			RetrodexSource.patch_plugins(data, [
				['Unbreakable Ties: A confirms typed text', TEXT_ENTRY],
				['Unbreakable Ties: summary names R', SUMMARY],
				['Unbreakable Ties: summary names B', SUMMARY_BACK],
				['Unbreakable Ties: X/START close the menu', MENU],
				['Unbreakable Ties: EV redistributor, all EVs on R', EVS],
				['Unbreakable Ties: Gachapon banner on R', GACHA],
			])
		end
		RetrodexSource.on_load_data(/Map022\.rxdata\z/i) { |map| fix_turbo_text(map) }
		RetrodexSource.on_load_data(DITTO_MAPS) { |map| fix_ditto(map) }
		RetrodexControls.replace_picture(HELP_PICTURE, 512, 384) do |b|
			RetrodexControls.draw_page(b, RetrodexControls.pick(ROWS), :continue)
		end
		RetrodexControls.modify_picture(NAMING_PICTURE) { |b| RetrodexFireAsh.draw_naming(b) }
		RetrodexSource.log('Unbreakable Ties: phone buttons ready')
	rescue Exception => e
		RetrodexSource.log("Unbreakable Ties controls not set: #{e.class}: #{e.message}")
	end
end
# <<< retrodex-ut

# >>> retrodex-xeno
# Xenoverse (Essentials 16-era game for RPG Maker XP, Ruby 1.8; its scripts
# are files, Data/Scripts/*.rb, read by a small loader in Scripts.rxdata).
module RetrodexXeno
	# Top-level class variables: allowed by Ruby 1.8, an error since Ruby 3.
	WIN32API = [
		["else\n  @@RGSSWINDOW=nil\n", "else\nclass Win32API\n  @@RGSSWINDOW=nil\n"],
		["    raise \"Can't find RGSS player window\"\n    return 0\n  end\nend", "    raise \"Can't find RGSS player window\"\n    return 0\n  end\nend\nend"],
	]

	# "begin ... else ... end" without rescue: allowed by Ruby 1.8 (the else
	# part runs after the body), a syntax error since. A rescue that raises
	# again keeps the same behaviour.
	ONLINE = [
		["          yield record\n        else\n", "          yield record\n        rescue Exception\n          raise\n        else\n"],
		["            yield record\n          end\n        else\n", "            yield record\n          end\n        rescue Exception\n          raise\n        else\n"],
	]

	# A fallback for players without the screen-size script: it checks for
	# pbSetResizeFactor with respond_to?, which skips private methods, so it
	# always runs and its snap_to_bitmap returns nil. Battle intros and the
	# other effects that start from a picture of the screen get the engine's.
	NO_SNAP = [["    def self.snap_to_bitmap; return nil; end\n", ""]]

	# Phone buttons like the other games: X/START open the menu (was B), B
	# goes back and runs when held (was the Z key), L uses the registered Key
	# Item (was F5). Y map, R hidden moves and SELECT achievements as before.
	SCENE_MAP = [
		["    if Input.trigger?(Input::B)\n      unless pbMapInterpreterRunning? or $game_system.menu_disabled or $game_player.moving? or $game_switches[802]\n",
		 "    if Input.trigger?(Input::A)\n      unless pbMapInterpreterRunning? or $game_system.menu_disabled or $game_player.moving? or $game_switches[802]\n"],
		["    if Input.trigger?(Input::F5)\n", "    if Input.trigger?(Input::F5) || Input.trigger?(Input::L)\n"],
		# The rhythm gym restarts with the R key of a PC keyboard: R does it
		# there instead of opening the hidden moves.
		["    if ($MKXP ? Input.triggerex?(:R) : Input.triggerex?(0x52)) && $game_switches[943]",
		 "    if (($MKXP ? Input.triggerex?(:R) : Input.triggerex?(0x52)) || Input.trigger?(Input::R)) && $game_switches[943]"],
		["      if Input.trigger?(Input::R)\n        unless pbMapInterpreterRunning?",
		 "      if Input.trigger?(Input::R) && !$game_switches[943]\n        unless pbMapInterpreterRunning?"],
	]
	RUN = [["    return Input.press?(Input::A) &&\n", "    return Input.press?(Input::B) &&\n"]]

	# The depth of the bush a character stands in was never noted down: the
	# game loaded the picture of each such character again on every frame.
	BUSH = [["      @character_hue = @character.character_hue\n      if @tile_id >= 384\n        @charbitmap.dispose",
		"      @character_hue = @character.character_hue\n      @oldbushdepth = @character.bush_depth\n      if @tile_id >= 384\n        @charbitmap.dispose"]]

	# Names and passwords are typed on a PC keyboard only (no letter grid in
	# this game): the phone keyboard types, gamepad A confirms and B cancels
	# (Enter and Esc as before), and the help line says so.
	TEXT_ENTRY = [
		["    if Input.triggerex?(0x1B)\n      ret=currenttext\n",
		 "    if Input.triggerex?(0x1B) || RetrodexControls.cancel_text?\n      ret=currenttext\n"],
		["    if Input.triggerex?(13)\n      ret=window.text\n",
		 "    if Input.triggerex?(13) || RetrodexControls.confirm_text?\n      ret=window.text\n"],
		["      if Input.triggerex?(0x1B) && @minlength==0\n",
		 "      if (Input.triggerex?(0x1B) || RetrodexControls.cancel_text?) && @minlength==0\n"],
		["      if Input.triggerex?(13) && @sprites[\"entry\"].text.length>=@minlength\n",
		 "      if (Input.triggerex?(13) || RetrodexControls.confirm_text?) && @sprites[\"entry\"].text.length>=@minlength\n"],
		# The game turns the phone keyboard off only on Enter: left with A, B
		# or Esc it stayed on, and any later tap on the screen opened it.
		["  window.dispose\n  Input.update\n  return ret\nend\n",
		 "  window.dispose\n  Input.text_input = false if Input.respond_to?(:text_input=)\n  Input.update\n  return ret\nend\n"],
		["  def pbEndScene\n    pbFadeOutAndHide(@sprites)\n    pbDisposeSpriteHash(@sprites)\n    @viewport.dispose\n  end\n",
		 "  def pbEndScene\n    pbFadeOutAndHide(@sprites)\n    pbDisposeSpriteHash(@sprites)\n    @viewport.dispose\n    Input.text_input = false if Input.respond_to?(:text_input=)\n  end\n"],
	]
	TEXT_HELP = [
		['_INTL("Enter text using the keyboard. Press ESC to cancel, or ENTER to confirm.")',
		 'RetrodexControls.pick(RetrodexXeno::TYPE_HELP)[0]'],
		['_INTL("Enter text using the keyboard. Press ENTER to confirm.")',
		 'RetrodexControls.pick(RetrodexXeno::TYPE_HELP)[1]'],
	]
	TYPE_HELP = $RETRODEX_DESKTOP ? RetrodexControls::PC_TYPE_HELP : {
		'it' => ["Scrivi con la tastiera del telefono. A conferma, B annulla.", "Scrivi con la tastiera del telefono. A per confermare."],
		'en' => ["Type with the phone keyboard. A confirms, B cancels.", "Type with the phone keyboard. A to confirm."],
		'es' => ["Escribe con el teclado del tel\u00e9fono. A confirma, B cancela.", "Escribe con el teclado del tel\u00e9fono. A para confirmar."],
		'fr' => ["\u00c9cris avec le clavier du t\u00e9l\u00e9phone. A confirme, B annule.", "\u00c9cris avec le clavier du t\u00e9l\u00e9phone. A pour confirmer."],
	}

	# Texts that name PC keys (Italian, and the English of english.dat), in
	# the language the game shows them, rewritten as they are displayed:
	# keyboard Z is X on the phone (Input::A), keyboard X is B, keyboard A
	# is SELECT, F5 is L; running is now B held.
	KEY_TEXTS = [
		[/al tasto F5/, 'al tasto {L}'],
		[/with the F5-key/, 'with the {L} button'],
		[/premere il tasto Z(\s+)per correre/, 'tenere premuto il tasto {B}\1per correre'],
		[/hold Z-key to run/, 'hold the {B} button to run'],
		[/Se premi il tasto X(\s+)puoi/, 'Se premi il tasto {X}\1puoi'],
		[/basta premere Z!/, 'basta premere {X}!'],
		[/moved by pressing Z!/, 'moved by pressing {X}!'],
		[/il processo premendo X\./, 'il processo premendo {B}.'],
		[/press the X-key\./, 'press the {B} button.'],
		[/usa il tasto A come scorciatoia/, 'usa il tasto {SELECT} come scorciatoia'],
		[/click the A-key as a shortcut/, 'press the {SELECT} button as a shortcut'],
		[/Premi Z per il Retrodex/, 'Premi {X} per il Retrodex'],
		[/Press Z to open the Retrodex/, 'Press {X} to open the Retrodex'],
		[%r{the <b>R-key</b>}, 'the <b>{R} button</b>'],
	]

	def self.phone_keys(text)
		return text unless text.is_a?(String)
		out = text
		KEY_TEXTS.each { |re, to| out = out.gsub(re, RetrodexControls.keys(to)) if out =~ re }
		out
	rescue Exception
		text
	end

	MESSAGES = [
		["def Kernel.pbMessageDisplay(msgwindow,message,letterbyletter=true,commandProc=nil)\n  return if !msgwindow\n",
		 "def Kernel.pbMessageDisplay(msgwindow,message,letterbyletter=true,commandProc=nil)\n  return if !msgwindow\n  message=RetrodexXeno.phone_keys(message)\n"],
	]
	FULLBOX = [
		["  def self.executeText(string)\n", "  def self.executeText(string)\n    string = RetrodexXeno.phone_keys(string)\n"],
		["def Kernel.pbMessageDisplayFullbox(msgwindow,message,letterbyletter=true,commandProc=nil)\n\treturn if !msgwindow\n",
		 "def Kernel.pbMessageDisplayFullbox(msgwindow,message,letterbyletter=true,commandProc=nil)\n\treturn if !msgwindow\n\tmessage=RetrodexXeno.phone_keys(message)\n"],
	]
	POKEWES = [['_INTL("Press Z to open the Retrodex")', 'RetrodexXeno.phone_keys(_INTL("Press Z to open the Retrodex"))']]

	# In a single battle, when the player's Pokemon is already down as the foe
	# chooses (it came in and fell at once), the foe looks at the partner, and
	# there is none: a page of error at every turn, and the foe did nothing.
	NO_PARTNER = [['opponent=opponent.pbPartner if opponent && opponent.isFainted?',
		'opponent=opponent.pbPartner if opponent && opponent.isFainted? && opponent.pbPartner && opponent.pbPartner.pokemon'],
		['basedamage=(basedamage*100.0/opponent.hp)', 'basedamage=(basedamage*100.0/[opponent.hp,1].max)']]

	# Its own fix for mkxp (249_Comp) asks the engine for a method that this
	# mkxp-z does not have: battle intros start from the engine's capture.
	COMP_SNAP = [["    def self.snap_to_bitmap\n      return Graphics.mkxp_snap_to_bitmap\n    end\n", ""]]

	# The Ruby 1.8 fixes made on Scripts.rxdata for the other old games
	# (RetrodexRuby18), made here on the script files as the loader reads
	# them: 1.8 syntax, byte reads, and procs with
	# "return". Those procs matter most: the scripts are evaluated inside
	# the loader's method, so such a return does not raise, it leaves the
	# loader, which still runs the main loop, and the game closes (e.g. the
	# roaming check on a map change, 089_PField_RoamingPokemon).
	module ProcFix
		def read(*args, **kw)
			data = super
			args.empty? && kw.empty? ? RetrodexXeno.fix_procs(path, data) : data
		end
	end

	module ProcFixClass
		def read(p, *args, **kw)
			data = super
			args.empty? && kw.empty? ? RetrodexXeno.fix_procs(p.to_s, data) : data
		end
	end

	def self.fix_procs(path, text)
		return text unless text.is_a?(String) && path.to_s =~ %r{(\A|[/\\])Data[/\\]Scripts[/\\][^/\\]+\.rb\z}i
		name = File.basename(path.to_s)
		out = text
		if (r = RetrodexRuby18.fix_script(out, name))
			out = r[0]
			RetrodexSource.log("Xenoverse: #{name}: #{r[1]} Ruby 1.8 lines fixed#{r[2] ? ", syntax error still at line #{r[2]}" : ''}")
		end
		[[:fix_bytes, 'byte reads'], [:fix_procs, 'procs with return']].each do |fix, what|
			r = RetrodexRuby18.send(fix, out)
			next unless r
			if (err = RetrodexRuby18.error_at(r[0], name))
				RetrodexSource.log("Xenoverse: #{name}: #{what} not fixed (line #{err[0]})")
				next
			end
			out = r[0]
			RetrodexSource.log("Xenoverse: #{name}: #{r[1]} #{what} fixed")
		end
		out
	rescue Exception => e
		RetrodexSource.log("Xenoverse: proc fix skipped: #{e.class}: #{e.message}")
		text
	end

	# The controls screen of the pause menu (229_NewCommandScreen, pictures
	# Graphics/Pictures/NewCmd/page1 and page2): the PC keys drawn in the
	# pictures become the phone buttons, and the labels (drawn by the script)
	# say what each button does on the phone. Page 2 shows with the PokeWES.
	# [button, top of the label]; the button is drawn centred on the label.
	# The same, for the page of the keys (retrodex-keys-page).
	ROWS = {
		'it' => [
			[:dpad, "Muoviti e scorri gli elenchi"],
			['A', "Interagisci e conferma (anche i testi)"],
			['B', "Indietro. Tienilo premuto per correre"],
			['X', "Apri il menu (anche START). Pok\u00e9dex"],
			['Y', "Mappa: azioni. Box: azioni"],
			['L', "Usa lo strumento registrato"],
			['R', "Apri Funzione MN"],
			['SELECT', "Obiettivi. Borsa: ordina"],
		],
		'en' => [
			[:dpad, "Move and scroll through lists"],
			['A', "Interact and confirm (typed text too)"],
			['B', "Back. Hold it to run"],
			['X', "Open the menu (START too). Pok\u00e9dex"],
			['Y', "Map: actions. Box: actions"],
			['L', "Use the registered item"],
			['R', "Open MN Function"],
			['SELECT', "Achievements. Bag: sort"],
		],
		'es' => [
			[:dpad, "Mu\u00e9vete y recorre las listas"],
			['A', "Interact\u00faa y confirma (textos tambi\u00e9n)"],
			['B', "Atr\u00e1s. Mantenlo pulsado para correr"],
			['X', "Abre el men\u00fa (tambi\u00e9n START). Pok\u00e9dex"],
			['Y', "Mapa: acciones. Caja: acciones"],
			['L', "Usa el objeto registrado"],
			['R', "Abrir funci\u00f3n MO"],
			['SELECT', "Logros. Mochila: ordenar"],
		],
		'fr' => [
			[:dpad, "D\u00e9place-toi et parcours les listes"],
			['A', "Interagis et confirme (textes aussi)"],
			['B', "Retour. Maintiens-le pour courir"],
			['X', "Ouvre le menu (START aussi). Pok\u00e9dex"],
			['Y', "Carte : actions. Bo\u00eete : actions"],
			['L', "Utilise l'objet enregistr\u00e9"],
			['R', "Ouvrir fonction CS"],
			['SELECT', "Succ\u00e8s. Sac : trier"],
		],
	}

	CMD_ROWS = [
		[[:dpad, 40], ['A', 87], ['B', 134], ['B', 181], ['X', 228], ['L', 275]],
		[['R', 84], ['SELECT', 140], ['X', 194], ['Y', 245]],
	]
	CMD_TEXTS = {
		'it' => [["Muoviti / Scorri", "Interagisci / Conferma", "Annulla / Chiudi", "Tieni premuto per correre", "Menu (anche START)", "Usa lo strumento registrato"],
		         ["Apri Funzione MN", "Obiettivi / Borsa: ordina", "Pok\u00e9dex: dal menu", "Mappa / Box: azioni"]],
		'en' => [["Move / Navigate", "Interact / Confirm", "Cancel / Close", "Hold to run", "Menu (START too)", "Use the registered item"],
		         ["Open MN Function", "Achievements / Bag: sort", "Pok\u00e9dex: from the menu", "Map / Box: actions"]],
		'es' => [["Moverse / Desplazar", "Interactuar / Confirmar", "Cancelar / Cerrar", "Mantener para correr", "Men\u00fa (tambi\u00e9n START)", "Usar el objeto registrado"],
		         ["Abrir funci\u00f3n MO", "Logros / Mochila: ordenar", "Pok\u00e9dex: desde el men\u00fa", "Mapa / Caja: acciones"]],
		'fr' => [["Se d\u00e9placer / Parcourir", "Interagir / Valider", "Annuler / Fermer", "Maintenir pour courir", "Menu (START aussi)", "Utiliser l'objet enregistr\u00e9"],
		         ["Ouvrir fonction CS", "Succ\u00e8s / Sac : trier", "Pok\u00e9dex : depuis le menu", "Carte / Bo\u00eete : actions"]],
	}
	CMD_PAGES = [%r{(\A|[/\\])NewCmd[/\\]page1(\.png)?\z}i, %r{(\A|[/\\])NewCmd[/\\]page2(\.png)?\z}i]
	CMD_SCREEN = [
		["\t\ttextpos.push([_INTL(\"Move / Navigate\"),360,67,2,Color.new(248,248,248)])\n" \
		 "\t\ttextpos.push([_INTL(\"Interact / Confirm\"),360,122,2,Color.new(248,248,248)])\n" \
		 "\t\ttextpos.push([_INTL(\"Cancel / Close / Men\u00f9\"),360,174,2,Color.new(248,248,248)])\n" \
		 "\t\ttextpos.push([_INTL(\"Hold to Run\"),360,225,2,Color.new(248,248,248)])\n" \
		 "\t\ttextpos.push([_INTL(\"Registered Item\"),360,276,2,Color.new(248,248,248)])\n",
		 "\t\tRetrodexXeno.cmd_labels(0).each { |t, y| textpos.push([t,360,y,2,Color.new(248,248,248)]) }\n"],
		["\t\t\ttextpos.push([_INTL(\"Open MN Function\"),360,84,2,Color.new(248,248,248)])\n" \
		 "\t\t\ttextpos.push([_INTL(\"Open Achievement list\"),360,140,2,Color.new(248,248,248)])\n" \
		 "\t\t\ttextpos.push([_INTL(\"Open Pok\u00e9dex\"),360,194,2,Color.new(248,248,248)])\n" \
		 "\t\t\ttextpos.push([_INTL(\"Open Region Map\"),360,245,2,Color.new(248,248,248)])\n",
		 "\t\t\tRetrodexXeno.cmd_labels(1).each { |t, y| textpos.push([t,360,y,2,Color.new(248,248,248)]) }\n"],
	]
	# Colour of the page's translucent panel, used to clear the PC keys.
	CMD_PANEL = [238, 238, 238, 46]

	def self.cmd_labels(page)
		texts = RetrodexControls.pick(CMD_TEXTS)[page]
		texts = texts.map { |t| t.sub(RetrodexControls::PHONE_ONLY, '') } if RetrodexControls.keyboard?
		CMD_ROWS[page].each_with_index.map { |(_, y), i| [texts[i], y] }
	end

	def self.draw_cmd(b, page)
		return unless b.width == 512 && b.height == 384
		b.fill_rect(50, 30, 216, 294, Color.new(*CMD_PANEL))
		size = 34
		CMD_ROWS[page].each do |key, y|
			ky = y + 12 - size / 2
			case key
			when :dpad then RetrodexControls.dpad(b, 145 - size / 2, ky, size)
			when 'A', 'B', 'X', 'Y' then RetrodexControls.button(b, 145 - size / 2, ky, key, size)
			else RetrodexControls.pill(b, 145 - 45, ky, 90, size, key)
			end
		end
	end

	# Pictures of the game's pages with keys of a PC keyboard drawn in them:
	# picture => its size, then for each key the box to clear (x, y, w, h), the
	# column whose colours fill it (nil: nothing behind the key) and the phone
	# button that does the same job there.
	KEY_PICTURES = {
		'OptionsNew/lowerbar' => [512, 32, [104, 0, 32, 32, 103, 'SELECT'], [282, 0, 32, 32, 281, 'Y'], [475, 0, 32, 32, 474, 'B']],
		'BagNew/LowerBar' => [512, 32, [104, 0, 32, 32, 103, 'X'], [255, 0, 44, 32, 254, 'SELECT'], [467, 0, 32, 32, 466, 'B']],
		'StorageNew/lowerbar' => [512, 32, [104, 0, 32, 32, 103, 'SELECT'], [282, 0, 32, 32, 281, 'Y'], [476, 0, 32, 32, 475, 'B']],
		'StorageNew/ActionsBar' => [512, 36, [476, 4, 36, 28, 470, 'B']],
		'StorageNew/Topbar' => [276, 32, [34, 0, 22, 32, 33, 'L'], [220, 0, 22, 32, 219, 'R']],
		'SummaryNew/LowerBar' => [512, 31, [467, 0, 32, 31, 466, 'B']],
		'PartyNew/LowerBanner' => [512, 32, [336, 0, 29, 32, 335, 'A'], [468, 0, 29, 32, 467, 'B']],
		'PartyNew/ConfirmButton' => [32, 32, [0, 0, 32, 32, nil, 'X']],
		'DexNew/PokeDex_overlay' => [512, 384, [282, 344, 32, 32, 281, 'Y'], [476, 344, 32, 32, 475, 'B']],
		'DexNew/RetroDex_overlay' => [512, 384, [282, 344, 32, 32, 281, 'Y'], [476, 344, 32, 32, 475, 'B']],
		'DexNew/XenoDex_overlay' => [512, 384, [282, 344, 32, 32, 281, 'Y'], [476, 344, 32, 32, 475, 'B']],
		'DexNew/Info_lowerBar' => [512, 384, [104, 344, 32, 32, 103, 'X'], [476, 344, 32, 32, 475, 'B']],
		'DexNew/Xenodex_button' => [31, 31, [0, 0, 31, 31, nil, 'X']],
		'DexNew/Info_Shiny' => [31, 31, [0, 0, 31, 31, nil, 'Y']],
		'Movelearner/ui' => [512, 384, [479, 349, 32, 33, 478, 'B']],
		'MN/interface' => [512, 384, [480, 348, 23, 23, 479, 'B']],
		'NewMenu/MysteryGift' => [99, 43, [57, 7, 26, 30, 56, 'Y']],
		'EBS/Xenoverse/MEGA_NOTSELECTED' => [53, 29, [7, 5, 14, 19, 6, 'X']],
		'EBS/Xenoverse/MEGA_SELECTED' => [53, 29, [7, 5, 14, 19, 6, 'X']],
		'trcardbar' => [512, 28, [480, 3, 23, 23, 479, 'X']],
		'trcardbarx' => [512, 28, [480, 3, 23, 23, 479, 'B']],
	}

	def self.key_picture(name)
		%r{(\A|[/\\])#{name.split('/').map { |part| Regexp.escape(part) }.join('[/\\\\]')}(\.png)?\z}i
	end

	# A copy of the game with other pictures keeps them: the size must match.
	def self.draw_keys(b, width, height, keys)
		return if RetrodexControls.keyboard? || b.width != width || b.height != height
		font = b.font
		kept = [font.name, font.size, font.bold, font.color]
		keys.each do |x, y, w, h, from, button|
			b.clear unless from
			# Never filled with nothing (alpha 0): the engine then takes the picture
			# for empty and writes the labels without the bar behind them.
			(from ? h : 0).times do |row|
				c = b.get_pixel(from, y + row)
				b.fill_rect(x, y + row, w, 1, Color.new(c.red, c.green, c.blue, [c.alpha, 1].max))
			end
			mx, my = x + w / 2, y + h / 2
			case button
			when 'SELECT' then RetrodexControls.pill(b, x + 3, my - 11, 48, 22, button)
			when 'L', 'R' then RetrodexControls.pill(b, mx - 11, my - 11, 22, 22, button)
			else RetrodexControls.button(b, mx - 12, my - 12, button, 24)
			end
		end
		font.name, font.size, font.bold, font.color = kept
	end

	# Copies of the game as released (not the source repository) load their
	# scripts from Data/Scripts.xvd: Main's load_scripts reads it with
	# Marshal.load ([[id, title, zlib of the code in base64], ...]) and
	# evaluates each one, instead of reading Data/Scripts/*.rb. The same
	# fixes are made there, found by title ("Win32API" is 004_Win32API.rb).
	# Essentials (SpriteWindow) wraps Marshal.load with "alias oldload load"
	# after this module is prepended, so its oldload is this method again and
	# super would call the wrapper for ever (stack level too deep): called from
	# inside a load, go straight to the engine's Marshal.load.
	ENGINE_LOAD = Marshal.singleton_class.instance_method(:load)
	# On iPhone and iPad the next game starts in the same Ruby, and there the
	# engine reads the game's scripts with Marshal.load before this file runs
	# (so before retrodex-reload). This module is still in front of
	# Marshal.load, and the engine keeps Ruby's own load under a second name by
	# taking the first "load" it finds: this one. The two called each other for
	# ever and the app closed one second after the game was opened again
	# (Nello's iPad, 26/12). After its game, go to Ruby's own load.
	RUBY_LOAD = %i[_mkxp_load_alias load].find { |n| Marshal.singleton_class.method_defined?(n) }
	                                     .then { |n| Marshal.singleton_class.instance_method(n) }

	module XvdLoad
		def load(src, *args, **kw)
			if Thread.current[:retrodex_marshal_load] && !(defined?(::RetrodexXeno::XvdLoad) && ::RetrodexXeno::XvdLoad.equal?(XvdLoad))
				return RUBY_LOAD.bind_call(self, src, *args, **kw)
			end
			return ENGINE_LOAD.bind_call(self, src, *args, **kw) if Thread.current[:retrodex_marshal_load]
			begin
				Thread.current[:retrodex_marshal_load] = true
				data = super
			ensure
				Thread.current[:retrodex_marshal_load] = nil
			end
			if defined?(::RetrodexXeno) && src.respond_to?(:path) && src.path.to_s =~ /(\A|[\/\\])Scripts\.xvd\z/i
				RetrodexXeno.fix_xvd(data)
			end
			data
		end
	end

	# Title or file name without its number, extension and accents (the
	# PokeWES title is stored with its accent encoded twice).
	def self.script_key(name)
		name.to_s.b.sub(/\A\d+_/n, '').sub(/\.rb\z/ni, '').gsub(/[^\x00-\x7f]/n, '').downcase
	end

	def self.fix_xvd(data)
		return data unless data.is_a?(Array)
		require 'zlib' unless defined?(Zlib)
		names = {}
		RetrodexSource.files.each_key { |k| names[script_key(k)] ||= k }
		fixed = 0
		data.each do |e|
			next unless e.is_a?(Array) && e[1].is_a?(String) && e[2].is_a?(String)
			begin
				code = Zlib::Inflate.inflate(e[2]).unpack1('m').force_encoding(Encoding::UTF_8)
				file = names[script_key(e[1])] || "#{script_key(e[1]).tr('/\\', '__')}.rb"
				path = "Data/Scripts/#{file}"
				out = fix_procs(path, RetrodexSource.patched(path, code))
				next if out.equal?(code) || out == code
				e[2] = Zlib::Deflate.deflate([out.b].pack('m'))
				fixed += 1
			rescue Exception => ex
				RetrodexSource.log("Xenoverse: script #{e[1].inspect} left as it is: #{ex.class}: #{ex.message}")
			end
		end
		RetrodexSource.log("Xenoverse: Scripts.xvd, #{fixed} of #{data.length} scripts changed")
		data
	rescue Exception => ex
		RetrodexSource.log("Xenoverse: Scripts.xvd not changed: #{ex.class}: #{ex.message}")
		data
	end

	# load_scripts evaluates the decoded code as raw bytes, so its texts with
	# accents would be bytes too and clash with the UTF-8 texts of the game
	# (Encoding::CompatibilityError). The scripts read from Data/Scripts/*.rb
	# are UTF-8: evaluate these as UTF-8 too, when they are valid UTF-8.
	XVD_MAIN = [["    script = script.unpack(\"m\").first\n", "    script = RetrodexXeno.xvd_text(script.unpack(\"m\").first)\n"]]

	def self.xvd_text(code)
		return code unless code.is_a?(String)
		utf8 = code.dup.force_encoding(Encoding::UTF_8)
		utf8.valid_encoding? ? utf8 : code
	end

	# Bug of the game itself: the new bag (226_NewBag) makes PokemonBagScreen
	# always use its own NewBagScreen, also for the PC's Item Storage
	# (WithdrawItemScene/TossItemScene). NewBagScreen#pbStartScene expects
	# the Bag (@bag.pockets), so Withdraw and Toss with items in the storage
	# stop the game ("undefined method `pockets' for PCItemStorage").
	# Keep the storage scenes (165_Bag): they have the same methods.
	# Ruby 1.8 left a frozen String alone when gsub! changed nothing; Ruby 3
	# raises. pbPostData/pbPostToString (005_Sockets) escape each key with
	# key.to_s.gsub!, and String keys of a Hash are frozen: the online lobby
	# of the Pokemon Centers stopped the game (FrozenError "UID", map 656).
	POST_DATA = [["      keyString   = key.to_s\n      valueString = value.to_s\n",
	              "      keyString   = key.to_s.dup\n      valueString = value.to_s.dup\n"]]
	POST_STRING = [["    keyString   = key.to_s\n    valueString = value.to_s\n",
	                "    keyString   = key.to_s.dup\n    valueString = value.to_s.dup\n"]]

	# PBS/credits.txt has one Windows-1252 letter (the accented e of "Pokemon
	# Essentials"). Ruby 1.8 split any bytes; Ruby 3 raises ArgumentError, and the
	# game stopped where the final credits begin. Same line twice: the first one
	# (exportCredits) is only for the game's authors.
	CREDITS = [["File.open(\"PBS/credits.txt\").read.split", "RetrodexXeno.credits_text(File.open(\"PBS/credits.txt\").read).split"]] * 2

	def self.credits_text(text)
		RetrodexScriptNames.fix_encoding(text) || text
	end

	# The game's sockets are Winsock calls through Win32API, which do not exist
	# on the phone: every online request (lobby, gifts, special skins) failed
	# inside pbHttpRequest (connect on nil after a failed host lookup) and
	# the error stopped the game. A failed request now answers "" as when the
	# server gives nothing, which the game handles (no online here).
	# The lobby (pbOnlineLobby) has its own message for a server it cannot
	# reach (Errno::ECONNREFUSED: "You cannot access the Dimensional Corridor
	# now"); the failed host lookup gave connect(nil) and a NoMethodError, so
	# the player saw the error window first. Connecting without an address
	# now is a refused connection.
	HTTP_REQUEST = <<~'RUBY'
		class Socket
			unless method_defined?(:retrodex_connect)
				alias retrodex_connect connect
				def connect(sockaddr, *args)
					raise Errno::ECONNREFUSED, 'no network for the game here' if sockaddr.nil?
					retrodex_connect(sockaddr, *args)
				end
			end
		end if defined?(Socket) && Socket.method_defined?(:connect) && !Socket.method_defined?(:retrodex_connect)
		unless defined?(retrodex_http_request)
			alias retrodex_http_request pbHttpRequest
			def pbHttpRequest(*args, **more)
				retrodex_http_request(*args, **more)
			rescue StandardError => e
				System.puts("[Retrodex] Xenoverse: online request failed (#{e.class}: #{e.message})") rescue nil
				""
			end
		end
	RUBY

	# The S key of a PC keyboard (Input::Y) has no phone button here (Y is
	# the D key: the region map). It opens the actions of a Pokemon in the
	# Box, the Mystery Gift in the menu, the shiny/forms view of the dex and
	# saves the options. In those screens the phone Y does it too (D is not
	# used there).
	Y_SCREENS = {
		'227_NewStorage.rb' => ['if Input.trigger?(Input::Y) && (@selIndex', 'Box: Y opens the Pokemon actions'],
		'195_NewMenu_Scene.rb' => ['elsif Input.trigger?(Input::Y) && !(pbInSafari?', 'menu: Y opens the Mystery Gift'],
		'217_DEX_MAIN.rb' => ['if (Input.trigger?(Input::Y))', 'dex: Y as the S key'],
		'219_DEX_INFO.rb' => ['if Input.trigger?(Input::Y) && $Trainer.shinyseen', 'dex: Y shows the shiny form'],
		'228_NewOptions.rb' => ['if Input.trigger?(Input::Y) #save changes', 'options: Y saves'],
	}

	def self.y_button?
		Input.trigger?(Input::Y) || Input.trigger?(Input::Z)
	end

	NEW_BAG = [["\t\tif scene.is_a?(NewBagScreen)\n", "\t\tif scene.is_a?(NewBagScreen) || (defined?(ItemStorageScene) && scene.is_a?(ItemStorageScene))\n"]]
	# Newer copies (1.5.x) sort the Bag pocket A-Z on Alt, a key the phone
	# does not have: SELECT (Input::X, unused in the Bag) sorts too.
	BAG_SORT = [["if Input.trigger?(Input::ALT) && @curPocket.length>1 && !@switching",
	             "if (Input.trigger?(Input::ALT) || Input.trigger?(Input::X)) && @curPocket.length>1 && !@switching"]]

	def self.game?
		RetrodexControls.game_title =~ /\AXenoverse/i ? true : false
	end

	def self.run
		return unless game?
		RetrodexSource.install_file_hooks
		File.prepend(ProcFix)
		File.singleton_class.prepend(ProcFixClass)
		Marshal.singleton_class.prepend(XvdLoad)
		RetrodexSource.patch_script('Main', 'Xenoverse: Scripts.xvd as UTF-8', XVD_MAIN) if $RGSS_SCRIPTS.is_a?(Array) && File.exist?('Data/Scripts.xvd')
		RetrodexSource.patch_file('004_Win32API.rb', 'Xenoverse: Win32API for Ruby 3', WIN32API)
		RetrodexSource.patch_file('700_OnlineBattles.rb', 'Xenoverse: online battles script for Ruby 3', ONLINE)
		RetrodexSource.patch_file('145_PSystem_System.rb', 'Xenoverse: screen captures by the engine', NO_SNAP)
		RetrodexSource.patch_file('048_Scene_Map.rb', 'Xenoverse: X/START menu, L registered item', SCENE_MAP)
		RetrodexSource.patch_file('021_Walk_Run.rb', 'Xenoverse: hold B to run', RUN)
		RetrodexSource.patch_file('027_Tilemap_XP.rb', 'Xenoverse: map ground drawn a row at a time', RetrodexMapLayer::CHANGES)
		RetrodexSource.patch_file('022_Sprite_Character.rb', 'Xenoverse: pictures in bushes loaded once', BUSH)
		RetrodexSource.patch_file('046_TextEntry.rb', 'Xenoverse: A confirms typed text', TEXT_ENTRY)
		RetrodexSource.patch_file('225_NewNameEntry.rb', 'Xenoverse: typing help', TEXT_HELP)
		RetrodexSource.patch_file('226_NewBag.rb', 'Xenoverse: PC item storage Withdraw/Toss', NEW_BAG)
		RetrodexSource.patch_file('226_NewBag.rb', 'Xenoverse: SELECT sorts the Bag', BAG_SORT)
		RetrodexSource.patch_file('005_Sockets.rb', 'Xenoverse: online requests with frozen keys', POST_DATA)
		RetrodexSource.patch_file('005_Sockets.rb', 'Xenoverse: online requests with frozen keys (string)', POST_STRING)
		RetrodexSource.patch_file('005_Sockets.rb', 'Xenoverse: online requests fail without closing the game', [], HTTP_REQUEST)
		Y_SCREENS.each do |file, (code, what)|
			RetrodexSource.patch_file(file, "Xenoverse: #{what}", [[code, code.sub('Input.trigger?(Input::Y)', 'RetrodexXeno.y_button?')]])
		end
		RetrodexSource.patch_file('072_PokeBattle_AI.rb', 'Xenoverse: a foe that chooses with no one in front', NO_PARTNER)
		RetrodexSource.patch_file('237_Credits2.0.rb', 'Xenoverse: final credits', CREDITS)
		RetrodexSource.patch_file('249_Comp.rb', 'Xenoverse: engine screen captures', COMP_SNAP)
		RetrodexSource.patch_file('249_Comp.rb', 'Xenoverse: ground of the large maps drawn a row at a time', RetrodexMapLayer::WRAPPED)
		RetrodexSource.patch_file('045_Messages.rb', 'Xenoverse: phone keys in messages', MESSAGES)
		RetrodexSource.patch_file('191_Advanced_Fullbox.rb', 'Xenoverse: phone keys in dialogues', FULLBOX)
		RetrodexSource.patch_file('229_NewCommandScreen.rb', 'Xenoverse: phone controls screen', CMD_SCREEN)
		CMD_PAGES.each_with_index do |re, page|
			RetrodexControls.modify_picture(re) { |b| draw_cmd(b, page) }
		end
		KEY_PICTURES.each do |name, (width, height, *keys)|
			RetrodexControls.modify_picture(key_picture(name)) { |b| draw_keys(b, width, height, keys) }
		end
		# The file name has an accent: register it in both encodings, as the
		# loader may hand the path over as UTF-8 or as raw bytes.
		wes = "198_Pok\u00e9WES.rb"
		RetrodexSource.patch_file(wes, 'Xenoverse: phone keys in the PokeWES', POKEWES)
		RetrodexSource.patch_file(wes.b, 'Xenoverse: phone keys in the PokeWES', POKEWES)
	rescue Exception => e
		RetrodexSource.log("Xenoverse fixes not set: #{e.class}: #{e.message}")
	end
end
# <<< retrodex-xeno

# >>> retrodex-pokez
# Pokemon Z (old Essentials for RPG Maker XP, scripts in Data/Scripts.rxdata,
# already ported by its authors to mkxp-z's Input). Phone buttons like the
# other games: X/START open the menu (was B), B runs when held (was C), Y
# changes the game speed (was L / Alt), R uses the registered items (was F5)
# and does the game's Y jobs (Travel in the menu, sorting the Bag, quick Poke
# Ball in battle), L does its Z jobs (Compass in the menu, Bag search),
# SELECT heals with the Poke Vial in the menu as before. The PC pictures and
# texts that name keys show the phone buttons. Game files untouched.
module RetrodexPokeZ
	ROWS = {
		'it' => [
			[:dpad, 'Muoviti e scorri gli elenchi'],
			['A', 'Interagisci e conferma (anche i testi)'],
			['B', 'Indietro. Tienilo premuto per correre'],
			['X', 'Apri il menu (anche START). In lotta: Megaevoluzione'],
			['Y', "Velocit\u00e0 del gioco (1x, 2x, 3x)"],
			['L', 'Nel menu: Bussola. Nella Borsa: cerca'],
			['R', 'Oggetti registrati. Nel menu: Viaggio. Borsa: ordina'],
			['SELECT', "Nel menu: cura con la Pok\u00e9 Fiala"],
		],
		'en' => [
			[:dpad, 'Move and scroll through lists'],
			['A', 'Interact and confirm (typed text too)'],
			['B', 'Back. Hold it to run'],
			['X', 'Open the menu (START too). In battle: Mega Evolution'],
			['Y', 'Game speed (1x, 2x, 3x)'],
			['L', 'In the menu: Compass. In the Bag: search'],
			['R', 'Registered items. Menu: Travel. Bag: sort'],
			['SELECT', "In the menu: heal with the Pok\u00e9 Vial"],
		],
		'es' => [
			[:dpad, "Mu\u00e9vete y recorre las listas"],
			['A', "Interact\u00faa y confirma (textos tambi\u00e9n)"],
			['B', "Atr\u00e1s. Mantenlo pulsado para correr"],
			['X', "Abre el men\u00fa (tambi\u00e9n START). En combate: Megaevoluci\u00f3n"],
			['Y', 'Velocidad del juego (1x, 2x, 3x)'],
			['L', "En el men\u00fa: Br\u00fajula. En la Mochila: buscar"],
			['R', "Objetos registrados. Men\u00fa: Viajar. Mochila: ordenar"],
			['SELECT', "En el men\u00fa: curar con el Pok\u00e9 Vial"],
		],
		'fr' => [
			[:dpad, "D\u00e9place-toi et parcours les listes"],
			['A', 'Interagis et confirme (textes aussi)'],
			['B', 'Retour. Maintiens-le pour courir'],
			['X', "Ouvre le menu (START aussi). En combat : M\u00e9ga-\u00e9volution"],
			['Y', 'Vitesse du jeu (1x, 2x, 3x)'],
			['L', "Dans le menu : Boussole. Dans le Sac : chercher"],
			['R', "Objets enregistr\u00e9s. Menu : Voyage. Sac : trier"],
			['SELECT', "Dans le menu : soigner avec la Pok\u00e9 Fiole"],
		],
	}
	# Said after the controls page of the Controls item (it named F1).
	AFTER_PAGE = {
		'it' => 'Puoi rivedere i comandi quando vuoi usando questo strumento.',
		'en' => 'You can see the controls again anytime with this item.',
		'es' => 'Puedes volver a ver los controles cuando quieras con este objeto.',
		'fr' => "Tu peux revoir les commandes quand tu veux avec cet objet.",
	}
	HELP_PICTURE = %r{(\A|[/\\])Graphics[/\\]Pictures[/\\]helpbg(\.png)?\z}i
	TITLE_PICTURE = %r{(\A|[/\\])Graphics[/\\]Titles[/\\]pokestart(\.png)?\z}i
	NAMING_PICTURE = %r{(\A|[/\\])Graphics[/\\]Pictures[/\\]namingControls(\.png)?\z}i
	# Battle: the quick Poke Ball box beside the commands names the S key
	# (Input::Y, R on the phone) in its corner.
	BALL_PICTURE = %r{(\A|[/\\])Graphics[/\\]Pictures[/\\]shortBall(\.png)?\z}i
	# Bag: the two plates over the picture of the bag name the S key (sort,
	# Input::Y) and the D key (search, Input::Z). The word stays the game's.
	BAG_PICTURE = %r{(\A|[/\\])Graphics[/\\]Pictures[/\\]bag[1-8]f?(\.png)?\z}i
	BAG_KEYS = [[4, 'R'], [34, 'L']]
	# Letter grid: the labels over the tabs and the DELETE and END buttons
	# named keyboard keys (F5, X, Z): they become the phone buttons.
	NAMING_LABELS = [
		[28, 4, 196, 14, [80, 176, 200], 'R'],
		[294, 4, 80, 14, [208, 136, 192], 'B'],
		[376, 4, 80, 14, [184, 144, 224], 'X'],
	]
	LABEL_INK = [240, 240, 224]
	# The brown key with a "C": the next page of the Pokedex's data, and the
	# Abilities in the third page of a Pokemon. Where its letter is.
	KEY_PICTURES = {
		'advancedPokedex' => [439, 304],
		'summary3' => [188, 290],
	}
	KEY_PAPER = [232, 217, 178]
	KEY_INK = [70, 54, 12]
	# Pokedex: the discs with X and F5, and the words of the two page keys.
	DEX_INK = [195, 130, 105]
	# The game's pictures have letters of doubled dots: so do these.
	LETTERS = {
		'key' => %w[.####. ##..## ##..## ##..## ###### ##..## ##..## ##..##],
		'B' => %w[####. ##.## ##.## ####. ##.## ##.## ####.],
		'R' => %w[####. ##.## ##.## ####. ##.## ##.## ##.##],
		'X' => %w[##.## ##.## .###. ..#.. .###. ##.## ##.##],
		'L' => %w[##... ##... ##... ##... ##... ##... #####],
	}

	SCENE_MAP = [
		# Pause menu on X/START (Input::A) instead of B.
		["    if Input.trigger?(Input::B)\n      unless pbMapInterpreterRunning? or $game_system.menu_disabled or $game_player.moving?\n        $game_temp.menu_calling = true",
		 "    if Input.trigger?(Input::A)\n      unless pbMapInterpreterRunning? or $game_system.menu_disabled or $game_player.moving?\n        $game_temp.menu_calling = true"],
		# Run Key option on "Toggle" (run style 1): B, not Z, switches running on
		# and off.
		["    if Input.trigger?(Input::A)\n      if !pbMapInterpreterRunning? && $PokemonGlobal && $PokemonSystem && $PokemonSystem.runstyle==1",
		 "    if Input.trigger?(Input::B)\n      if !pbMapInterpreterRunning? && $PokemonGlobal && $PokemonSystem && $PokemonSystem.runstyle==1"],
	]
	WALK_RUN = [
		["input=($PokemonSystem.runstyle==1) ? ($PokemonGlobal && $PokemonGlobal.runtoggle) : Input.press?(Input::C)",
		 "input=($PokemonSystem.runstyle==1) ? ($PokemonGlobal && $PokemonGlobal.runtoggle) : Input.press?(Input::B)"],
	]
	# Pokedex: the search was on F5, so on R, which also turns the page of the
	# list. X opens it, and F5 on a keyboard.
	DEX = [["         elsif Input.trigger?(Input::F5)\n           pbPlayDecisionSE()\n           pbDexSearch\n",
		"         elsif Input.trigger?(Input::A) || RetrodexPokeZ.search_key?\n           pbPlayDecisionSE()\n           pbDexSearch\n"]]
	# What the Run Key option says of it: "pressing the Z key", "con il tasto Z".
	OPTIONS = [[/the Z key(?=\.")|(?<=tecla |tasto )Z(?=\.")/, '#{RetrodexControls.label(\'B\')}']]
	TURBO = [
		["if $CanToggle && trigger?(Input::L) || trigger?(Input::ALT)",
		 "if $CanToggle && RetrodexPokeZ.speed_key? || trigger?(Input::ALT)"],
	]
	MENU = [
		# X/START close the menu they opened, like B.
		["break if Input.trigger?(Input::B) || @done",
		 "break if Input.trigger?(Input::B) || Input.trigger?(Input::A) || @done"],
		# Only the key: the word after it is in the language of the scripts
		# (the game is made in Spanish and English, translations change it).
		['["[A] ', '["[#{RetrodexControls.label(\'SELECT\')}] '],
		['["[S] ', '["[#{RetrodexControls.label(\'R\')}] '],
		['["[D] ', '["[#{RetrodexControls.label(\'L\')}] '],
		[/\["F1: [^"\n]*",/, '["",'],
	]
	# Vsync option: on PC it rewrote mkxp.json and restarted Game.exe. On the
	# phone the engine paces frames itself and there is no Game.exe: the
	# game just closed. The option now only keeps the choice.
	VSYNC = "def update_vsync(vsync_value)\nend\n"
	CONTROLS_ITEM = [
		[/Kernel\.pbMessage\("[^"\n]*\bF1\b[^"\n]*"\)/,
		 'Kernel.pbMessage(RetrodexControls.pick(RetrodexPokeZ::AFTER_PAGE))'],
	]
	# Dialogue texts that name PC keys (the Mega Evolution tip names Z).
	TEXTS = [
		[/press Z \(or the key you have assigned to the Z key\)/, 'press {X}'],
		[/pulsa Z \(o la tecla que\s+tengas asignada a la tecla Z\)/, 'pulsa {X}'],
		[/premi Z \(o il tasto che\s+hai assegnato al tasto Z\)/, 'premi {X}'],
	]

	def self.game?
		RetrodexControls.game_title =~ /\APok[e\u00e9]mon Z\z/i ? true : false
	end

	# The engine's own trigger?, before Buttons below: phone Y is Input::Z.
	RAW_TRIGGER = Input.method(:trigger?)

	def self.speed_key?
		RAW_TRIGGER.call(Input::Z)
	end

	def self.search_key?
		RAW_TRIGGER.call(Input::F5)
	end

	# What the game asks for -> phone button: its Z jobs on L, its Y jobs on
	# R, F5 (registered items, skipping scenes) on R too.
	module Buttons
		%i[trigger? press? repeat? release?].each do |m|
			define_method(m) do |b, *rest|
				if b == Input::Z
					super(Input::L, *rest)
				elsif b == Input::Y
					super(Input::R, *rest)
				elsif defined?(Input::F5) && b == Input::F5
					super(b, *rest) || super(Input::R, *rest)
				else
					super(b, *rest)
				end
			end
		end
	end

	module Texts
		def pbMessageDisplay(msgwindow, message, *rest, **more, &block)
			RetrodexPokeZ::TEXTS.each { |re, to| message = message.gsub(re, RetrodexControls.keys(to)) if message.is_a?(String) && message =~ re }
			super(msgwindow, message, *rest, **more, &block)
		end
	end

	# Paints over the "S" in the bottom right corner and writes "R".
	def self.draw_ball_key(b)
		w = 14
		h = 19
		x = b.width - w
		y = b.height - h
		b.fill_rect(x, y, w, h, b.get_pixel(x - 2, y + h / 2))
		b.font.bold = true rescue nil
		b.font.size = 18
		oy = RetrodexControls.ink_offset(b, h)
		[[-1, 0], [1, 0], [0, -1], [0, 1]].each do |dx, dy|
			b.font.color = Color.new(40, 40, 48)
			b.draw_text(x + dx, y + oy + dy, w, h, RetrodexControls.label('R'), 1)
		end
		b.font.color = Color.new(248, 248, 248)
		b.draw_text(x, y + oy, w, h, RetrodexControls.label('R'), 1)
	end

	# Each plate, 24 pixels high inside its border: the key and its colon go
	# under the plate's own colours, row by row, and the right key is written.
	def self.draw_bag_keys(b)
		return unless b.width == 128 && b.height == 128
		b.font.bold = true rescue nil
		b.font.size = 20
		oy = RetrodexControls.ink_offset(b, 24)
		BAG_KEYS.each do |y, key|
			24.times { |row| b.fill_rect(5, y + row, 23, 1, b.get_pixel(4, y + row)) }
			text = "#{RetrodexControls.label(key)}:"
			b.font.color = Color.new(72, 80, 88)
			b.draw_text(7, y + oy + 1, 22, 24, text)
			b.font.color = Color.new(248, 248, 248)
			b.draw_text(6, y + oy, 22, 24, text)
		end
	end

	def self.write(b, x, y, letter, ink)
		ink = Color.new(*ink)
		LETTERS[letter].each_with_index do |row, j|
			row.each_char.with_index { |dot, i| b.fill_rect(x + i * 2, y + j * 2, 2, 2, ink) if dot == '#' }
		end
	end

	# Only where the key is: another version's picture may have none.
	def self.draw_key(b, x, y)
		return if b.width != 512 || RetrodexControls.keyboard?
		paper = b.get_pixel(x - 1, y + 6)
		return unless [paper.red, paper.green, paper.blue].map(&:to_i) == KEY_PAPER
		b.fill_rect(x, y, 12, 16, paper)
		write(b, x, y, 'key', KEY_INK)
	end

	# The disc of "X EXIT": its letter goes under the disc's own colour.
	def self.draw_dex_disc(b, x, y, button)
		disc = b.get_pixel(x + 9, y + 1)
		b.fill_rect(x + 2, y + 2, 14, 14, disc)
		b.fill_rect(x, y + 5, 18, 8, disc)
		b.blt(x, y + 13, b, Rect.new(x - 3, y + 13, 2, 4)) # the F of F5 comes out of it
		write(b, x + 4, y + 2, button, DEX_INK)
	end

	# On a keyboard the picture is right: X, F5 and the page keys work there.
	def self.draw_dex(b)
		return if b.width != 512 || RetrodexControls.keyboard?
		draw_dex_disc(b, 35, 351, 'B')
		draw_dex_disc(b, 151, 351, 'X')
		[[270, 'L'], [386, 'R']].each do |x, button|
			(x...x + 66).each do |i|
				b.blt(i, 351, b, Rect.new(x - 2, 351, 1, 18))
				b.blt(i, 369, b, Rect.new(x - 2, 367, 1, 2))
			end
			write(b, x + 28, 353, button, DEX_INK)
		end
	end

	def self.draw_mega(b)
		return if b.width != 96 || RetrodexControls.label('X') == 'Z'
		RetrodexAfricanvs::PICTURES['Pictures/battleMegaEvo'].call(b)
	end

	def self.draw_title(b)
		b.clear
		b.font.bold = true rescue nil
		b.font.size = b.height
		text = RetrodexControls.press
		y = RetrodexControls.ink_offset(b, b.height)
		[[-1, 0], [1, 0], [0, -1], [0, 1], [1, 1]].each do |dx, dy|
			b.font.color = Color.new(40, 40, 48)
			b.draw_text(dx, y + dy, b.width, b.height, text, 1)
		end
		b.font.color = Color.new(248, 248, 248)
		b.draw_text(0, y, b.width, b.height, text, 1)
	end

	def self.draw_naming(b)
		return unless b.width == 480 && b.height == 206
		NAMING_LABELS.each do |x, y, w, h, bar, label|
			b.fill_rect(x, y, w, h, Color.new(*bar))
			b.font.bold = true rescue nil
			b.font.size = 14
			b.font.color = Color.new(*LABEL_INK)
			b.draw_text(x, y + RetrodexControls.ink_offset(b, h), w, h, RetrodexControls.label(label), 1)
		end
	end

	def self.run
		return unless game?
		Input.singleton_class.prepend(Buttons)
		Kernel.singleton_class.prepend(Texts)
		RetrodexSource.patch_script('Scene_Map', 'Pokemon Z: X/START menu', SCENE_MAP)
		RetrodexSource.patch_script('Walk_Run', 'Pokemon Z: hold B to run', WALK_RUN)
		RetrodexSource.patch_script('TurboNuevo', 'Pokemon Z: Y game speed', TURBO)
		RetrodexSource.patch_script('Menu Mejorado', 'Pokemon Z: menu shortcuts on phone buttons', MENU)
		RetrodexSource.patch_script('FotoRemington', 'Pokemon Z: Controls item text', CONTROLS_ITEM)
		RetrodexSource.patch_script('PScreen_Pokedex', 'Pokemon Z: X searches the Pokedex', DEX)
		RetrodexSource.patch_script('PScreen_Options', 'Pokemon Z: Run Key option on B', OPTIONS)
		RetrodexSource.patch_script('Vsync', 'Pokemon Z: Vsync option without restart', nil, replace: VSYNC)
		RetrodexControls.replace_picture(HELP_PICTURE, 512, 384) do |b|
			RetrodexControls.draw_page(b, RetrodexControls.pick(ROWS), :continue)
		end
		RetrodexControls.modify_picture(TITLE_PICTURE) { |b| draw_title(b) }
		RetrodexControls.modify_picture(NAMING_PICTURE) { |b| draw_naming(b) }
		RetrodexControls.modify_picture(BALL_PICTURE) { |b| draw_ball_key(b) }
		RetrodexControls.modify_picture(BAG_PICTURE) { |b| draw_bag_keys(b) }
		picture = RetrodexAfricanvs.method(:picture)
		KEY_PICTURES.each { |name, (x, y)| RetrodexControls.modify_picture(picture.call("Pictures/#{name}")) { |b| draw_key(b, x, y) } }
		RetrodexControls.modify_picture(picture.call('Pictures/pokedexbg')) { |b| draw_dex(b) }
		RetrodexControls.modify_picture(picture.call('Pictures/pokedexSearchbg')) { |b| draw_dex_disc(b, 398, 7, 'B') if b.width == 512 && !RetrodexControls.keyboard? }
		RetrodexControls.modify_picture(picture.call('Pictures/bagReg')) { |b| RetrodexGSVitro.draw_mark(b, 'R') unless RetrodexControls.keyboard? }
		RetrodexControls.modify_picture(picture.call('Pictures/battleMegaEvo')) { |b| draw_mega(b) }
		RetrodexControls.modify_picture(picture.call('Pictures/Voltorb Flip/boardbg')) { |b| RetrodexUranium::PICTURES['Voltorb Flip/boardbg'].call(b) }
		RetrodexSource.log('Pokemon Z: phone buttons ready, Y = game speed')
	rescue Exception => e
		RetrodexSource.log("Pokemon Z controls not set: #{e.class}: #{e.message}")
	end
end
# <<< retrodex-pokez

# >>> retrodex-desolation
# Pokemon Desolation (Reborn's engine, its own scripts in Scripts/*.rb): the
# same phone buttons as Reborn. Its keys on PC: Z (Input::A) run, D
# (Input::Z) quick save, S (Input::Y) registered items and tile puzzles, A
# (Input::X) Mega Evolution and sorting, Ctrl battle info, Alt turbo.
module RetrodexDesolation
	ROWS = {
		'it' => [
			[:dpad, 'Muoviti e scorri gli elenchi'],
			['A', 'Interagisci e conferma (anche i testi)'],
			['B', 'Indietro. Tienilo premuto per correre'],
			['X', 'Apri il menu (anche START)'],
			['Y', 'Turbo: accelera il gioco'],
			['L', 'Salvataggio rapido. In lotta: statistiche modificate'],
			['R', 'Oggetti registrati. Ruota le tessere. Borsa: sposta'],
			['SELECT', 'Megaevoluzione e mosse Z. Scendi da Tauros. Borsa: ordina'],
		],
		'en' => [
			[:dpad, 'Move and scroll through lists'],
			['A', 'Interact and confirm (typed text too)'],
			['B', 'Back. Hold it to run'],
			['X', 'Open the menu (START too)'],
			['Y', 'Turbo: speed up the game'],
			['L', 'Quick save. In battle: stat changes'],
			['R', 'Registered items. Rotate tiles. Bag: move'],
			['SELECT', 'Mega Evolution and Z-Moves. Get off Tauros. Bag: sort'],
		],
		'es' => [
			[:dpad, "Mu\u00e9vete y recorre las listas"],
			['A', "Interact\u00faa y confirma (textos tambi\u00e9n)"],
			['B', "Atr\u00e1s. Mantenlo pulsado para correr"],
			['X', "Abre el men\u00fa (tambi\u00e9n START)"],
			['Y', 'Turbo: acelera el juego'],
			['L', "Guardado r\u00e1pido. En combate: cambios de estad\u00edsticas"],
			['R', 'Objetos registrados. Girar piezas. Mochila: mover'],
			['SELECT', "Megaevoluci\u00f3n y movimientos Z. Bajar de Tauros. Mochila: ordenar"],
		],
		'fr' => [
			[:dpad, "D\u00e9place-toi et parcours les listes"],
			['A', 'Interagis et confirme (textes aussi)'],
			['B', 'Retour. Maintiens-le pour courir'],
			['X', 'Ouvre le menu (START aussi)'],
			['Y', "Turbo : acc\u00e9l\u00e8re le jeu"],
			['L', "Sauvegarde rapide. En combat : stats modifi\u00e9es"],
			['R', "Objets enregistr\u00e9s. Tourner les pi\u00e8ces. Sac : d\u00e9placer"],
			['SELECT', "M\u00e9ga-\u00e9volution et capacit\u00e9s Z. Descendre de Tauros. Sac : trier"],
		],
	}
	# The opening shows this keyboard list ("Do you need to know the controls?").
	HELP_PICTURE = %r{(\A|[/\\])Graphics[/\\]Pictures[/\\]helpbg2(\.png)?\z}i

	WALK_RUN = [
		# Hold B to run, like in Reborn and the other games (was Z / Shift,
		# with running on by default).
		["    autorunning = $Settings.autorunning == 0 ? true : false\n",
		 "    autorunning = false\n"],
		["    if (autorunning != Input.press?(Input::A))", "    if (autorunning != Input.press?(Input::B))"],
	]
	SCENE_MAP = [
		# Pause menu on X/START (Input::A) instead of B.
		["    # Pause Menu\n    if Input.trigger?(Input::B)\n",
		 "    # Pause Menu\n    if Input.trigger?(Input::A)\n"],
	]
	TURBO = [
		# Phone Y is the turbo (was Alt or M on a PC keyboard).
		["    if triggerex?(:LALT) || (triggerex?(:M) && Input.text_input != true) || triggerex?(:RALT)\n",
		 "    if RetrodexDesolation.turbo_key? || triggerex?(:LALT) || (triggerex?(:M) && Input.text_input != true) || triggerex?(:RALT)\n"],
	]
	# Names and passwords: the phone keyboard types, A confirms and B cancels.
	TEXT_ENTRY = [
		["    if Input.triggerex?(0x1B)\n      ret=currenttext\n",
		 "    if Input.triggerex?(0x1B) || RetrodexControls.cancel_text?\n      ret=currenttext\n"],
		["    if Input.triggerex?(13)\n      ret=window.text\n",
		 "    if Input.triggerex?(13) || RetrodexControls.confirm_text?\n      ret=window.text\n"],
		["      if Input.triggerex?(:ESCAPE) && @minlength==0\n",
		 "      if (Input.triggerex?(:ESCAPE) || RetrodexControls.cancel_text?) && @minlength==0\n"],
		["      elsif Input.triggerex?(:RETURN) && @sprites[\"entry\"].text.length>=@minlength\n",
		 "      elsif (Input.triggerex?(:RETURN) || RetrodexControls.confirm_text?) && @sprites[\"entry\"].text.length>=@minlength\n"],
	]
	TEXT_HELP = RetrodexReborn::TEXT_HELP
	# Title menu: "Controls" opened mkxp-z's keyboard binding window, and
	# "Open Save Folder" a PC file manager (nothing on a phone).
	LOAD = [
		['      commands[cmdSaveDir=commands.length]=_INTL("Open Save Folder")' + "\n", ''],
		['      commands[cmdSaveDir=commands.length]=_INTL("Open Save Folder")' + "\n", ''],
		["      elsif cmdControls>=0 && command==cmdControls    \n        System.show_settings\n",
		 "      elsif cmdControls>=0 && command==cmdControls    \n        RetrodexDesolation.show_controls\n"],
	]
	PAUSE_MENU = [
		["     elsif cmdControls>=0 && command==cmdControls\n       System.show_settings",
		 "     elsif cmdControls>=0 && command==cmdControls\n       RetrodexDesolation.show_controls"],
	]
	# "Portable mode" moved the saves next to Game.exe: on the phone the save
	# just seemed gone. The option is left out.
	OPTIONS = [
		["    EnumOption.new(_INTL(\"Portable mode\"),[_INTL(\"Off\"),_INTL(\"On\")],\n       proc { $Settings.portable },\n       proc {|value|  $Settings.portable=value\n          makePortable},\n       \"Keeps save data in the game EXE folder.\"\n    ),\n", ''],
	]
	# Update check over the network at start (it tells to run updater.exe):
	# off. 'socket' is not loaded either, so no platform stops at it.
	MAIN = [["    desolationCheckRemoteVersion() if Desolation && $DEBUG != true\n", '']]
	NIGHTMARE = [["unless System.platform == \"Android\"\n  require 'socket'\nend\n", '']]

	def self.game?
		RetrodexControls.game_title =~ /\APok[e\u00e9]mon Desolation\z/i && File.file?('Scripts/Scene_Map.rb') ? true : false
	end

	RAW_TRIGGER = Input.method(:trigger?)

	def self.turbo_key?
		!Input.text_input && RAW_TRIGGER.call(Input::Z)
	rescue StandardError
		false
	end

	# Pokedex: the search was on Y, so on R, which also turns the page of the
	# list. X opens it, and S on a keyboard.
	DEX = [["         elsif Input.trigger?(Input::Y)\n           pbPlayDecisionSE()\n           pbDexSearch\n",
		"         elsif Input.trigger?(Input::A) || RetrodexDesolation.search_key?\n           pbPlayDecisionSE()\n           pbDexSearch\n"]]

	def self.search_key?
		RAW_TRIGGER.call(Input::Y)
	end

	# What the game asks for -> phone button. Its Z (quick save) on L, its Y
	# (registered items, rotating tiles, moving Bag items) on R too, its Ctrl
	# (battle stat changes, Voltorb Flip notes) on L too. Phone Y (Input::Z)
	# is only the turbo.
	module Buttons
		%i[trigger? press? repeat? release?].each do |m|
			define_method(m) do |b, *rest|
				if b == Input::Z
					super(Input::L, *rest)
				elsif b == Input::Y
					super(b, *rest) || super(Input::R, *rest)
				elsif b == Input::CTRL
					super(b, *rest) || super(Input::L, *rest)
				else
					super(b, *rest)
				end
			end
		end
	end

	def self.show_controls
		pbFadeOutIn(99999) do
			viewport = Viewport.new(0, 0, Graphics.width, Graphics.height)
			viewport.z = 99999
			sprite = Sprite.new(viewport)
			sprite.bitmap = Bitmap.new(512, 384)
			RetrodexControls.draw_page(sprite.bitmap, RetrodexControls.pick(ROWS), :back)
			sprite.x = (Graphics.width - 512) / 2
			sprite.y = (Graphics.height - 384) / 2
			loop do
				Graphics.update
				Input.update
				break if Input.trigger?(Input::B) || Input.trigger?(Input::C)
			end
			Input.update
			sprite.bitmap.dispose
			sprite.dispose
			viewport.dispose
		end
	end

	def self.run
		return unless game?
		Input.singleton_class.prepend(Buttons)
		RetrodexSource.patch_file('Walk_Run.rb', 'Desolation: hold B to run', WALK_RUN)
		RetrodexSource.patch_file('Scene_Map.rb', 'Desolation: X/START menu', SCENE_MAP)
		RetrodexSource.patch_file('System.rb', 'Desolation: Y turbo', TURBO)
		RetrodexSource.patch_file('PokedexScene.rb', 'Desolation: X searches the Pokedex', DEX)
		RetrodexSource.patch_file('TextEntry.rb', 'Desolation: A and B in typed text', TEXT_ENTRY)
		RetrodexSource.patch_file('TextEntry.rb', 'Desolation: typing help names A and B', TEXT_HELP) unless $RETRODEX_DESKTOP
		RetrodexSource.patch_file('Load.rb', 'Desolation: title menu Controls page', LOAD)
		RetrodexSource.patch_file('PauseMenu.rb', 'Desolation: menu Controls page', PAUSE_MENU)
		RetrodexSource.patch_file('Options.rb', 'Desolation: no Portable mode', OPTIONS)
		RetrodexSource.patch_file('Main.rb', 'Desolation: no update check', MAIN)
		RetrodexSource.patch_file('Nightmare.rb', 'Desolation: no socket', NIGHTMARE)
		# Shown under the intro's message box, like the game's own list (which
		# leaves the bottom free): the box itself waits for A.
		RetrodexControls.replace_picture(HELP_PICTURE, 512, 384) do |b|
			RetrodexControls.draw_page(b, RetrodexControls.pick(ROWS), height: 286)
		end
		RetrodexSource.log('Desolation: phone buttons ready, Y = turbo')
	rescue Exception => e
		RetrodexSource.log("Desolation controls not set: #{e.class}: #{e.message}")
	end
end
# <<< retrodex-desolation

# >>> retrodex-rejuv (tested by modules/retrodex-engine/test/retrodex_games_test.rb)
# Pokemon Rejuvenation 14.0 (Reborn's framework, its scripts in Scripts/*.rb
# and Scripts/Rejuv). Phone buttons like the other games. The PC keys of the
# game with no phone button of their own: S (Input::Y: registered items, message log,
# sorting), D (Input::Z: quick save, Field Notes, summary), Shift (running,
# blessings), M/Tab (turbo).
module RetrodexRejuv
	ROWS = {
		'it' => [
			[:dpad, 'Muoviti e scorri gli elenchi'],
			['A', 'Interagisci e conferma (anche i testi)'],
			['B', 'Indietro. Tienilo premuto per correre'],
			['X', 'Apri il menu (anche START). In lotta: dettagli mossa, Ball'],
			['Y', 'Turbo. Tienilo premuto: registro dei messaggi'],
			['L', 'Salvataggio rapido. In lotta: ispeziona i tuoi'],
			['R', "Strumenti registrati. In lotta: ispeziona l'avversario"],
			['SELECT', 'Gruppo. In lotta: Note campo, Megaevoluzione, mosse Z'],
		],
		'en' => [
			[:dpad, 'Move and scroll through lists'],
			['A', 'Interact and confirm (typed text too)'],
			['B', 'Back. Hold it to run'],
			['X', 'Open the menu (START too). Battle: move details, Ball'],
			['Y', 'Turbo. Hold it: message log'],
			['L', 'Quick save. In battle: inspect yours'],
			['R', 'Registered items. In battle: inspect the foe'],
			['SELECT', 'Group Talk. Battle: Field Notes, Mega Evolution, Z-Moves'],
		],
		'es' => [
			[:dpad, "Mu\u00e9vete y recorre las listas"],
			['A', "Interact\u00faa y confirma (textos tambi\u00e9n)"],
			['B', "Atr\u00e1s. Mantenlo pulsado para correr"],
			['X', "Abre el men\u00fa (tambi\u00e9n START). Combate: detalles, Ball"],
			['Y', 'Turbo. Mantenlo pulsado: registro de mensajes'],
			['L', "Guardado r\u00e1pido. En combate: inspecciona los tuyos"],
			['R', 'Objetos registrados. En combate: inspecciona al rival'],
			['SELECT', "Grupo. Combate: notas de campo, Megaevoluci\u00f3n, mov. Z"],
		],
		'fr' => [
			[:dpad, "D\u00e9place-toi et parcours les listes"],
			['A', 'Interagis et confirme (textes aussi)'],
			['B', 'Retour. Maintiens-le pour courir'],
			['X', "Ouvre le menu (START aussi). Combat : d\u00e9tails, Ball"],
			['Y', 'Turbo. Maintiens-le : journal des messages'],
			['L', 'Sauvegarde rapide. En combat : inspecte les tiens'],
			['R', "Objets enregistr\u00e9s. En combat : inspecte l'adversaire"],
			['SELECT', "Groupe. Combat : notes de terrain, M\u00e9ga, capacit\u00e9s Z"],
		],
	}
	HOLD = 0.5
	# A key that is never pressed: for functions moved to another button.
	NONE = :retrodex_none

	SCENE_MAP = [
		["    # Pause Menu\n    if Input.trigger?(Input::B)\n",
		 "    # Pause Menu\n    if Input.trigger?(Input::A)\n"],
		# Input::A: released it switched the automatic run, held it flew. It is
		# the menu now; flying is in the ready menu (R).
		["    @smartTravel = false if Input.time?(Input::A) == 0.0 && !Input.release?(Input::A)\n    if Input.time?(Input::A) >= 0.5\n",
		 "    @smartTravel = false\n    if false\n"],
		["    elsif Input.release?(Input::A) && !Input.press?(Input::A)\n      if @smartTravel\n",
		 "    elsif false\n      if @smartTravel\n"],
		# Quick save on L (was Z released; held, the coordinates).
		["    @quickSave = false if Input.time?(Input::Z) == 0.0 && !Input.release?(Input::Z)\n    if Input.time?(Input::Z) >= 0.5\n",
		 "    @quickSave = false\n    if false\n"],
		["    elsif Input.release?(Input::Z) && !Input.press?(Input::Z)\n      if @quickSave || ",
		 "    elsif Input.trigger?(Input::L)\n      if @quickSave || "],
		# Registered items on R; the message log with Y held (or R, or a PC's S).
		["    @textLog = false if Input.time?(Input::Y) == 0.0 && !Input.release?(Input::Y)\n    if Input.time?(Input::Y) >= 0.5\n",
		 "    @textLog = false if Input.time?(Input::R) == 0.0 && !Input.release?(Input::R)\n    if Input.time?(Input::R) >= 0.5 || RetrodexRejuv.log_held?\n"],
		["    elsif Input.release?(Input::Y) && !Input.press?(Input::Y)\n      if @textLog\n",
		 "    elsif Input.release?(Input::R) && !Input.press?(Input::R)\n      if @textLog\n"],
	]
	# Hold B to run (was Shift, which switched the automatic run off).
	RUN = [
		["    autorunning = $Settings.autorunning == 0 ? true : false\n", "    autorunning = false\n"],
		["    if Input.shiftKeyPressed?\n      autorunning = !autorunning\n", "    if Input.press?(Input::B)\n      autorunning = !autorunning\n"],
	]
	NOTES_OLD = "      holdZ = false if Input.time?(Input::Z) == 0.0 && !Input.release?(Input::Z)\n      if Input.time?(Input::Z) >= 0.5\n"
	NOTES_OLD2 = "      elsif Input.release?(Input::Z) && !Input.press?(Input::Z)\n        if holdZ\n"
	# What to do: Field Notes (held: Rift Notes) on SELECT. Choosing a move,
	# SELECT is Mega Evolution: the notes are one B away.
	NOTES = [
		[NOTES_OLD, NOTES_OLD.gsub('Input::Z', 'Input::X')],
		[NOTES_OLD2, NOTES_OLD2.gsub('Input::Z', 'Input::X')],
		[NOTES_OLD, NOTES_OLD.gsub('Input::Z', 'RetrodexRejuv::NONE')],
		[NOTES_OLD2, NOTES_OLD2.gsub('Input::Z', 'RetrodexRejuv::NONE')],
	]
	BATTLE_LOG = [
		["      elsif Input.trigger?(Input::Y) # Battle log\n        showBattleLog\n",
		 "      elsif RetrodexRejuv.log? # Battle log\n        showBattleLog\n"],
		["      elsif Input.trigger?(Input::Y) # Battle log\n        pbDisposeMoveDetails\n",
		 "      elsif RetrodexRejuv.log? # Battle log\n        pbDisposeMoveDetails\n"],
		["      if Input.trigger?(Input::Y)\n        showBattleLog(cw)\n", "      if RetrodexRejuv.log?\n        showBattleLog(cw)\n"],
		["      elsif Input.trigger?(Input::Y)\n        showBattleLog(dw)\n", "      elsif RetrodexRejuv.log?\n        showBattleLog(dw)\n"],
	]
	INSPECT = [
		["    holdZ = false if Input.time?(Input::Z) == 0.0 && !Input.release?(Input::Z)\n    if Input.time?(Input::Z) >= 0.5\n",
		 "    holdZ = false if Input.time?(Input::X) == 0.0 && !Input.release?(Input::X)\n    if Input.time?(Input::X) >= 0.5\n"],
		["    elsif Input.release?(Input::Z) && !Input.press?(Input::Z)\n      if holdZ\n",
		 "    elsif Input.release?(Input::X) && !Input.press?(Input::X)\n      if holdZ\n"],
		["    elsif Input.trigger?(Input::Y)\n      ret = :BattleLog\n", "    elsif RetrodexRejuv.log?\n      ret = :BattleLog\n"],
	]
	# Xen Tower: the blessings were on Shift. X/START where it does not throw a Ball.
	SHIFT = "    if Input.shiftKeyTriggered? && !Input.isComboKeyPressed?\n"
	BLESSINGS = [
		[SHIFT, "    if Input.trigger?(Input::A) || (Input.shiftKeyTriggered? && !Input.isComboKeyPressed?)\n"],
	]
	# The log in the four windows with a message.
	MESSAGES = [
		["    elsif Input.trigger?(Input::Y)\n      TextLog.show(msgwindow)\n", "    elsif RetrodexRejuv.log?\n      TextLog.show(msgwindow)\n"],
		["      if Input.trigger?(Input::Y)\n        TextLog.show(msgwindow)\n", "      if RetrodexRejuv.log?\n        TextLog.show(msgwindow)\n"],
		["      if Input.trigger?(Input::Y)\n        TextLog.show(msgwindow)\n", "      if RetrodexRejuv.log?\n        TextLog.show(msgwindow)\n"],
		["    if Input.trigger?(Input::Y)\n      TextLog.show(msgwindow)\n", "    if RetrodexRejuv.log?\n      TextLog.show(msgwindow)\n"],
	]
	# Bag: Y moves an item (S on a PC); favourites are in the item's menu. In
	# the pocket sorted by number SELECT goes from names to numbers and back.
	BAG = [
		["        sortBy = :name if Input.trigger?(Input::X)\n",
		 "        sortBy = (numSort && (@retrodex_by_name = !@retrodex_by_name) == false ? :number : :name) if Input.trigger?(Input::X)\n"],
		["        if Input.trigger?(Input::Z) && itemwindow.index < thispocket.length\n",
		 "        if Input.trigger?(RetrodexRejuv::NONE) && itemwindow.index < thispocket.length\n"],
	]
	# Party: Y is the summary (held: the full one), so S's own use stays on a PC.
	PARTY = [
		["        if Input.trigger?(Input::Y) && canswitch == 0 && @activecmd < 6 && !pkmn.isEgg?\n",
		 "        if RetrodexRejuv.s_key? && canswitch == 0 && @activecmd < 6 && !pkmn.isEgg?\n"],
	]
	# The game's own updater unpacks over the game's folder with no copy of the
	# old files (stopped halfway, the game is broken) and also downloads another
	# engine. Off, with or without network.
	UPDATER = [["    return GAME_VERSION != 'dev' && @@server\n", "    return false\n"]]
	# With a language loaded the game looks for the translation of a missing
	# text too, and closes: the second page of the quests without a reward.
	# What is not a text comes back as it is, like in English.
	TEXT_KEY = [["  def self.stringToKey(str)\n    if str[", "  def self.stringToKey(str)\n    return str unless str.is_a?(String)\n    str = str.dup if str.frozen?\n    if str["]]
	# Quests: missing data is shown as the game meant ("???", "Never!"), and what
	# it wrote without looking for a translation is in Italian too.
	QUEST_WORDS = {
		'Active' => 'Missioni attive', 'Completed' => 'Missioni completate', 'Expired' => 'Missioni scadute',
		'ARROWS:' => 'FRECCE:', 'Navigate' => 'Scorri', 'Jump Down/Up' => "Salta gi\u00f9/su", 'New Activity:' => "Novit\u00e0:",
		'Overview:' => 'Riepilogo:', 'Task:' => 'Compito:', 'Location:' => 'Luogo:', 'Stage %d/%d' => 'Fase %d/%d',
		'Quest received from:' => 'Affidata da:', 'Quest expiration point:' => 'Scadenza:', 'Never!' => 'Mai!', 'Reward: ' => 'Ricompensa: ',
		'Quest discovered in:' => 'Scoperta a:', 'Quest discovered on:' => 'Scoperta sul:',
		'New quest discovered!' => 'Nuova missione scoperta!', 'New task added!' => 'Nuovo compito aggiunto!',
		'Quest completed!' => 'Missione completata!', 'Quest failed!' => 'Missione fallita!',
		'Check your quest log for more details!' => 'Leggi i dettagli nel registro missioni!',
		'Your quest log has been updated!' => "Il registro missioni \u00e8 aggiornato!",
		'and ' => 'e ', 'or ' => 'o ', '-type' => '', 'Used' => 'Usata', 'Charge: %d/%d' => 'Carica: %d/%d', 'Reroll forecast?' => 'Vuoi un nuovo meteo?',
	}
	say = ->(word) { "\#{RetrodexRejuv.say('#{word}')}" }
	# The four notices of a quest have the code of a colour in their text: never
	# the sentence that the patch translates.
	QUEST_NOTICES = [['New quest discovered!', 'Check your quest log for more details!'], ['Quest failed!', 'Your quest log has been updated!'],
		['Quest completed!', 'Your quest log has been updated!'], ['New task added!', 'Your quest log has been updated!']].map { |a, z| [">#{a}</c2>\\n#{z}</ac>", ">#{say[a]}</c2>\\n#{say[z]}</ac>"] }
	# The RiftDex keeps its texts from before the language is loaded.
	RIFT = [
		['riftNotes.push($game_switches[rift] ? RIFTDATA[rift][:name]', 'riftNotes.push($game_switches[rift] ? RetrodexRejuv.rift(RIFTDATA[rift])[:name]'],
		['@riftData = RIFTDATA[@rift].clone', '@riftData = RetrodexRejuv.rift(RIFTDATA[@rift])'],
		["      pbSetSmallFont(bitmap)\n      lineheight = 24\n", "      pbSetSmallFont(bitmap)\n      lineheight = RetrodexRejuv.rift_line(bitmap, abilities)\n"],
		['drawFormattedTextEx(bitmap, 230, 72, 250, @curtext,', 'RetrodexRejuv.fit_text(288, bitmap, 230, 72, 250, @curtext,'],
		['drawFormattedTextEx(bitmap, 18, 50, 480, @curtext,', 'RetrodexRejuv.fit_text(312, bitmap, 18, 50, 480, @curtext,'],
		['data = RIFTDATA.find { |key, value| key == sym }[1]', 'data = RetrodexRejuv.rift(RIFTDATA.find { |key, value| key == sym }[1])'],
	] + [[', RIFTDATA[@rift][:name]))', ', RetrodexRejuv.rift(RIFTDATA[@rift])[:name]))']] * 4
	STATUS_NAMES = [['ret += BlessingTables::Statuses[v]', 'ret += RetrodexRejuv.speak(BlessingTables::Statuses[v])'],
		['value = BlessingTables::Statuses[value]', 'value = RetrodexRejuv.speak(BlessingTables::Statuses[value])']]
	# The words between two names. The Italian sentence already says "di tipo".
	JOINED = [*[['ret += "and " if', "ret += RetrodexRejuv.say('and ') if"]] * 2, ['ret += "or " if', "ret += RetrodexRejuv.say('or ') if"],
		['ret += "-type" if', "ret += RetrodexRejuv.say('-type') if"], ['getTypeName(value) + "-type"', "getTypeName(value) + RetrodexRejuv.say('-type')"]]
	CHARGE = [['accstring = sprintf("Used")', "accstring = RetrodexRejuv.say('Used')"], ['accstring = sprintf("Charge: %d/%d",', "accstring = sprintf(RetrodexRejuv.say('Charge: %d/%d'),"]]
	FORECAST = [['Kernel.pbMessage("Reroll forecast?"', "Kernel.pbMessage(RetrodexRejuv.say('Reroll forecast?')"]]
	COINS = [['16', 'Your coins'], ['82', 'Earned coins']].map do |y, words|
		line = %{pbDrawShadowText(@sprites["text"].bitmap, 8, #{y}, 118, 26, _INTL("#{words}"), Color.new(60, 60, 60), Color.new(150, 190, 170), 1)}
		[line, %{RetrodexRejuv.fit_row(@sprites["text"].bitmap, _INTL("#{words}"), 114) { #{line} }}]
	end
	# Boxes made for the length of the English words (see fit_lines).
	DRAW_TEXT = <<~'RUBY'
		# Retrodex: a longer text stays inside its box.
		alias retrodex_draw_text_ex drawTextEx
		def drawTextEx(bitmap, x, y, width, numlines, text, baseColor, shadowColor, lineheight = 32)
			fit = numlines > 1 && !y.is_a?(Proc) && RetrodexRejuv.fit_lines(bitmap, width, numlines, text, lineheight)
			return retrodex_draw_text_ex(bitmap, x, y, width, numlines, text, baseColor, shadowColor, lineheight) unless fit
			font = [bitmap.font.name, bitmap.font.size]
			bitmap.font.name, bitmap.font.size = fit[0]
			lines = retrodex_draw_text_ex(bitmap, x, y - fit[2], width, 99, text, baseColor, shadowColor, fit[1])
			bitmap.font.name, bitmap.font.size = font
			lines
		end
	RUBY
	ABILITY_PAGE = [['drawFormattedTextEx(overlay, 232, 78, 272, memo)', 'RetrodexRejuv.fit_ability(overlay, 232, 78, 272, memo)']]
	BAG_TEXT = <<~'RUBY'
		class PokemonBag_Scene
			alias retrodex_item_description drawBagItemDescription
			def drawBagItemDescription(sprite, item)
				RetrodexRejuv.fit_window(sprite) { retrodex_item_description(sprite, item) }
			end
		end
	RUBY
	MART_TEXT = BAG_TEXT.sub('PokemonBag_Scene', 'PokemonMartScene').gsub('drawBagItem', 'drawMartItem')
	DEX_PAGE = <<~'RUBY'
		class AdvancedPokedexScene
			alias retrodex_page_info pageInfo
			def pageInfo(page, interrupt = true)
				return retrodex_page_info(page, interrupt) unless RetrodexRejuv.italian? && page.between?(2, 3)
				pbSetSystemFont(@sprites["overlay"].bitmap)
				rows = RetrodexRejuv.dex_rows(@sprites["overlay"].bitmap, @infoArray[page * 2 - 2], @infoArray[page * 2 - 1], EXTRA_X, Graphics.width - (BASE_X * 1.5).round)
				drawPage(rows.map { |text, x, line, joined| [text, BASE_X + x, BASE_Y + EXTRA_Y * line, joined] }, [], interrupt)
			end
		end
	RUBY
	# What bosses and trainers say in battle was shown without looking for a
	# translation: now it is, in the three places that all of it goes through.
	SPEAK = %w[pbDisplay(msg,\ color:\ nil) pbDisplayPaused(msg,\ color:\ nil) pbDisplayAutoPaused(msg)].map { |d| ["  def #{d}\n", "  def #{d}\n    msg = RetrodexRejuv.speak(msg)\n"] }
	# Where a Pokemon comes from, when the game gives it words of its own.
	ORIGIN = [["      mapname = pkmn.obtainText\n", "      mapname = RetrodexRejuv.speak(pkmn.obtainText)\n"],
		["highlightcolor + pokemon.naturetext + ", "highlightcolor + RetrodexRejuv.speak(pokemon.naturetext) + "]]
	BOSS = [["  entrytext = boss.entryText\n", "  entrytext = RetrodexRejuv.speak(boss.entryText)\n"]]
	# Choices written inside a message ("\ch[...]") were shown without looking for
	# a translation, one by one: some are names of items, places or quests.
	CHOICES = [["        commands.push(pbCsvField!(cmds))\n", "        commands.push(RetrodexRejuv.choice(pbCsvField!(cmds)))\n"]]
	CHOICE_IN = %i[ScriptTexts Natures Items ItemPlurals Moves MapNames PlaceNames QuestDataMessages FormNames CurrencyNames TrainerTypes]
	# Words drawn without looking for a translation.
	# Achievements: names, what to do, and the words when one is reached.
	ACHIEVEMENTS = [
		['Kernel.pbMessage(\\"Achievement', 'Kernel.pbMessage(RetrodexRejuv.reached \\"Achievement'],
		['LocationWindow.new(\\"Achievement', 'LocationWindow.new(RetrodexRejuv.reached \\"Achievement'],
		# Reached with the Pokegear open: that scene has no map to put the card on.
		['if $scene.spriteset == nil', 'if !$scene.respond_to?(:spriteset) || $scene.spriteset.nil?'],
	]
	ACHIEVEMENTS_MORE = <<~'RUBY'
		# Retrodex: in Italian too.
		alias retrodex_achievement_text achievementText
		def achievementText
			return retrodex_achievement_text unless RetrodexRejuv.italian?
			$retrodex_achievements ||= retrodex_achievement_text.transform_values { |a|
				a.merge(name: RetrodexRejuv.speak(a[:name]), description: RetrodexRejuv.speak(a[:description]))
			}
		end
	RUBY
	REGION = [' if !$cache.town_map[', ' if !@region.include?('].map { |s| ["return @defaultRegionName#{s}", "return RetrodexRejuv.speak(@defaultRegionName)#{s}"] }
	SAVES = [['["Normal Save", ', '[RetrodexRejuv.speak("Normal Save"), '], ['["Autosave", ', '[RetrodexRejuv.speak("Autosave"), '],
		['savename + " Auto Save"', 'savename + " " + RetrodexRejuv.speak("Auto Save")']]
	PURIFY = [['pbConfirm("Would you like to switch sets?")', 'pbConfirm(RetrodexRejuv.speak("Would you like to switch sets?"))'],
		['pbConfirm("Continue viewing holograms?")', 'pbConfirm(RetrodexRejuv.speak("Continue viewing holograms?"))']]
	ICE = [['attrname: "Never Melt Ice"', 'attrname: RetrodexRejuv.speak("Never Melt Ice")']]
	# The patch left these two sentences in English around Italian words.
	STATS = [['messagetext = _INTL(message, pbThis, statstring, statdirection, harsh)',
		'messagetext = RetrodexRejuv.stat_change(pbThis, statstring, statdrop, magnitude, stats.length) || _INTL(message, pbThis, statstring, statdirection, harsh)']]
	CAUSE = [["    @battle.pbDisplay(messagetext)\n  end\n\n  # To be overridden by translations that need different verbs",
		 "    messagetext = RetrodexRejuv.stat_cause(self, statmessage, statstring, statdrop, magnitude, stats.length, statinducer) || messagetext\n    @battle.pbDisplay(messagetext)\n  end\n\n  # To be overridden by translations that need different verbs"]]
	# Names of Pokemon come with their article: joined to the word before it.
	MESSAGE = [["  def pbHandleMessage(msg, color, log)\n", "  def pbHandleMessage(msg, color, log)\n    msg = RetrodexRejuv.joined(msg)\n"]]
	# Slips of the game: a move paid for and a field move from the quick menu
	# closed it (names of methods that do not exist), a currency stayed in English.
	READY = [['Kernel.pbConfirmUseHiddenMove(', 'Kernel.pbConfirmUseHiddenMove?(']]
	TUTOR = [['Kernel.pbConfirMessagem(', 'Kernel.pbConfirmMessage(']]
	CURRENCY = [['pbGetMessageFromHash(:CurrencyShorthand, ', 'pbGetMessageFromHash(:CurrencyShorthands, ']]
	QUESTS = [
		['"<c2=#{col}>#{name}</c2>", base, shadow)', '"<c2=#{col}>#{RetrodexRejuv.one_line(self.contents, name, rect.width - rect.x - 20)}</c2>", base, shadow)'],
		['_INTL("{1} tasks", @quests_text[@current_quest])', 'RetrodexRejuv.quest_title(@quests_text[@current_quest])'],
		['_INTL("{1} tasks", @quests_text[@current_quest])', 'RetrodexRejuv.quest_title(@quests_text[@current_quest])'],
		['>ARROWS:</c2>', ">#{say['ARROWS:']}</c2>"], ['>Navigate</c2>', ">#{say['Navigate']}</c2>"],
		['>A/S:</c2>', ">\#{RetrodexControls.label('R')}/\#{RetrodexControls.label('L')}:</c2>"], ['>Jump Down/Up</c2>', ">#{say['Jump Down/Up']}</c2>"],
		['>New Activity:</c2>', ">#{say['New Activity:']}</c2>"], ['>Overview:</c2>', ">#{say['Overview:']}</c2>"],
		["    questName = $quest_data.getName(quest.id)\n", "    questName = $quest_data.getName(quest.id)\n    RetrodexRejuv.fit_title(@sprites[\"overlay2\"].bitmap, questName, 424)\n"],
		['if questStageLocation == "nil" ||', 'if questStageLocation.nil? || questStageLocation == "nil" ||'],
		['drawFormattedTextEx(@sprites["overlay3"].bitmap, 38, 44, 436, questDesc,', 'RetrodexRejuv.fit_text(256, @sprites["overlay3"].bitmap, 38, 44, 436, questDesc,'],
		['drawFormattedTextEx(@sprites["overlay3"].bitmap, 36, 312, 436,', 'RetrodexRejuv.quest_task(@sprites["overlay3"].bitmap, 36, 312, 436,'],
		['drawFormattedTextEx(@sprites["overlay3"].bitmap, 38, 341, 436,', 'RetrodexRejuv.quest_place(@sprites["overlay3"].bitmap, 38, 341, 436,'],
		['>Task:</c2>', ">#{say['Task:']}</c2>"], ['>Location:</c2>', ">#{say['Location:']}</c2>"],
		['if questGiver == "nil" ||', 'if questGiver.nil? || questGiver == "nil" ||'],
		['if questReward == "nil" ||', 'if questReward.nil? || questReward == "nil" ||'],
		['sprintf("Stage %d/%d",', "sprintf(RetrodexRejuv.say('Stage %d/%d'),"],
		['expiration = "Never!" if expiration == "nil"', "expiration = RetrodexRejuv.say('Never!') if expiration.nil? || expiration == \"nil\""],
		['>Quest received from:</c2>', ">#{say['Quest received from:']}</c2>"],
		['>Quest discovered #{loc}:</c2>', ">\#{RetrodexRejuv.say(\"Quest discovered \#{loc}:\")}</c2>"],
		['>Quest expiration point:</c2>', ">#{say['Quest expiration point:']}</c2>"], ['>Reward: </c2>', ">#{say['Reward: ']}</c2>"],
	]
	# "Save Directory" opens the PC's file manager.
	LOAD = [
		["    addCommand.call(:SaveDir, _INTL(\"Save Directory\"))\n", ''],
		["        $Settings.language = pbChooseLanguage\n        saveSettings\n",
		 "        $Settings.language = pbChooseLanguage\n        RetrodexRejuv.language_chosen\n        saveSettings\n"],
	]
	# The mod with the party walking behind (M44 Followers) saves it as companions
	# of the story. Without the mod they stayed for good, and the game allows no
	# bike, Surf or Fly while somebody is there.
	FOLLOWERS = [["    ThreadLoader.awaitRuntimeData\n\n    # TODO: Move to Reborn `gameSetup`, check hierarchy in map setup\n",
		"    RetrodexRejuv.leave_followers\n    ThreadLoader.awaitRuntimeData\n\n    # TODO: Move to Reborn `gameSetup`, check hierarchy in map setup\n"]]

	# On the edge of a map with nothing beyond, the place beside the player does not
	# exist: whoever walks behind ended the game with an error.
	EDGE = [["        passable = true\n        if i == 0 && !passable && tile &&\n", "        passable = !tile.nil?\n        if i == 0 && !passable && tile &&\n"]]

	# The archive of that mod has its scripts and its folder of pictures at the top:
	# put on the game as it is they end beside the game, where it looks for none.
	# They start as from patch/Mods, unless they are there too. No file moves.
	LOOSE_MODS = [[%{    Dir["./patch/Mods/*.rb"].each do |file|\n      loadScript(file)\n    end\n}, %{    Dir["./patch/Mods/*.rb"].each do |file|\n      loadScript(file)\n    end\n    RetrodexRejuv.loose_mods\n}]]
	LOOSE = /\A(?:(M44Followers).*|(PokemonFormItems))\.rb\z/i

	def self.loose_mods
		placed = File.directory?('patch/Mods') ? Dir.children('patch/Mods') : []
		return if placed.any? { |f| f[LOOSE, 1] }
		mine = Dir.children('.').select { |f| f.match?(LOOSE) && File.file?(f) }
		main = mine.select { |f| f[LOOSE, 1] }.max_by { |f| f.scan(/\d+/).drop(1).map(&:to_i) } or return
		others = placed.any? { |f| f[LOOSE, 2] } ? [] : mine.select { |f| f[LOOSE, 2] }.first(1)
		pictures = Dir.children('.').find { |f| f.casecmp?('Followers') && File.directory?(f) }
		pictures = nil if placed.any? { |f| f.casecmp?('Followers') }
		[main, *others].each do |file|
			code = File.open(file, 'r:UTF-8') { |f| f.read }.delete_prefix("\uFEFF")
			code = code.gsub('patch/Mods/Followers/') { "#{pictures}/" } if pictures
			eval(code, TOPLEVEL_BINDING.dup, "./#{file}")
			RetrodexSource.log("Rejuvenation: mod beside the game started: #{file}")
		end
	rescue StandardError, ScriptError => e
		RetrodexSource.log("Rejuvenation: mod beside the game not started: #{e.class}: #{e.message}")
	end

	def self.followers_mod?
		Object.private_method_defined?(:pbSelectFollowerMode) || Object.method_defined?(:pbSelectFollowerMode)
	end

	def self.leave_followers
		list = $PokemonGlobal.dependentEvents
		return if followers_mod? || !list
		gone = list.reject! { |e| e[8].to_s.match?(/\APartyFollower\d?\z/) }
		RetrodexSource.log('Rejuvenation: companions of a mod that is not there: sent away') if gone
	rescue StandardError
		nil
	end
	CLIENT = [["  loadSettings\n  Graphics.frameskip", "  loadSettings\n  RetrodexRejuv.first_language\n  Graphics.frameskip"],
		["  System.set_window_title(GAME_TITLE)\n", "  System.set_window_title(GAME_TITLE)\n  RetrodexRejuv.look_for_settings\n"]]
	# "Portable Mode" moves the saves into the game's folder: they would seem gone.
	OPTIONS = [["    unless RTP.isAlwaysPortable # JoiPlay version is always in Portable mode\n", "    if false\n"]]
	OPTIONS_RUN = [["    optionList.push EnumOption.new(\n      _INTL(\"Autorunning\"),", "    EnumOption.new(\n      _INTL(\"Autorunning\"),"]]
	OPTIONS_UPDATES = [["    optionList.push EnumOption.new(\n      _INTL(\"Update Prompts\"),", "    EnumOption.new(\n      _INTL(\"Update Prompts\"),"]]
	CONTROLS = <<~'RUBY'
		# Retrodex: one page with the phone buttons.
		class DefaultControlsScene
			def pbRender; RetrodexRejuv.controls_page; end
		end
		def controlsDialogue
			pbFadeOutIn(99999) { RetrodexRejuv.controls_page }
		end
	RUBY
	PC_CHOICES = ['Keyboard Controls', 'Gamepad Controls', 'No info needed']

	def self.game?
		File.file?('Scripts/Rejuv/Bootstrap.rb') && File.file?('Scripts/Controls.rb')
	end

	# Phone Y sends Input::Z. Pressed and let go it is the turbo (Input::E),
	# held the message log. A menu that asks for the game's Y or Z key (sorting,
	# moving, summary) has it for that instead: the turbo waits.
	module Buttons
		def trigger?(b, *rest)
			return false if b == NONE
			# The choice of who walks behind, in that mod: SELECT is free on the map.
			return super || (!RetrodexControls.keyboard? && super(Input::X, *rest)) if b == Input::CTRL && $scene.is_a?(Scene_Map) && RetrodexRejuv.followers_mod? && !($game_temp.blessing_overlay rescue nil)
			return super || RetrodexRejuv.turbo_key?(super(Input::Z, *rest), time?(Input::Z, asked: false), release?(Input::Z, asked: false)) if b == Input::E
			RetrodexRejuv.asked if b == Input::Z || b == Input::Y
			super || (b == Input::Y && super(Input::Z, *rest))
		end

		%i[press? repeat? release?].each do |m|
			define_method(m) do |b, *rest, asked: true|
				next false if b == NONE
				RetrodexRejuv.asked if asked && b == Input::Z
				super(b, *rest) || (m == :press? && b == Input::X && RetrodexRejuv.duel? && super(Input::C, *rest))
			end
		end

		def time?(b, *rest, asked: true)
			return 0.0 if b == NONE
			RetrodexRejuv.asked if asked && b == Input::Z
			super(b, *rest)
		end
	end
	# Sounds that the maps ask for with a name that no file has, while the game has
	# that sound under a name of today: they were silent.
	SOUNDS = {
		'Bad Mood - Hunt Side B_1' => 'Bad Mood - Hunt Side B',
		'Battle - Griselda ' => 'Battle - Griselda',
		'Battle - Kneel_1' => 'Battle - Kneel',
		'Battle - Xen Executives_1' => 'Battle - Xen Executives',
		'Feeling - Happy' => 'Mood - Happy',
		'Feeling - Legendary' => 'Mood - Legendary',
		'Feeling - Rivalry' => 'Mood - Rivalry',
		'Feeling - Technical' => 'Mood - Technical_1',
		"Melia's Theme_2" => "Melia's Theme",
		'Mood - Despair' => 'Feeling - Despair',
		'Mood - Sadness' => 'Feeling - Sadness',
		'Mood - Technical' => 'Mood - Technical_1',
		"Amb - Night Pok\u00e9mon" => 'Amb - Night Pokemon',
		"Pok\u00e9mon Healing" => 'Pokemon Healing',
		'569_1Cry' => '569Cry_1',
		'PRSFX- Power Up Punch2 (2)' => 'PRSFX- Power Up Punch2',
		'PRSFX- Techno Blast' => 'PRSFX- Techno Blast 1',
	}
	%w[130 479 487 598].each { |n| SOUNDS["#{n}Cry_1"] = "#{n}Cry" }
	%w[736 757 761].each { |n| SOUNDS[n] = "#{n}Cry" }
	['After You', 'Barrage', 'Belch', 'Copycat', 'Leaf Tornado', 'Memento', 'Natural Gift', 'Precipice Blades'].each { |n| SOUNDS["PRSFX- #{n}"] = "PRSFX- #{n}1" }

	def self.sound(what)
		name = what.is_a?(String) ? what : (what.name if what.respond_to?(:name))
		to = SOUNDS[name.dup.force_encoding('UTF-8')] if name.is_a?(String)
		return what unless to
		return to.dup if what.is_a?(String)
		what = what.dup
		what.name = to.dup
		what
	end

	module Sounds
		%i[bgm_play bgs_play me_play se_play].each do |m|
			define_method(m) { |what, *rest, **more| super(RetrodexRejuv.sound(what), *rest, **more) }
		end
	end
	GAME_SYSTEM = "\nGame_System.prepend(RetrodexRejuv::Sounds)\n"

	# The duel on the map of the prologue shows an A for its last attack, which is
	# the A of a keyboard (the game's X): on a phone that is SELECT, and the A of
	# the phone does it too.
	DUEL = 1793
	def self.duel?
		!$RETRODEX_DESKTOP && $game_switches && $game_switches[DUEL] ? true : false
	end
	RAW = %i[trigger? time?].map { |n| [n, Input.method(n)] }.to_h

	# The game is being played in the Italian of a patch (not the app's language).
	def self.italian?
		LANGUAGES.keys[$Settings.language || 0] =~ /\Aital/i ? true : false
	rescue StandardError
		false
	end

	# The help of a text to type has room for two lines: the patch's has three.
	TYPE_HELP = /\AInserisci il testo con la tastiera\.\s+Premi ESC per annullare, o ENTER per confermare\.\z/
	def self.in_two_lines(text)
		text.is_a?(String) && text.match?(TYPE_HELP) ? "Scrivi con la tastiera. INVIO per\nconfermare, ESC per annullare." : text
	rescue ArgumentError, EncodingError
		text
	end

	def self.say(word)
		italian? ? QUEST_WORDS.fetch(word, word) : word
	end

	# The same words for "Attacco" and "Difesa", one or more of them.
	def self.stat_change(who, stats, drop, much, count)
		return unless italian?
		verb = drop ? %w[diminuisce diminuiscono] : %w[aumenta aumentano]
		"#{who}: #{stats} #{verb[count > 1 ? 1 : 0]}#{['', ' di molto', ' moltissimo'][much - 1]}!"
	end

	# The same when the game says why (an item, the field, the crowd...).
	def self.stat_cause(battler, why, stats, drop, much, count, other)
		return unless italian? && why
		return "#{battler.pbThis} #{drop ? 'perde' : 'guadagna'} slancio sul ghiaccio!" if why == :IcySpeed
		berries = defined?(PBStuff::STATBERRIES) ? PBStuff::STATBERRIES : []
		cause = case why
			when :bossShieldOpp then "per l'aura frantumante di #{other.pbThis}"
			when :bossShieldSelf then 'per la sua aura frantumante'
			when :CrowdBoo then 'per i fischi della folla'
			when :SyrupBomb then 'per lo sciroppo vischioso'
			when :Octolock then "per #{getMoveName(:OCTOLOCK)}"
			when :Item, *berries then "con #{getItemName(why == :Item ? battler.item : why)}"
			when :FieldAbility then "con #{battler.getFieldAbilityFlavorString}"
			when :BackalleyPursuit then "con #{getMoveName(:PURSUIT)}"
			when :ColosseumKill then 'grazie al pubblico in delirio'
			when :zpower then 'con lo Z-Potere'
			when :TEALMASK, :WELLSPRINGMASK, :HEARTHFLAMEMASK, :CORNERSTONEMASK then "con #{getItemName(why)}"
		end
		cause && stat_change(battler.pbThis, stats, drop, much, count).sub(/!\z/, " #{cause}!")
	end

	# "di" and "Il ... selvatico" are "del ... selvatico".
	NAMED = /(?=(?:\S+\s+){1,3}?(?:selvatico|nemico|alleato)\b)/
	WITH_IL = { 'di' => 'del', 'a' => 'al', 'da' => 'dal', 'in' => 'nel', 'su' => 'sul' }.freeze
	def self.joined(text)
		return text unless italian? && text.is_a?(String)
		text.gsub(/\b(di|a|da|in|su)(\s+)[Ii]l\s+#{NAMED}/i) { "#{$1 == $1.downcase ? WITH_IL[$1] : WITH_IL[$1.downcase].capitalize}#{$2}" }
			.gsub(/(?<=[[:lower:]],\s|[[:lower:]]\s)Il(?=\s+#{NAMED})/, 'il')
	rescue ArgumentError, EncodingError
		text
	end

	# A title longer than its row went on over the next one: thinner letters
	# first, then smaller ones, until it is one line.
	def self.one_line(bitmap, name, width)
		wide = ->(t) { (getFormattedText(bitmap, 0, 0, 4000, -1, t, 32).map { |c| c[1] + c[3] }.max || 0) > width }
		return name unless wide[name]
		name = name.sub(/\A<b>(.*)<\/b>\z/m, '\1')
		size = bitmap.font.size
		small = name
		small = "<fs=#{size -= 1}>#{name}</fs>" while size > 16 && wide[small]
		small
	rescue StandardError
		name
	end

	# The same on the page of a quest, where the page marks are on the right.
	def self.fit_title(bitmap, name, width)
		@title_size ||= bitmap.font.size
		size = bitmap.font.size = @title_size
		bitmap.font.size = (size -= 1) while size > 16 && bitmap.text_size(name).width > width
	end

	# How a text longer than its box was made for stays inside it: lines closer to
	# each other, then the narrow letters of the game, then its small ones (where
	# the box has a stripe for each line, the letters come first). Each kind: name, size, height it takes. The block tells how many lines it makes.
	# [kind, from line to line, how much up]
	def self.kinds(font)
		small = pbSmallFontName
		[[font.name, font.size, font.name == small ? 19 : 25], [pbNarrowFontName, 31, 23], [small, 25, 19], [small, 23, 17]].drop_while { |k| font.name == small && k[0] != small }.uniq
	end

	def self.squeeze(font, height, line, striped = false)
		all = kinds(font)
		whole = all.first(striped ? 4 : 2).find { |kind| yield(kind) * line <= height }
		return if whole == all[0]
		return [whole, line, 0] if whole
		all.each do |kind|
			n = yield(kind)
			top = (height - kind[2] * n).clamp(0, 4) # off the edge above, when there is room
			step = n > 1 ? [(height - top - kind[2]) / (n - 1), line].min : line
			return [kind, step, step == line ? 0 : (32 - kind[2]) / 2 - top] if step >= kind[2] || kind == all[-1]
		end
	end

	def self.with(kind, text)
		"<fn=#{kind[0]}><fs=#{kind[1]}>#{text}</fs></fn>"
	end

	# The same for drawTextEx, which left out the lines after the last one.
	def self.fit_lines(bitmap, width, count, text, line)
		return unless italian? && text.is_a?(String) && bitmap && !bitmap.disposed?
		font = bitmap.font.clone
		squeeze(font, count * line, line, true) do |kind|
			bitmap.font.name, bitmap.font.size = kind
			(getLineBrokenChunks(bitmap, text, width, nil, true, line).map { |c| c[2] }.max || 0) / line + 1
		end
	ensure
		bitmap.font.name, bitmap.font.size = font.name, font.size if font
	end

	def self.formatted_lines(bitmap, width, text, kind)
		rows = getFormattedText(bitmap, 0, 0, width, -1, with(kind, text), 32).reject { |c| c[0] == "\n" }.map { |c| c[2] }
		rows.empty? ? 0 : (rows.max - rows.min) / 32 + 1 # the empty ones too
	end

	# Three rows on their own stripes, then the description in what is left.
	def self.fit_ability(bitmap, x, y, width, text)
		head = text[/\A(?:[^\n]*\n){3}/]
		return drawFormattedTextEx(bitmap, x, y, width, text) unless italian? && head && formatted_lines(bitmap, width, text, kinds(bitmap.font)[0]) > 9
		drawFormattedTextEx(bitmap, x, y, width, head)
		fit_text(192, bitmap, x, y + 96, width, text[head.length..])
	end

	# drawFormattedTextEx in a box this high.
	def self.fit_text(height, bitmap, x, y, width, text, base = nil, shadow = nil, line = 32)
		kind, step, up = squeeze(bitmap.font, height, line) { |k| formatted_lines(bitmap, width, text, k) } if italian?
		return drawFormattedTextEx(bitmap, x, y, width, text, base, shadow, line) unless kind
		drawFormattedTextEx(bitmap, x, y - up, width, with(kind, text), base, shadow, step)
	end

	# What to do and where share their box, of two lines.
	def self.quest_task(bitmap, x, y, width, text, base, shadow)
		return drawFormattedTextEx(bitmap, x, y, width, text, base, shadow) unless italian?
		@task = text
	end

	def self.quest_place(bitmap, x, y, width, text, base, shadow)
		task, @task = @task, nil
		return drawFormattedTextEx(bitmap, x, y, width, text, base, shadow) unless task
		kind, step, up = squeeze(bitmap.font, 66, 32) { |k| [task, text].sum { |t| formatted_lines(bitmap, width, t, k) } }
		unless kind
			drawFormattedTextEx(bitmap, x - 2, 312, width, task, base, shadow)
			return drawFormattedTextEx(bitmap, x, y, width, text, base, shadow)
		end
		top = 311 - up
		drawFormattedTextEx(bitmap, x, top, width, with(kind, task), base, shadow, step)
		drawFormattedTextEx(bitmap, x, top + step * formatted_lines(bitmap, width, task, kind), width, with(kind, text), base, shadow, step)
	end

	# The description of an item: its window has room for three lines.
	def self.fit_window(window)
		pbSetSystemFont(window.contents) if italian?
		yield
		return unless italian? && window.lines > 3
		kind, step, up = squeeze(window.contents.font.clone, 88, 28) do |k|
			window.contents.font.name, window.contents.font.size = k
			window.refresh
			window.lines
		end
		window.contents.font.name, window.contents.font.size = kind
		window.lineHeight = step
		window.y = 276 - up
	end

	# Two columns of data: the right one makes room for the left one, and a row
	# still too long has narrower letters. Data: a text, or { where => text }.
	def self.dex_rows(bitmap, left, right, column, width)
		wide = ->(t, k) { getFormattedText(bitmap, 0, 0, 4000, -1, with(k, t), 32).map { |c| c[1] + c[3] }.max || 0 }
		all = kinds(bitmap.font)
		head = left.grep(Hash).filter_map { |h| h[0] }[0]
		place = lambda do |line, k|
			x = 0
			row = left[line].is_a?(Hash) ? left[line].map { |at, t| [t, at == 0 ? 0 : wide[head.to_s, k], at != 0] } : [[left[line].to_s, 0, false]]
			row.each { |t, at, _| x = [x, at + wide[t, k]].max unless t.empty? }
			from = [column, x + 14].max
			other = right[line].to_s
			x = from + wide[other, k] unless other.empty?
			row << [other, from, false] unless other.empty?
			[row, x]
		end
		sizes = 6.times.map { |line| all.find { |k| place[line, k][1] <= width } || all[-1] }
		items = 6.times.select { |line| left[line].is_a?(Hash) }
		# Two items have a name too long for any letters: no spaces around the picture.
		items.each { |line| left = left.dup.tap { |l| l[line] = l[line].transform_values { |t| t.gsub(/ *(<icon=[^>]*>) */, '\1') } } if place[line, sizes[line]][1] > width }
		items.each { |line| sizes[line] = sizes.values_at(*items).max_by { |k| all.index(k) } }
		6.times.flat_map { |line| place[line, sizes[line]][0].map { |t, x, j| [sizes[line] == all[0] || t.empty? ? t : with(sizes[line], t), x, line, j] } }
	end

	# One line in the letters that fit; the block writes it.
	def self.fit_row(bitmap, text, width)
		return yield unless italian?
		font = bitmap.font.clone
		all = kinds(font)
		bitmap.font.name, bitmap.font.size = all.find { |k| bitmap.font.name, bitmap.font.size = k; bitmap.text_size(text).width <= width } || all[-1]
		yield
		bitmap.font.name, bitmap.font.size = font.name, font.size
	end

	# An entry of the RiftDex with its texts in the language of the game.
	def self.rift(data)
		data && data.to_h { |k, v| [k, %i[name desc notes].include?(k) ? speak(v) : v] }
	end

	# The descriptions of two abilities in the space of the page.
	def self.rift_line(bitmap, abilities)
		return 24 unless italian?
		texts = abilities.uniq.map { |a| getAbilityDesc(a) }
		size, line = [[25, 24], [25, 21], [25, 19], [23, 17]].find { |s, l| 100 + texts.sum { |t| 32 + formatted_lines(bitmap, 250, t, [bitmap.font.name, s]) * l } <= 366 } || [23, 17]
		bitmap.font.size = size if line < 24
		line
	end

	def self.speak(text)
		text.is_a?(String) && !text.empty? && italian? ? MessageTypes.getFromHash(:ScriptTexts, text) : text
	rescue StandardError
		text
	end

	# "Achievement ...!", its name and level, the points: line by line.
	def self.reached(text)
		return text unless italian?
		text.split("\n").map { |line|
			line =~ /\A(.*)( \(Level \d+\)|: \d+)\z/ ? speak($1) + $2.sub('Level', 'Livello') : speak(line)
		}.join("\n")
	end

	# A choice: what follows the name (a level, a price) stays, translated apart.
	def self.choice(text)
		return text unless text.is_a?(String) && italian?
		name, count, level = text.strip.match(/\A(.*?)( \((?:x[\d?]+|\d+k?)\))?(?:\s*\|\s*Rec Lv\.\s*(\d+))?\z/m).captures
		found = nil
		RetrodexRejuvWords.off { CHOICE_IN.find { |type| (found = MessageTypes.getFromHash(type, name)) != name } }
		found = speak(name) if found.nil? || found == name
		"#{found}#{count}#{" | Liv. cons. #{level}" if level}"
	rescue StandardError
		text
	end

	def self.quest_title(kind)
		italian? ? QUEST_WORDS.fetch(kind, kind) : _INTL("{1} tasks", kind)
	end

	def self.asked
		@asked = 2
	end

	# Called by the game once a frame, in its Input.update.
	def self.turbo_key?(pressed, time, released)
		menu = @asked.to_i > 0
		@asked = @asked.to_i - 1
		@hold = false
		if pressed
			@since = 0
			@used = menu
		elsif time > 0
			@since = time
			@used = true if menu
			@hold = !@used && time >= HOLD
			@used = true if @hold
		end
		tap = released && !@used && !menu
		@used = true if released
		tap
	end

	# The game's S key itself (a PC's keyboard).
	def self.s_key?
		RAW[:trigger?].call(Input::Y)
	end

	# Message log: phone Y held, or S.
	def self.log?
		s_key? || (@hold && !(@hold = false))
	end

	def self.log_held?
		(@hold && !(@hold = false)) || RAW[:time?].call(Input::Y) >= HOLD
	end

	def self.controls_page
		viewport = Viewport.new(0, 0, Graphics.width, Graphics.height)
		viewport.z = 99999
		sprite = Sprite.new(viewport)
		sprite.bitmap = Bitmap.new(512, 384)
		RetrodexControls.draw_page(sprite.bitmap, RetrodexControls.pick(ROWS), :back)
		sprite.x = (Graphics.width - 512) / 2
		sprite.y = (Graphics.height - 384) / 2
		loop do
			Graphics.update
			Input.update
			break if Input.trigger?(Input::B) || Input.trigger?(Input::C)
		end
		Input.update
		sprite.bitmap.dispose
		sprite.dispose
		viewport.dispose
	end

	# The Italian patch adds its language next to English, and the game starts
	# in English until the title menu's Language. Who has no saved game and never
	# chose a language starts in Italian; a choice, or a game already begun here,
	# is never touched. A saved game without the settings beside it was brought
	# from elsewhere (the save of the PC game, another device): Italian too.
	def self.first_language
		return if $Unidata[:retrodex_language] || LANGUAGES.length < 2
		index = LANGUAGES.keys.index { |name| name =~ /\Aital/i }
		return unless index
		if @no_settings || Dir.children(RTP.getSaveFolder).none? { |f| f =~ /\AGame(_\d+)?\.rxdata\z/i }
			$Settings.language = index
			saveSettings
			RetrodexSource.log('Rejuvenation: first start in Italian')
		end
		language_chosen
	rescue StandardError => e
		RetrodexSource.log("Rejuvenation: language not set: #{e.class}: #{e.message}")
	end

	# Before the game writes its first settings.
	def self.look_for_settings
		@no_settings = !File.exist?(RTP.getSaveFileName('Settings.dat'))
	rescue StandardError
		@no_settings = false
	end

	def self.language_chosen
		$Unidata[:retrodex_language] = true
		saveClientData
	end

	# Data/Map001.rxdata, event 1: "Keyboard Controls / Gamepad Controls / No
	# info needed" becomes "Phone controls / No info needed".
	def self.fix_intro(map)
		list = map.events[1].pages[0].list
		i = list.index { |c| c.code == 102 && c.parameters[0] == PC_CHOICES }
		return false unless i
		pad = (i...list.length).find { |k| list[k].code == 402 && list[k].indent == list[i].indent && list[k].parameters[0] == 1 }
		none = (i...list.length).find { |k| list[k].code == 402 && list[k].indent == list[i].indent && list[k].parameters[0] == 2 }
		return false unless pad && none && pad < none
		list[i].parameters = [[RetrodexControls.pick(RetrodexReborn::CHOICE), PC_CHOICES[2]], 2]
		list[none].parameters = [1, PC_CHOICES[2]]
		list.slice!(pad...none)
		true
	rescue NoMethodError
		false
	end

	# Data/Map535.rxdata: a number written 08 (not a number in Ruby) stopped the
	# dive back up.
	def self.fix_octal(map)
		count = 0
		RetrodexSource.each_list(map) do |list|
			list.each do |c|
				next unless c.code == 355 && c.parameters[0] =~ /\ApbTransferUnderwater\(\d+,\d+,0\d\)/
				c.parameters[0] = c.parameters[0].sub(/,0(\d\))/, ',\1')
				count += 1
			end
		end
		count
	end

	# Script mods (patch/Mods, such as the "animated sprites" package 3.4) load after
	# the game's own scripts, and the data after them: once everything is there, two
	# defects of that package are put right. Its Mewtwo learns at level 78 a move that
	# exists nowhere (PSYBURST), and making one at that level stopped the game, on the
	# PC too: moves that do not exist are dropped from the lists of moves. And it kept
	# the strip of pictures of each Pokemon looked at in the Box or in the summary until
	# the next battle or map: 150 of them held 227 MB of pictures.
	module Mods
		LISTS = %i[@Moveset @EggMoves @RelearnerMoves]
		def loadRuntimeData(*a, &b)
			r = super
			RetrodexRejuv.drop_moves(@pkmn, @moves)
			RetrodexRejuv.free_strips
			RetrodexRejuv.free_events
			r
		end
	end
	module Strips
		def dispose
			super
			strip, @blatt = @blatt, nil
			strip.dispose if strip && !strip.disposed?
		end
	end

	def self.drop_moves(species, moves)
		return unless species.respond_to?(:each_value) && moves.respond_to?(:key?) && !moves.empty?
		gone = []
		each_mon_data(species) do |data|
			Mods::LISTS.each do |name|
				list = data.instance_variable_get(name)
				next unless list.is_a?(Array)
				good = list.reject do |x|
					move = x.is_a?(Array) ? x[1] : x
					move.is_a?(Symbol) && !moves.key?(move) && gone << move
				end
				data.instance_variable_set(name, good) if good.length < list.length
			end
		end
		RetrodexSource.log("Rejuvenation: moves that do not exist left out: #{gone.uniq.join(', ')}") unless gone.empty?
	rescue StandardError => e
		RetrodexSource.log("Rejuvenation: lists of moves not checked: #{e.class}: #{e.message}")
	end

	def self.each_mon_data(species)
		species.each_value do |mon|
			next unless mon.respond_to?(:pokemonData) && mon.pokemonData.respond_to?(:each_value)
			mon.pokemonData.each_value do |data|
				yield data
				other = data.instance_variable_get(:@genderDifferences)
				other.each_value { |d| yield d } if other.is_a?(Hash)
			end
		end
	end

	def self.free_strips
		return unless defined?(::Gen5AnimStreifen) && defined?(::BitmapWrapper) && !(::Gen5AnimStreifen < Strips)
		::Gen5AnimStreifen.prepend(Strips)
		RetrodexSource.log('Rejuvenation: animated sprites let go of their pictures')
	end

	# The followers mod keeps the player's place for itself, even with nobody
	# behind: an event that goes through everything, or that is not seen, could
	# not step there any more, and what waits for it never went on.
	module Passing
		class << self; attr_accessor :game; end
		def passableEx?(*a)
			return super unless Passing.game && !equal?($game_player) && (through || character_name == '')
			Passing.game.bind_call(self, *a)
		end
	end

	def self.free_events
		return unless defined?(::PokemonFollowersGameCharacterPatch) && !(::Game_Character < Passing)
		game = ::Game_Character.instance_method(:passableEx?)
		game = game.super_method while game && game.owner != ::Game_Character
		return unless game
		Passing.game = game
		::Game_Character.prepend(Passing)
		RetrodexSource.log('Rejuvenation: events step on the player again with the followers mod')
	end

	def self.run
		return unless game?
		Input.singleton_class.prepend(Buttons)
		{
			'Updater.rb' => [['no update of its own', UPDATER]],
			'PBIntl.rb' => [['no translation of a missing text', TEXT_KEY]],
			'UI.rb' => [['quests', QUESTS]],
			'Quest.rb' => [['notices of a quest', QUEST_NOTICES]],
			'RiftDex.rb' => [['texts of the RiftDex', RIFT]],
			'CustomDataObjects.rb' => [['names of the statuses in a blessing', STATUS_NAMES], ['words of a blessing', JOINED]],
			'VoltorbFlip.rb' => [['words of Voltorb Flip', COINS]],
			'TimeWeather.rb' => [['a new forecast', FORECAST]],
			'DrawText.rb' => [['texts longer than their box', [], DRAW_TEXT]],
			'Mart.rb' => [['descriptions of the items (shop)', [], MART_TEXT]],
			'PokedexAdvanced.rb' => [['rows of the Pokedex data', [], DEX_PAGE]],
			'Summary.rb' => [['words about a Pokemon', ORIGIN], ['page of the ability', ABILITY_PAGE]],
			'PurifyChamber.rb' => [['words', PURIFY]],
			'MoveTutor.rb' => [['a move to pay for', TUTOR]],
			'DataObjects.rb' => [['name of a currency', CURRENCY]],
			'Battle.rb' => [['words of trainers and bosses', SPEAK]],
			'PokemonBossBattle.rb' => [['words of a boss at the start', BOSS]],
			'Scene_Map.rb' => [['X/START menu, L quick save, R items', SCENE_MAP]],
			'Walk_Run.rb' => [['hold B to run', RUN]],
			'Overrides.rb' => [['hold B to run (speed)', RUN]],
			'Battle_Scene.rb' => [['article joined to the word before', MESSAGE], ['Field Notes on SELECT', NOTES], ['battle log with Y held', BATTLE_LOG], ['charge of a special move', CHARGE]],
			'Battle_Inspect.rb' => [['Field Notes on SELECT, log with Y held (inspect)', INSPECT]],
			'BlessingsOverlay.rb' => [['blessings on X/START in battle', BLESSINGS]],
			'Messages.rb' => [['message log with Y held', MESSAGES], ['choices in a message', CHOICES]],
			'Bag.rb' => [['Y moves, SELECT sorts', BAG], ['descriptions of the items', [], BAG_TEXT]],
			'Party.rb' => [['Y summary', PARTY]],
			'ScriptLoader.rb' => [['mods beside the game', LOOSE_MODS]],
			'DependentEvents.rb' => [['companions on the edge of a map', EDGE]],
			'Load.rb' => [['title menu', LOAD], ['kinds of save', SAVES], ['companions of a mod', FOLLOWERS]],
			'Battler.rb' => [['name of an ice', ICE]],
			'Battle_Effects.rb' => [['a stat that goes up or down', STATS], ['why a stat changes', CAUSE]],
			'Achievements.rb' => [['words of the achievements', ACHIEVEMENTS, ACHIEVEMENTS_MORE]],
			'RegionMap.rb' => [['name of the region', REGION]],
			'ReadyMenu.rb' => [['a field move from the quick menu', READY]],
			'ClientData.rb' => [['language at the first start', CLIENT]],
			'Options.rb' => [['no Portable Mode', OPTIONS], ['no Autorunning', OPTIONS_RUN], ['no Update Prompts', OPTIONS_UPDATES]],
		}.each { |file, groups| groups.each { |what, changes, more| RetrodexSource.patch_file(file, "Rejuvenation: #{what}", changes, more) } }
		RetrodexSource.patch_file('Controls.rb', 'Rejuvenation: phone controls page', [], CONTROLS)
		RetrodexSource.patch_file('Game_System.rb', 'Rejuvenation: sounds that changed name', [], GAME_SYSTEM)
		RetrodexSource.patch_file('CacheAddOn.rb', 'Rejuvenation: script mods', [], "\nCache_Game.prepend(RetrodexRejuv::Mods)\n")
		RetrodexSource.on_load_data(/Map001\.rxdata\z/i) do |map|
			RetrodexSource.log(fix_intro(map) ? 'Rejuvenation: opening choice is now Phone controls' : 'Rejuvenation: opening choice differs, left as it is')
		end
		RetrodexSource.on_load_data(/Map535\.rxdata\z/i) { |map| fix_octal(map) }
		RetrodexRejuvArt.run
		RetrodexRejuvBars.run
		RetrodexRejuvTitles.run
		RetrodexRejuvPages.run
		RetrodexKeyTexts.extra = ->(key, text) { italian? && RetrodexRejuvWords.same?(key, text) ? RetrodexRejuvWords.find(key) || text : in_two_lines(RetrodexRejuvWords.right(key, text)) }
		RetrodexSource.log('Rejuvenation: phone buttons ready, Y = turbo')
	rescue Exception => e
		RetrodexSource.log("Rejuvenation controls not set: #{e.class}: #{e.message}")
	end
end
# The pictures of Rejuvenation that have words in them, in Italian (only with the
# Italian patch): the player's own picture, with the words painted over by the
# pixels around them and written again. A picture that is not the one we know
# (LOOK: the brightness of some of its pixels) is left as it is.
module RetrodexRejuvArt
	PAPER = Color.new(255, 255, 255)
	SKY = Color.new(74, 168, 232)
	ORANGE = Color.new(255, 145, 77)
	LIME = Color.new(206, 252, 130)
	AQUA = Color.new(140, 238, 234)
	DIM_BLUE = Color.new(8, 20, 62)
	DIM_RED = Color.new(48, 16, 16)
	SHADE = Color.new(0, 0, 0, 110)
	GRID = [16, 12].freeze
	LOOK = {
		'karrinadecision_1' => '00000000000000000000000000000000000606604b60e000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000',
		'karrinadecision_2' => '0000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000060ee0e000e600000000000000000000000000000000000000000000000000',
		'rylanddecision_1' => '0000000000000000000989010eb04000eeeeeeeeeeeeeeee000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000',
		'rylanddecision_2' => '000000000000000000000000000000000000000000000000000000000000000000000000000000000000600000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000',
		'rylanddecision_3' => '000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000004045400e4204b0eeeeeeeeeeeeeeee0000000000000000',
		'v10choice' => '147144034a80aa03cc517a220baa6a04146036013de88a0578742f220f998aa00077444005e714567a608244e539366023279912501606462222fe640643333625283785306033e12222b282562233334445825634133333ffff8feafff9ff3f',
		'v14choice_1' => '8abccddddddccba8bcd44ee5eeeeedc365a7aa5b75a5aa592aa47ac52aa37ac535a3365a35a3355abca9baccabedd3babbb78fbca8e87fffddcccadedd144acdedeeeefefeeeeefd78eeee8989eeee88bccdddddddddddcb34b77a6645b77954',
		'v14choice2_1' => '0000000000000000000000000000000000000000000000000c4000d000f0ff0000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000',
		'pathways_2' => '00000000000000000fe9f0ffff0fffe00000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000',
		'questcomplete_2' => '0000000000000000000000000000000000000000000000000000000000000000000000000000000000080006000b0000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000',
		'v13monitor3' => '44444444444444449999c99c999999999999c99cc99999994444444444444444444444444444444499999999c9999999999c9ccc99c9c9994444444444444444444444444444444499999c999999999999999999999c99999999999999999999',
		'v13monitor4' => '44444444444444449999c99c999999999999c99cc99999994444444444444444444444444444444499999999c9999999999c9ccc99c9c9994444444444444444444444444444444499999c999999999999999999999c99999999999999999999',
		'v13monitor5' => '44444444444444449999c99c999999999999c99cc99999994444444444444444444444444444444499999999c9999949999c9ccc99c9c9494444444444444444444444444444444499999c999999999999999999999c99999999999999999999',
		'v13monitor6' => '44444444444444449999c99c999999999999c99cc99999994444444444444444444444444444444499999999c9999999999c9ccc99c9c9994444444444444444444444444444444499999c999999999999999999999c99999999999999999999',
		'v13monitor7' => '44444444444444444444444444444444444444444444444444444444444444444444444444444444999999c9c99c9999999999999999999999999999999999994444444444444444444499944999444444444444444444449999999999999999',
		'v13monitor8' => '444444444444444444444444444444444444444444444444444994444444444444444444444444444444444444444444444444444444444449999444944494444449944944444444494949444449944449994944994444449999999999999999',
		'battle/battlecommandbuttons' => '6650ff66761411674006ff0491f41ff977476776f775177f6646666677766777000000007ff66ff700000000f00ff00f000000000aa00aa034433433a33aa33a434444334344443434000043533553355430f44346551564ec00edce43000034',
		'battle/battlemegaevo' => '00000000000000000072755bb5502000000557c7c195300009739f71f11333300777b4b11c7a7700072775111557120000000000000000000660aaabbc84060050bca8c7b188c550668881764c988566b9bbb9b33db9bbb607777c911ac77740',
		'battle/battlezmove' => '00000000000000000072755bb55020000005579dd795300009739fd1f11333300777b791197a7700072775757757120000000000000000000990c99ccb890900609bc88cc889b660998886ccc6688699cb99779cc77799c90666694766966650',
		'difficulty_1' => '000000000000000000000000000000000000000000000000111122222222111111233333233321111112344444432111411112122121111111233444444332111123111241113211111111111111121122222222222222220000000000000000',
		'difficulty_2' => '000000000000000000000000000000000000000000000000134649998896643113dafb9a889885311357899999987531411112122121111111233444444332111123111241113211111111111111121122222222222222220000000000000000',
		'difficulty_3' => '00000000000000000000000000000000000000000000000011112222222211111123333323332111111234444443211141111212212111111346e699898f6431235678f99987653224d678869a78854222222222222222220000000000000000',
		'contentwarning' => '0000990099090000000000999309000000c000111160c000111123333332111111231555ff51371122345c77776653215358787777765432234567777763543212e3af11f254f3d1100222111112221122222222222222220000000000000000',
	}.freeze

	# How bright some pixels are, 0 to f (0 where there is nothing).
	def self.look(b)
		GRID[1].times.map do |j|
			GRID[0].times.map do |i|
				c = b.get_pixel(b.width * (2 * i + 1) / (2 * GRID[0]), b.height * (2 * j + 1) / (2 * GRID[1]))
				((c.red + c.green + c.blue) / 48 * c.alpha / 255).to_i.clamp(0, 15).to_s(16)
			end.join
		end.join
	end

	def self.known?(b, name)
		seen = look(b)
		seen.length == LOOK[name].to_s.length && seen.each_char.zip(LOOK[name].each_char).count { |a, z| (a.hex - z.hex).abs > 1 } <= 3
	end

	def self.draw(b, name)
		return unless (name =~ /mega|zmove/ ? !RetrodexControls.keyboard? : RetrodexRejuv.italian?)
		return unless known?(b, name)
		DRAW[name].call(b)
	end

	def self.run
		RetrodexControls.modify_picture(PICTURES) { |b, name| draw(b, name.downcase.tr('\\\\', '/')) }
	end

	# The rows above and below the words, one fading into the other.
	def self.cover(b, x, y, w, h)
		above = Bitmap.new(w, 1)
		below = Bitmap.new(w, 1)
		above.blt(0, 0, b, Rect.new(x, y - 1, w, 1))
		below.blt(0, 0, b, Rect.new(x, y + h, w, 1))
		h.times do |i|
			b.blt(x, y + i, above, above.rect)
			b.blt(x, y + i, below, below.rect, 255 * (i + 1) / (h + 1))
		end
		above.dispose
		below.dispose
	end

	# Lines of words, with clean rows of the picture between them.
	def self.wipe(b, x, w, *rows)
		rows.each_cons(2) { |a, z| cover(b, x, a + 1, w, z - a - 1) }
	end

	# Words in the engine's own letters, narrowed and thickened like the ones of
	# the game's pictures: drawn twice as big, then reduced. Middle at cx, cy.
	def self.sign(b, str, cx, cy, size, color, max: 480, shade: SHADE, narrow: 0.86, align: 1)
		big = Bitmap.new(8, 8)
		big.font.name = 'Arial'
		big.font.bold = false
		big.font.size = size * 2
		wide = big.text_size(str).width + 12
		font = big.font.dup
		big.dispose
		tall = size * 3
		w = (wide / 2.0 * narrow).ceil
		w = max if w > max
		big = Bitmap.new(wide, tall)
		big.font = font
		clear = color.dup
		clear.alpha = 0
		big.fill_rect(big.rect, clear)
		ink = ->(c, dx, dy) { big.font.color = c; [0, 1, 2].each { |k| big.draw_text(4 + k + dx, dy, wide, tall, str) } }
		x = align == 0 ? cx : cx - w / 2
		to = Rect.new(x, cy - tall / 4 + size / 8, w, tall / 2)
		if shade
			ink[shade, 1, 3]
			b.stretch_blt(to, big, big.rect)
			big.fill_rect(big.rect, clear)
		end
		ink[color, 0, 0]
		b.stretch_blt(to, big, big.rect)
		big.dispose
	end

	# A line in the game's letters, in pieces of different colours.
	def self.line(b, pieces, cx, y, size, max: 480, shade: SHADE, bottom: 1000)
		b.font.name = 'PokemonEmerald'
		b.font.bold = false
		b.font.size = size
		all = pieces.map(&:first).join
		b.font.size = (size -= 1) while size > 16 && b.text_size(all).width > max
		x = cx - b.text_size(all).width / 2
		done = +''
		pieces.each do |str, color|
			left = x + b.text_size(done).width
			wide = b.text_size(str).width + 8
			[[shade, size / 20, size / 12], [color, 0, 0]].each do |ink, dx, dy|
				next unless ink
				word = Bitmap.new(wide, 48)
				word.font = b.font
				word.font.color = ink
				word.draw_text(0, 0, wide, 48, str)
				b.blt(left + dx, y + dy, word, Rect.new(0, 0, wide, [48, bottom - y - dy].min))
				word.dispose
			end
			done << str
		end
	end

	def self.difficulty(b, chosen)
		cover(b, 18, 16, 476, 38)
		sign(b, "SCEGLI LA DIFFICOLT\u00c0.", 256, 34, 30, PAPER, max: 460)
		if chosen == 2
			cover(b, 30, 90, 452, 112)
			sign(b, "MODALIT\u00c0 STORIA", 256, 110, 38, PAPER)
			line(b, [["Per chi vuole godersi la storia senza troppe", PAPER]], 256, 126, 27, max: 440)
			line(b, [["difficolt\u00e0. ", PAPER], ["Squadre pi\u00f9 facili ed effetti", LIME]], 256, 149, 27, max: 440)
			line(b, [["dei Campi di Lotta dimezzati.", LIME]], 256, 172, 27, max: 440)
		else
			cover(b, 140, 128, 232, 44)
			sign(b, "MODALIT\u00c0 STORIA", 256, 149, 31, DIM_BLUE, shade: nil)
		end
		if chosen == 3
			wipe(b, 40, 432, 223, 265, 292, 313)
			sign(b, "MODALIT\u00c0 CLASSICA", 256, 246, 38, PAPER)
			line(b, [["L'esperienza originale di Rejuvenation!", PAPER]], 256, 263, 27, max: 440)
			line(b, [["Squadre ed effetti dei Campi di Lotta", AQUA]], 256, 284, 27, max: 440)
			line(b, [["a piena potenza.", AQUA]], 256, 304, 27, max: 440)
		else
			cover(b, 130, 243, 252, 38)
			sign(b, "MODALIT\u00c0 CLASSICA", 256, 263, 31, DIM_RED, shade: nil)
		end
	end

	def self.warning(b)
		cover(b, 130, 10, 252, 48)
		sign(b, 'ATTENZIONE!', 256, 34, 42, ORANGE)
		cover(b, 70, 76, 372, 32)
		sign(b, 'Questo gioco contiene:', 256, 90, 24, PAPER)
		wipe(b, 60, 156, 131, 147, 166, 186, 203, 224)
		sign(b, 'SPESSO:', 139, 139, 16, ORANGE)
		['Umorismo per adulti', 'Linguaggio forte', 'Scherzi e dispetti', 'Orrore psicologico'].each_with_index { |s, i| sign(b, s, 139, 157 + 18 * i, 15, PAPER, max: 170) }
		wipe(b, 250, 208, 120, 134, 155, 172, 189, 208, 228, 247)
		sign(b, 'RARAMENTE:', 353, 127, 16, SKY)
		['Lampi di luce/vista affaticata', 'Suoni e movimenti improvvisi', 'Violenza lieve', 'Sangue animato', 'Riferimenti a droghe', "Irrealt\u00e0"].each_with_index { |s, i| sign(b, s, 353, 145 + 18 * i, 15, PAPER, max: 236) }
		wipe(b, 30, 452, 257, 283, 313, 337)
		['Tienine conto se sei sensibile a uno di questi', "argomenti o se ti turbi facilmente. Si consiglia", "la visione a un pubblico consapevole."].each_with_index { |s, i| sign(b, s, 256, 269 + 27 * i, 22, PAPER, max: 452) }
	end

	# A choice on a picture that has nothing else but a line under it.
	def self.choice(b, str, y, h, size)
		b.fill_rect(0, y, 512, h, Color.new(0, 0, 0, 0))
		line(b, [[str, Color.new(232, 232, 232)]], 256, y + h / 2 - 24, size, max: 480, shade: Color.new(144, 141, 146), bottom: y + h)
	end

	GREY = Color.new(148, 148, 148)
	PALE = Color.new(201, 201, 201)

	# The marks beside the chosen line (star and bar) stay where they are.
	def self.monitor(b)
		[[138, 46, 232, 38, 'Analizza paziente', 264], [84, 170, 362, 47, 'Invia la cura', 356], [104, 297, 306, 45, "Drena l'Archetipo", 302]].each do |x, y, w, h, str, max|
			b.fill_rect(x, y, w, h, GREY)
			line(b, [[str, PALE]], 256, y + h / 2 - 25, 44, max: max, shade: nil)
		end
	end

	def self.drain(b)
		b.fill_rect(0, 152, 512, 84, GREY)
		line(b, [["DRENARE L'ARCHETIPO?", PALE]], 256, 146, 44, max: 460, shade: nil)
		line(b, [["[L'effetto dell'Archetipo non sar\u00e0 rimosso.]", PALE]], 256, 190, 27, max: 480, shade: nil)
		[[124, 'Conferma', 172], [286, 'Annulla', 335]].each do |x, str, cx|
			b.fill_rect(x, 278, 98, 34, GREY)
			line(b, [[str, PALE]], cx, 277, 27, max: 98, shade: nil)
		end
	end

	def self.patient(b)
		['Paziente n. 073', 'Genere: Femmina', "Et\u00e0 esistenziale: 75", "Et\u00e0 effettiva: 18", "Stato dell'anima: ERRORE",
		 "Lettura dell'Archetipo: ERRORE", 'Diagnosi: Sindrome della Genesi rilevata.', "La paziente \u00e8 asintomatica.",
		 "Cedimento fisico rilevato in pi\u00f9 zone.", 'Recarsi subito nella capsula di cura.'].zip([22, 50, 76, 102, 146, 178, 224, 256, 288, 320]) do |str, y|
			cover(b, 16, y, 474, 22)
			b.font.name = 'PokemonEmerald'
			b.font.size = 27
			b.font.color = GREY
			b.draw_text(20, y - 9, 470, 48, str)
		end
	end

	# The letters of the battle buttons, in squares of two pixels.
	LETTERS = {
		'A' => %w[.##. #..# #..# #### #..# #..# #..# #..#], 'B' => %w[###. #..# #..# ###. #..# #..# #..# ###.],
		'D' => %w[###. #..# #..# #..# #..# #..# #..# ###.], 'P' => %w[###. #..# #..# ###. #... #... #... #...],
		'.' => %w[. . . . . . . #], 'Q' => %w[.##. #..# #..# #..# #..# #..# #.## .###], 'V' => %w[#..# #..# #..# #..# #..# #..# .##. .##.], 'C' => %w[.##. #..# #... #... #... #... #..# .##.],
		'E' => %w[#### #... #... ###. #... #... #... ####], 'F' => %w[#### #... #... ###. #... #... #... #...],
		'G' => %w[.##. #..# #... #... #.## #..# #..# .##.], 'H' => %w[#..# #..# #..# #### #..# #..# #..# #..#],
		'I' => %w[### .#. .#. .#. .#. .#. .#. ###], 'L' => %w[#... #... #... #... #... #... #... ####],
		'M' => %w[#...# ##.## ##.## #.#.# #.#.# #...# #...# #...#], 'N' => %w[#..# ##.# ##.# ##.# #.## #.## #.## #..#],
		'O' => %w[.##. #..# #..# #..# #..# #..# #..# .##.], 'R' => %w[###. #..# #..# ###. #.#. #..# #..# #..#],
		'S' => %w[.### #... #... .##. ...# ...# ...# ###.], 'T' => %w[### .#. .#. .#. .#. .#. .#. .#.],
		'U' => %w[#..# #..# #..# #..# #..# #..# #..# .##.], 'Z' => %w[#### ...# ..#. ..#. .#.. .#.. #... ####],
	}.freeze

	def self.squares(b, str, cx, y, ink, edge)
		x = cx - (str.chars.sum { |c| LETTERS[c][0].length + 2 } - 2)
		spots = []
		str.each_char do |c|
			LETTERS[c].each_with_index { |row, j| row.each_char.with_index { |p, i| spots << [x + i * 2, y + j * 2] if p == '#' } }
			x += (LETTERS[c][0].length + 2) * 2
		end
		spots.each { |a, o| b.fill_rect(a - 2, o - 2, 6, 6, edge) }
		spots.each { |a, o| b.fill_rect(a, o, 2, 2, ink) }
	end

	# Row of the picture => word, and how wide the word that was there is.
	COMMANDS = { 0 => ['LOTTA', 64], 2 => ['ZAINO', 44], 3 => ['FUGA', 44], 4 => ['CHIAMA', 60], 6 => ['ROCCIA', 60],
		7 => ['ESCA', 56], 9 => ['FUGA', 44], 10 => ['ALLEATI', 84] }.freeze

	def self.commands(b)
		COMMANDS.each do |row, (str, w)|
			[[62, 16, Color.new(0, 0, 0)], [192, 12, Color.new(75, 4, 2)]].each do |cx, y, edge|
				y = 16 if row == 10
				edge = Color.new(24, 24, 32) if row == 10
				cover(b, cx - w / 2 - 2, row * 46 + y - 3, w + 4, row == 10 ? 26 : 22)
				squares(b, str, cx, row * 46 + y, PAPER, edge)
			end
		end
	end

	DRAW = {
		'karrinadecision_1' => ->(b) { choice(b, 'Ferma Karrina', 54, 40, 44) },
		'karrinadecision_2' => ->(b) { choice(b, 'Lascia attaccare Karrina', 246, 40, 44) },
		'rylanddecision_1' => ->(b) { choice(b, 'Sacrificali tutti', 32, 46, 44) },
		'rylanddecision_2' => ->(b) { choice(b, 'Salva Ryland', 166, 46, 44) },
		'rylanddecision_3' => ->(b) { choice(b, 'Aspetta una telefonata', 290, 42, 44) },
		'v10choice' => lambda { |b|
			cover(b, 0, 344, 242, 29)
			sign(b, 'Abbandonali', 121, 357, 31, PAPER, max: 232, shade: Color.new(0, 0, 0))
			cover(b, 264, 344, 246, 29)
			sign(b, 'Consegnalo', 387, 357, 31, PAPER, max: 240, shade: Color.new(0, 0, 0))
		},
		'v14choice_1' => lambda { |b|
			clean = Bitmap.new('Graphics/Pictures/v14Choice')
			b.blt(0, 150, clean, Rect.new(0, 150, 512, 90))
			clean.dispose
			sign(b, 'Lascia fare', 124, 192, 48, PAPER, max: 232, shade: Color.new(0, 0, 0, 160))
			sign(b, 'Intercetta', 388, 192, 48, PAPER, max: 232, shade: Color.new(0, 0, 0, 160))
		},
		'v14choice2_1' => lambda { |b|
			b.clear
			sign(b, 'ARRENDITI', 125, 108, 34, PAPER, max: 220, shade: Color.new(0, 0, 0, 160))
			sign(b, 'REAGISCI', 385, 108, 34, PAPER, max: 220, shade: Color.new(0, 0, 0, 160))
		},
		'pathways_2' => lambda { |b|
			b.clear
			[98, 258, 418].each_with_index { |x, i| sign(b, "Via #{i + 1}", x, 44, 30, PAPER, shade: Color.new(0, 0, 0, 160)) }
		},
		'questcomplete_2' => ->(b) { b.clear; sign(b, 'Missione completata!', 256, 166, 40, PAPER, max: 480) },
		'v13monitor3' => ->(b) { monitor(b) },
		'v13monitor4' => ->(b) { monitor(b) },
		'v13monitor5' => ->(b) { monitor(b) },
		'v13monitor6' => ->(b) { monitor(b) },
		'v13monitor7' => ->(b) { drain(b) },
		'v13monitor8' => ->(b) { patient(b) },
		'battle/battlecommandbuttons' => ->(b) { commands(b) },
		# The button of the phone in place of the key, in any language.
		'battle/battlemegaevo' => ->(b) { RetrodexControls.pill(b, 26, 14, 44, 20, 'SELECT', 'SEL') },
		'battle/battlezmove' => ->(b) { RetrodexControls.pill(b, 26, 14, 44, 20, 'SELECT', 'SEL') },
		'difficulty_1' => ->(b) { difficulty(b, 1) },
		'difficulty_2' => ->(b) { difficulty(b, 2) },
		'difficulty_3' => ->(b) { difficulty(b, 3) },
		'contentwarning' => ->(b) { warning(b) },
	}.freeze
	PICTURES = %r{\AGraphics[/\\]Pictures[/\\](#{DRAW.keys.join('|')})(?:\.png)?\z}i
end

# Pokemon Rejuvenation: the words in the bars, types and statuses of the menus,
# all made of squares of two pixels. A word is touched only when it is seen
# where it was in the game's own pictures.
module RetrodexRejuvBars
	# Rows of a letter, one figure each in base 32; the first one is its width.
	BAR = { 'A' => '4f9f99', 'B' => '4e9e9e', 'C' => '4f888f', 'D' => '4e999e', 'E' => '4f8e8f', 'G' => '4f8b9f', 'I' => '111111', 'L' => '48888f',
		'M' => '5rllhh', 'N' => '5hpljh', 'O' => '4f999f', 'P' => '4f9f88', 'R' => '4f9ea9', 'S' => '4f8f1f', 'T' => '5v4444', 'V' => '5hhha4', 'X' => '5ha4ah' }.freeze
	TINY = { 'A' => '3755755', 'B' => '3656556', 'C' => '3744447', 'D' => '3655556', 'E' => '3744647', 'F' => '3744644', 'G' => '3744557', 'H' => '3555755',
		'I' => '1111111', 'L' => '3444447', 'M' => '3577555', 'N' => '3755555', 'O' => '3755557', 'P' => '3755744', 'Q' => '3755571', 'R' => '3755665', 'S' => '3744316',
		'T' => '3722222', 'U' => '3555557', 'V' => '3555552', 'X' => '3552255', 'Y' => '3555222', 'Z' => '3711247', ':' => '1010010', '.' => '1000001', '-' => '3000700',
		'/' => '3112244', ' ' => '1000000', '+' => '3022720', "'" => '1111000' }.freeze
	WHITE = Color.new(248, 248, 248)
	DARK = Color.new(61, 23, 25)
	EXIT = ['#####.#...#.#.#####', '#......#.#..#...#..'].freeze
	BACK = ['#####...####...#####.##..##', '######.######.######.##.###'].freeze
	HP = ['#..#.###.', '####.#..#', '#..#.####', '#..#.#...'].freeze
	QUEUE = ['#####', '#...#', '#...#'].freeze
	TYPES = { 'normal' => 'NORMALE', 'fighting' => 'LOTTA', 'flying' => 'VOLANTE', 'poison' => 'VELENO', 'ground' => 'TERRA', 'rock' => 'ROCCIA',
		'bug' => 'COLEOTT.', 'ghost' => 'SPETTRO', 'steel' => 'ACCIAIO', 'fire' => 'FUOCO', 'water' => 'ACQUA', 'grass' => 'ERBA', 'electric' => 'ELETTRO',
		'psychic' => 'PSICO', 'ice' => 'GHIACCIO', 'dragon' => 'DRAGO', 'dark' => 'BUIO', 'fairy' => 'FOLLETTO', 'shadow' => 'OMBRA' }.freeze
	SHORT = { 'ELETTRO' => 'ELETT.', 'SPETTRO' => 'SPETT.', 'GHIACCIO' => 'GHIACC.', 'FOLLETTO' => 'FOLL.' }.freeze
	STATUSES = { 'burn' => 'SCT', 'fainted' => 'ESA', 'frozen' => 'CGL', 'poison' => 'AVV', 'sleep' => 'SON',
		'faint' => 'ESA', 'freeze' => 'CGL', 'poisonstatus' => 'AVV', 'nofreeze' => 'CGL', 'nosleep' => 'SON', 'allstat' => 'SCT' }.freeze
	# The words that were on each of them (see mask).
	SEEN = {
		'icons/typebug' => 'qor6oi', 'icons/typedark' => '1bqgbt8', 'icons/typedragon' => 'mba0er', 'icons/typeelectric' => 'udo0rp', 'icons/typefairy' => 'is6qg5',
		'icons/typefighting' => '12a57k7', 'icons/typefire' => '1wmdzll', 'icons/typeflying' => '1d56qnv', 'icons/typeghost' => '2vwv5f', 'icons/typegrass' => 'evo3td',
		'icons/typeground' => '1eea5fj', 'icons/typeice' => '1xwupq9', 'icons/typenormal' => '1iks7tw', 'icons/typepoison' => 'klc6h', 'icons/typepsychic' => 'r65xkh',
		'icons/typerock' => '71ipai', 'icons/typeshadow' => '11yc3vg', 'icons/typesteel' => '1je99in', 'icons/typewater' => '1crt7ap', 'pokedex/pokedexbug' => '7imris',
		'pokedex/pokedexdark' => 'q2ip99', 'pokedex/pokedexdragon' => '1wuusyy', 'pokedex/pokedexelectric' => '1bjdiwi', 'pokedex/pokedexfairy' => 'v85wrv', 'pokedex/pokedexfighting' => 'okhknu',
		'pokedex/pokedexfire' => '19y7jfe', 'pokedex/pokedexflying' => 'z9qil6', 'pokedex/pokedexghost' => '1vowcjk', 'pokedex/pokedexgrass' => '1d7dhin', 'pokedex/pokedexground' => 'qumo50',
		'pokedex/pokedexice' => 'pel409', 'pokedex/pokedexnormal' => 'k45cfg', 'pokedex/pokedexpoison' => '13uutbx', 'pokedex/pokedexpsychic' => '1b8kd2p', 'pokedex/pokedexrock' => 'sbpm12',
		'pokedex/pokedexshadow' => 'spj1pf', 'pokedex/pokedexsteel' => 'k8kab4', 'pokedex/pokedexwater' => '1vu7obi', 'riftdex/typedark' => 'uaiivb', 'riftdex/typedragon' => '76c7r9',
		'riftdex/typeelectric' => '1j9c33a', 'riftdex/typefairy' => '8pggc4', 'riftdex/typefighting' => 'ungdkj', 'riftdex/typefire' => '7o7xga', 'riftdex/typeghost' => '1n2566l',
		'riftdex/typegrass' => '1fuk4bz', 'riftdex/typeground' => 'ifvfcw', 'riftdex/typeice' => '1cv44uq', 'riftdex/typepoison' => 'g395za', 'riftdex/typepsychic' => '1f1axmy',
		'riftdex/typerock' => '7m0og4', 'riftdex/typesteel' => '1ezjkuy', 'riftdex/typewater' => 'xlyx4p', 'party/statusburn' => 'vtvaej', 'party/statusfainted' => 'uhau7q',
		'party/statusfrozen' => '4cwgkp', 'party/statuspoison' => 'ar6i2b', 'party/statussleep' => 'txh10p', 'battle/battlestatusesburn' => '1grq056', 'battle/battlestatusesdburn' => '67jim0',
		'battle/battlestatusesdfrozen' => 'n1nopi', 'battle/battlestatusesdpoison' => '1xb6frg', 'battle/battlestatusesdsleep' => '1kteuzh', 'battle/battlestatusesfrozen' => '1ugfnlu', 'battle/battlestatusespoison' => '1rk75om',
		'battle/battlestatusessleep' => 'v97nwh', 'icons/fieldburn' => '1snnwv1', 'icons/fieldfaint' => '1ntxq1e', 'icons/fieldfreeze' => '1cai2ph', 'icons/fieldpoisonstatus' => '1mrf55o',
		'icons/fieldsleep' => 'mv2fri', 'icons/fieldnofreeze' => 'g43w79', 'icons/fieldnosleep' => 's3f8uq', 'icons/fieldallstat' => '1wxf35b',
	}.freeze

	def self.rows(char, font)
		case font
		when :bar, :tiny, :short, :lean
			code = (font == :bar ? BAR : TINY)[char]
			w = code[0].to_i
			lines = code[1..].each_char.map { |c| c.to_i(32).to_s(2).rjust(w, '0').tr('01', '.#') }
			font == :short ? lines.values_at(0, 1, 3, 4, 5) : font == :lean ? lines.values_at(0, 1, 1, 2, 3, 4, 4, 5) : lines
		else
			lines = RetrodexRejuvArt::LETTERS[char]
			font == :low ? lines.values_at(0, 1, 3, 4, 6, 7) : lines
		end
	end

	def self.wide(str, font, gap: 1, bold: false)
		str.each_char.sum { |c| rows(c, font)[0].length + gap + (bold ? 1 : 0) } - gap
	end

	# align: 0 from x, 1 around x, 2 up to x. shade: right and below, like the game's.
	def self.write(b, str, x, y, ink, font, shade: nil, bold: false, gap: 1, align: 0)
		x -= wide(str, font, gap: gap, bold: bold) * align / 2 * 2
		spots = []
		str.each_char do |c|
			lines = rows(c, font)
			lines.each_with_index { |row, j| row.each_char.with_index { |p, i| spots << [x + i * 2, y + j * 2] if p == '#' } }
			x += (lines[0].length + gap + (bold ? 1 : 0)) * 2
		end
		w = bold ? 4 : 2
		spots.each { |a, o| b.fill_rect(a, o, w + 2, 4, shade) } if shade
		spots.each { |a, o| b.fill_rect(a, o, w, 2, ink) }
	end

	# Each row takes the colour it has at the column "from".
	def self.rub(b, x, y, w, h, from)
		h.times { |j| b.fill_rect(x, y + j, w, 1, b.get_pixel(from, y + j)) }
	end

	def self.lit?(b, x, y)
		c = b.get_pixel(x, y)
		c.alpha > 60 && c.red + c.green + c.blue > 560
	end

	def self.at?(b, x, y, lines, dark: false)
		return false if b.width < x + lines[0].length * 2 || b.height < y + lines.length * 2
		lines.each_with_index.all? { |row, j| row.each_char.with_index.all? { |p, i| lit?(b, x + i * 2, y + j * 2) == ((p == '#') ^ dark) } }
	end

	def self.mask(b)
		Zlib.crc32((0...b.height / 2).map { |j| (0...b.width / 2).map { |i| c = b.get_pixel(i * 2, j * 2); c.alpha > 60 && [c.red, c.green, c.blue].min > 239 ? '#' : '.' }.join }.join).to_s(36)
	end

	def self.type(b, name, word)
		big = name.include?('pokedex/')
		small = name.include?('riftdex/')
		big ? rub(b, 8, 6, 80, 20, 4) : small ? rub(b, 6, 6, 48, 14, 4) : rub(b, 2, 6, 60, 16, 0)
		grey = small ? nil : Color.new(120, 120, 116)
		word = SHORT.fetch(word, word) if small
		bold = big && wide(word, :tall, bold: true) <= 42
		font = wide(word, :tall, bold: bold) <= (big ? 42 : small ? 24 : 30) ? :tall : :lean
		write(b, word, b.width / 2, big ? 8 : small ? 5 : 6, WHITE, font, shade: grey, bold: bold, align: 1)
	end

	def self.status(b, name, word)
		if name.include?('battle/')
			ink = nil
			(0...16).step(2) { |j| (0...48).step(2) { |i| c = b.get_pixel(i, j); ink = c if c.alpha > 0 && (ink.nil? || c.alpha > ink.alpha) } }
			return unless ink
			b.fill_rect(b.rect, Color.new(255, 255, 255, 0))
			write(b, word, 24, 0, ink, :tall, gap: 2, align: 1)
		elsif name.include?('/fieldno')
			b.fill_rect(10, 10, 32, 12, b.get_pixel(8, 14))
			write(b, word, 26, 10, WHITE, :low, align: 1)
		elsif name.include?('/field')
			b.fill_rect(4, 2, 32, 12, b.get_pixel(2, 8))
			write(b, word, 20, 2, WHITE, :low, align: 1)
			return unless b.height == 32
			[['CGL', 0], ['AVV', 40]].each { |w, x| b.fill_rect(x + 4, 18, 32, 12, b.get_pixel(x + 2, 24)); write(b, w, x + 20, 18, WHITE, :low, align: 1) }
		else
			rub(b, 8, 2, 28, 12, 6)
			write(b, word, 22, 2, WHITE, :low, align: 1)
		end
	end

	def self.known(b, name)
		return unless RetrodexRejuv.italian?
		kind = name[/(?:type|pokedex|battlestatusesd?|icons\/field|status)([a-z]+)\z/, 1] or return
		return unless SEEN[name] && SEEN[name] == mask(b)
		name =~ /status|field/ ? status(b, name, STATUSES[kind]) : type(b, name, TYPES[kind])
	end

	# EXIT and its button, on every screen with the bar at the top.
	def self.leave(b)
		return unless at?(b, 424, 8, EXIT)
		if RetrodexRejuv.italian?
			rub(b, 420, 8, 44, 10, 418)
			write(b, 'ESCI', 462, 8, WHITE, :bar, align: 2)
		end
		return if RetrodexControls.keyboard?
		b.fill_rect(472, 6, 10, 14, b.get_pixel(476, 6))
		write(b, 'B', 474, 8, DARK, :bar)
	end

	def self.key(b, x, y, letter, paper, ink = DARK)
		b.fill_rect(x, y, 10, 10, paper)
		write(b, letter, x + (BAR[letter][0] == '4' ? 2 : 0), y, ink, :bar)
	end

	# The two buttons that change map, L and R.
	def self.sides(b, x, y)
		return unless at?(b, x, y, QUEUE, dark: true)
		return if RetrodexControls.keyboard?
		ink = b.get_pixel(x, y)
		paper = b.get_pixel(x + 10, y)
		[['L', x], ['R', x + 36]].each { |c, at| b.fill_rect(at, y, 10, 12, paper); write(b, c, at + 2, y, ink, :bar) }
	end

	def self.maps(b, left)
		seen = at?(b, left + 80, 8, ['##.##..###'])
		sides(b, left + 12, 8)
		return unless seen && RetrodexRejuv.italian?
		rub(b, left + 80, 8, 98, 10, left + 78)
		write(b, 'MAPPE', left + 80, 8, WHITE, :bar)
	end

	def self.dex(b)
		return unless at?(b, 176, 338, ['###.#.###'])
		italian = RetrodexRejuv.italian?
		phone = !RetrodexControls.keyboard?
		sides(b, 58, 344)
		return unless italian || phone
		rub(b, 172, 338, 98, 24, 170)
		pale = Color.new(223, 224, 225)
		write(b, "#{phone ? 'SEL' : 'A'}:A-Z", 176, 338, pale, :short)
		write(b, "#{phone ? 'Y' : 'S'}:#{italian ? 'NUMERO' : 'NUM.'}", 176, 352, pale, :short)
		if italian
			rub(b, 400, 344, 72, 10, 398)
			write(b, 'CERCA', 470, 344, pale, :bar, align: 2)
		end
		key(b, 486, 344, 'X', b.get_pixel(484, 350), Color.new(41, 45, 46)) if phone
	end

	# The notes of a field and of its overlay, one button to go from one to the other.
	def self.field(b, over)
		return unless at?(b, 396, 8, ['.....', '.###.'])
		if over && RetrodexRejuv.italian?
			rub(b, 336, 8, 52, 10, 330)
			write(b, 'CAMPO', 386, 8, WHITE, :bar, align: 2)
		end
		key(b, 396, 8, 'X', b.get_pixel(402, 6)) unless RetrodexControls.keyboard?
	end

	def self.sort(b)
		return unless at?(b, 4, 162, ['###.###.###.###', '#...#.#.#.#..#.'])
		italian = RetrodexRejuv.italian?
		phone = !RetrodexControls.keyboard?
		return unless italian || phone
		rub(b, 4, 160, 180, 14, 2)
		write(b, italian ? (phone ? 'ORDINA SEL:NOME/X:TIPO' : 'A:NOME/Z:TIPO/S:NUM.') : 'SORT: SEL:NAME/X:TYPE', 4, 162, WHITE, :tiny)
	end

	def self.heal(b)
		return unless at?(b, 14, 14, ['#..#', '####']) || at?(b, 124, 14, ['#...#'])
		if RetrodexRejuv.italian?
			rub(b, 14, 10, 84, 16, 12)
			RetrodexRejuvArt.line(b, [['Autocura', WHITE]], 56, 3, 27, max: 84, shade: Color.new(20, 20, 20), bottom: 28)
		end
		return if RetrodexControls.keyboard?
		b.fill_rect(118, 10, 16, 16, b.get_pixel(116, 8))
		write(b, 'L', 122, 10, WHITE, :tall)
	end

	def self.back(b)
		return unless at?(b, 440, 6, BACK)
		if RetrodexRejuv.italian?
			ink = b.get_pixel(440, 6)
			RetrodexRejuvArt.cover(b, 438, 5, 60, 18)
			write(b, 'ESCI', 440, 6, ink, :tall, bold: true)
		end
		return if RetrodexControls.keyboard?
		b.fill_rect(414, 8, 16, 16, b.get_pixel(422, 6))
		write(b, 'B', 418, 8, Color.new(56, 88, 152), :tall)
	end

	# HP and EXP beside a bar; paper is a place with nothing written.
	def self.points(b, x, y, seen, word, paper)
		return unless RetrodexRejuv.italian? && at?(b, x, y, seen)
		ink = b.get_pixel(x, y)
		w = seen[0].length * 2
		b.fill_rect(x, y, w, seen.length * 2, b.get_pixel(*paper))
		if seen.length == 4
			['####..###', '#..#.##..', '####...##', '#....###.'].each_with_index { |row, j| row.each_char.with_index { |p, i| b.fill_rect(x + i * 2, y + j * 2, 2, 2, ink) if p == '#' } }
		else
			write(b, word, x + w / 2, y, ink, :bar, gap: 2, align: 1)
		end
	end

	def self.card(b)
		return unless RetrodexRejuv.italian? && b.get_pixel(76, 36).alpha == 0 && b.get_pixel(66, 40).alpha == 0
		RetrodexRejuvArt.cover(b, 58, 32, 180, 28)
		write(b, 'TESSERA', 146, 36, Color.new(0, 0, 0, 0), :tall, shade: Color.new(40, 76, 168), bold: true, gap: 2, align: 1)
	end

	# The pictures below are drawn over only when they are the ones we know.
	SIGNS = {
		'storage/boxpartytab' => '1eew7tq', 'storage/boxsides' => 'bicftz', 'summary/summaryability' => 'kqjxqz', 'roulette/creditbox' => '1wykh70',
		'slot machine/bg' => '1bno2hn', 'slot machine/insert' => 'qorfot', 'slot machine/win' => '1ksflgw', 'slot machine/lose' => '50m08d',
		'riftdex/angelofdeath' => 'toil39', 'riftdex/chitwo' => '1jopso9', 'riftdex/dufaux' => 'lz4i96', 'riftdex/earthshatterer' => 'iy5ue', 'riftdex/kingsofapples' => '3j9u00',
		'riftdex/queennihilego' => '1bslpx7', 'riftdex/riftaelita' => '113q7qd', 'riftdex/riftcarnivine' => '1ufd9ds', 'riftdex/riftchandelure' => '1pce18i', 'riftdex/riftferrothorn' => '1yzw37e',
		'riftdex/riftgalvantula' => '1ihatkk', 'riftdex/riftgarbodor' => '1p5e24u', 'riftdex/riftgyarados' => 'wq1d4y', 'riftdex/rifthippowdon' => '1s99f2', 'riftdex/riftvolcanion' => 'p0kl66',
		'riftdex/rift' => '1rumjsc', 'riftdex/twindancers' => '1tat5f5', 'riftdex/nodata' => '405jlh', 'riftdex/angelofdeathnotes' => 'g16unk',
		'naming/namingmode' => 'coqihe', 'naming/namingcontrols' => 'emonic', 'voltorb flip/memo' => '11p5hb2', 'voltorb flip/boardbg' => '1hjsqb3', 'pokedex/pokedexmapfocus' => 'c6nqu',
		'blessingui/blessingoverlay' => '6m0q4j', 'gameover_3' => '3nswa6', 'runestory_8' => '14yyf3a', 'sakibrainstorming' => '15dq0pp', 'sakibrainstorming1' => 'eoj8lq',
	}.freeze

	# The cards of the RiftDex: ability (in one line or two), plates of the types.
	RIFTS = {
		'angelofdeath' => ['ESECUZIONE', 'BUIO', 'FOLLETTO'], 'chitwo' => ['ALI DELLA ROVINA', 'GHIACCIO', 'PSICO', 'ACQUA', 'LOTTA'],
		'dufaux' => ['MUTAMENTO|TEMPORALE', 'ELETTRO', 'FOLLETTO'], 'earthshatterer' => ['GUSCIOSCUDO|+ SILICOFORZA', 'TERRA', 'GHIACCIO', 'ERBA', 'FUOCO'],
		'kingsofapples' => ['UNA MELA MARCIA', 'VELENO', 'DRAGO'], 'queennihilego' => ['MAGICSCUDO'], 'riftaelita' => ['COLPO SICURO', 'ROCCIA', 'LOTTA'],
		'riftcarnivine' => ['MENTE LOCALE', 'ERBA', 'DRAGO'], 'riftchandelure' => ['TRACCIA', 'FUOCO'], 'riftferrothorn' => ['FORZABRUTA', 'FUOCO', 'ACCIAIO'],
		'riftgalvantula' => ['AGITAZIONE', 'VELENO', 'ELETTRO'], 'riftgarbodor' => ['VELENCURA', 'VELENO', 'BUIO'], 'riftgyarados' => ['PREPOTENZA', 'ACQUA', 'SPETTRO'],
		'rifthippowdon' => ['ACCUMULO', 'TERRA', 'VELENO'], 'riftvolcanion' => ['ASSORBACQUA', 'ACQUA', 'FUOCO'],
		'twindancers' => ['CORPOSGARGIANTE|+ SCROCCO', 'SPETTRO', 'LOTTA', 'ERBA', 'LOTTA'], 'rift' => [nil],
	}.freeze

	def self.rift(b, name)
		return unless RetrodexRejuv.italian?
		ability, *types = RIFTS[name]
		orange = Color.new(200, 125, 55)
		black = b.get_pixel(150, 232)
		b.fill_rect(152, 226, 40, 12, black)
		write(b, 'TIPO', 152, 228, orange, :short)
		b.fill_rect(28, 338, 120, 26, black)
		one, two = ability.to_s.split('|')
		write(b, "ABILITA'", 28, 340, orange, :short) unless two
		if two
			[one, two].each_with_index { |t, i| write(b, t, 28, 340 + i * 12, Color.new(252, 226, 131), :short) }
		elsif one
			write(b, one, wide(one, :short) > 54 ? 28 : 36, 352, Color.new(252, 226, 131), :short)
		end
		types.each_with_index do |word, i|
			plate = Bitmap.new(60, 26)
			plate.blt(0, 0, b, Rect.new(150, [242, 270, 308, 336][i], 60, 26))
			type(plate, 'riftdex/', word)
			b.fill_rect(150, [242, 270, 308, 336][i], 60, 26, black)
			b.blt(150, [242, 270, 308, 336][i], plate, plate.rect)
			plate.dispose
		end
	end

	def self.no_data(b)
		return unless RetrodexRejuv.italian?
		ink = b.get_pixel(56, 120)
		rub(b, 48, 114, 92, 14, 44)
		write(b, 'NESSUN DATO', 94, 116, ink, :short, align: 1)
	end

	def self.corrupted(b)
		return unless RetrodexRejuv.italian?
		b.fill_rect(148, 160, 208, 28, Color.new(0, 0, 0))
		write(b, 'DATI', 200, 166, WHITE, :tall, bold: true, gap: 2, align: 1)
		write(b, 'CORROTTI', 286, 166, WHITE, :tall, bold: true, gap: 2, align: 1)
	end

	# Words in the game's letters with an edge all around.
	def self.edged(b, str, cx, y, size, ink, edge, max: 480)
		[-2, 0, 2].product([-2, 0, 2]).each { |dx, dy| RetrodexRejuvArt.line(b, [[str, edge]], cx + dx, y + dy, size, max: max, shade: nil) unless dx == 0 && dy == 0 }
		RetrodexRejuvArt.line(b, [[str, ink]], cx, y, size, max: max, shade: nil)
	end

	# A name written letter by letter: the three pages of letters.
	def self.pages(b, x, y, step, ink, edge)
		%w[ABC abc 1!?].each_with_index do |word, i|
			b.fill_rect(x + i * step - 26, y, 52, 24, b.get_pixel(x + i * step - 26, y))
			edged(b, word, x + i * step, y - 2, 30, ink, edge, max: 60)
		end
	end

	def self.naming(b)
		phone = !RetrodexControls.keyboard?
		return unless RetrodexRejuv.italian? || phone
		pale = Color.new(240, 240, 224)
		[[124, 56, phone ? 'SELECT' : 'TASTO A'], [334, 64, phone ? 'B' : 'TASTO X'], [416, 64, phone ? 'Y' : 'TASTO S']].each do |cx, w, word|
			b.fill_rect(cx - w / 2, 4, w, 14, b.get_pixel(cx - w / 2, 4))
			word.length == 1 ? write(b, word, cx, 5, pale, :tiny, align: 1) : write(b, word, cx, 6, pale, :short, align: 1)
		end
		return unless RetrodexRejuv.italian?
		pages(b, 62, 34, 64, Color.new(200, 168, 64), Color.new(120, 120, 120))
		b.fill_rect(304, 34, 56, 24, b.get_pixel(304, 34))
		write(b, 'CANC', 333, 38, Color.new(224, 224, 224), :tall, shade: Color.new(120, 104, 160), bold: true, align: 1)
	end

	# Voltorb Flip: the notes and the way out, with the button of the phone.
	def self.memo(b, word, cx, y)
		b.fill_rect(cx - 44, y, 88, 26, b.get_pixel(cx - 46, y + 12))
		edged(b, word, cx, y - 4, 30, WHITE, Color.new(56, 56, 56), max: 84)
	end

	def self.flip(b)
		italian = RetrodexRejuv.italian?
		phone = !RetrodexControls.keyboard?
		return unless italian || phone
		memo(b, 'Apri', 64, 246) if italian
		dark = Color.new(56, 56, 56)
		if phone
			b.fill_rect(58, 218, 12, 12, dark)
			write(b, 'X', 61, 219, WHITE, :short)
		end
		rub(b, 24, 338, 82, 30, 16)
		edged(b, "#{phone ? 'B' : 'X'}:#{italian ? 'Esci' : 'Quit'}", 64, 338, 30, WHITE, dark, max: 84)
	end

	def self.focus(b)
		phone = !RetrodexControls.keyboard?
		pale = Color.new(223, 224, 225)
		clear = Color.new(255, 255, 255, 0)
		if RetrodexRejuv.italian?
			[[28, 'CERCA'], [106, 'TASSI']].each { |x, word| b.fill_rect(x, 6, 54, 14, clear); write(b, word, x, 8, pale, :bar) }
		end
		[[10, 'A'], [88, 'X']].each { |x, c| key(b, x, 8, c, WHITE) } if phone
	end

	def self.perk(b)
		return unless RetrodexRejuv.italian?
		24.times { |j| b.stretch_blt(Rect.new(2, 22 + j + 2, 372, 1), b, Rect.new(374, 22 + j + 2, 2, 1)) }
		RetrodexRejuvArt.sign(b, 'SCEGLI UN BONUS', 8, 36, 38, Color.new(255, 250, 224), max: 356, align: 0)
	end

	def self.over(b)
		return unless RetrodexRejuv.italian?
		b.fill_rect(212, 124, 88, 24, Color.new(255, 255, 255, 0))
		edged(b, 'Hai perso', 257, 118, 30, WHITE, Color.new(0, 0, 0), max: 100)
	end

	# A letter in a story.
	def self.letter(b)
		return unless RetrodexRejuv.italian?
		paper = b.get_pixel(256, 125)
		ink = Color.new(15, 16, 19)
		b.fill_rect(112, 58, 290, 50, paper)
		b.fill_rect(36, 128, 440, 146, paper)
		RetrodexRejuvArt.sign(b, 'A RUNE', 256, 84, 44, ink, shade: nil)
		['SE NON SMETTI DI INDAGARE SUL CASO', 'DEGLI STUDENTI SCOMPARSI, TI FAREMO', 'VIVERE UN INCUBO SENZA FINE.', 'SE TIENI ALLA TUA VITA', 'E A QUELLA DI HUEY, FERMATI.'].each_with_index do |str, i|
			RetrodexRejuvArt.sign(b, str, 256, 142 + i * 28 + (i > 2 ? 8 : 0), 31, ink, shade: nil, narrow: 0.64, max: 432)
		end
	end

	# The words of a guess, as the patch has them in what is said there.
	def self.guess(b, words)
		return unless RetrodexRejuv.italian?
		b.fill_rect(0, 160, 512, 58, Color.new(0, 0, 0))
		[[-3, [105, 42, 65, 255]], [0, [189, 76, 118, 255]]].each { |up, ink| RetrodexRejuvTitles.tilt(b, words, :c, 256, 190 + up, 42, 0, 496, ink) }
	end

	# The PC boxes and the ability page of a Pokemon.
	def self.boxes(b)
		return unless RetrodexRejuv.italian?
		rub(b, 238, 350, 74, 18, 230)
		rub(b, 406, 350, 62, 18, 400)
		ink = Color.new(248, 136, 48)
		write(b, 'SQUADRA', 274, 351, ink, :tall, bold: true, align: 1)
		write(b, 'ESCI', 437, 351, ink, :tall, bold: true, align: 1)
	end

	def self.party(b)
		return unless RetrodexRejuv.italian?
		rub(b, 54, 244, 64, 26, 44)
		RetrodexRejuvArt.squares(b, 'INDIETRO', 86, 249, WHITE, Color.new(40, 44, 48))
	end

	def self.ability(b)
		ink = b.get_pixel(416, 26)
		if RetrodexRejuv.italian?
			rub(b, 412, 22, 58, 18, 410)
			write(b, 'ESCI', 418, 23, ink, :tall, bold: true)
		end
		return if RetrodexControls.keyboard?
		rub(b, 388, 22, 22, 18, 410)
		write(b, 'B', 396, 23, ink, :tall, bold: true)
	end

	# The slot machine: its bar, its counters and the lights of its display.
	def self.slots(b)
		blue = b.get_pixel(280, 16)
		unless RetrodexControls.keyboard?
			[['A', 298], ['B', 418]].each { |c, x| b.fill_rect(x, 8, 16, 16, WHITE); write(b, c, x + 4, 8, blue, :tall) }
		end
		return unless RetrodexRejuv.italian?
		rub(b, 184, 6, 78, 20, 182)
		rub(b, 442, 6, 56, 20, 440)
		write(b, 'PUNTA', 186, 8, WHITE, :tall, bold: true)
		write(b, 'ESCI', 444, 8, WHITE, :tall, bold: true)
		rub(b, 370, 49, 50, 12, 364)
		rub(b, 446, 49, 54, 12, 440)
		write(b, 'CREDITI', 395, 50, WHITE, :bar, align: 1)
		write(b, 'PREMIO', 473, 50, WHITE, :bar, align: 1)
	end

	def self.lights(b, word, y, h, font, gap: 1)
		return unless RetrodexRejuv.italian?
		ink = Color.new(248, 184, 16)
		(b.width / 152).times do |n|
			b.fill_rect(n * 152 + 8, y, 136, h, Color.new(0, 0, 0))
			x = n * 152 + 76 - wide(word, font, gap: gap) * 3
			word.each_char do |c|
				lines = rows(c, font)
				lines.each_with_index { |row, j| row.each_char.with_index { |p, i| b.fill_rect(x + i * 6, y + j * 6, 4, 4, ink) if p == '#' } }
				x += (lines[0].length + gap) * 6
			end
		end
	end

	def self.credits(b)
		return unless RetrodexRejuv.italian?
		b.fill_rect(8, 8, 100, 20, b.get_pixel(12, 8))
		write(b, 'CREDITI', 58, 10, Color.new(248, 208, 24), :tall, shade: Color.new(48, 48, 40), bold: true, align: 1)
	end

	# The words that blink under the title, each row of its own grey.
	def self.start(b)
		return unless at?(b, 168, 0, ['######..######', '##...##.##...##'])
		return unless RetrodexRejuv.italian? || !RetrodexControls.keyboard?
		word = RetrodexRejuv.italian? ? "PREMI #{RetrodexControls.keyboard? ? 'INVIO' : 'A'}" : 'PRESS A'
		greys = 5.times.map { |j| b.get_pixel(170, j * 2) }
		b.fill_rect(b.rect, b.get_pixel(0, 0))
		x = 256 - word.each_char.sum { |c| c == ' ' ? 8 : (rows(c, :bar)[0].length + 1) * 4 } / 2 + 2
		word.each_char do |c|
			next x += 8 if c == ' '
			lines = rows(c, :bar)
			lines.each_with_index { |row, j| row.each_char.with_index { |p, i| b.fill_rect(x + i * 4, j * 2, 4, 2, greys[j]) if p == '#' } }
			x += (lines[0].length + 1) * 4
		end
	end

	OWN = {
		'titles/start' => ->(b) { start(b) },
		'storage/boxsides' => ->(b) { boxes(b) }, 'storage/boxpartytab' => ->(b) { party(b) }, 'summary/summaryability' => ->(b) { ability(b) },
		'slot machine/bg' => ->(b) { slots(b) }, 'slot machine/insert' => ->(b) { lights(b, 'PUNTA', 16, 28, :short, gap: 2) },
		'slot machine/lose' => ->(b) { lights(b, 'PERSO', 22, 52, :tall) }, 'slot machine/win' => ->(b) { lights(b, 'VINTO', 40, 46, :tall) },
		'roulette/creditbox' => ->(b) { credits(b) },
		'regionmap/mapoverlay' => ->(b) { maps(b, 224) }, 'regionmap/mapchangecontrols' => ->(b) { maps(b, 0) },
		'pokedex/pokedexbg' => ->(b) { dex(b) }, 'party/autohealicon' => ->(b) { heal(b) },
		'party/partyhp' => ->(b) { points(b, 8, 2, HP, 'PS', [14, 0]) }, 'party/partyhpfnt' => ->(b) { points(b, 8, 2, HP, 'PS', [14, 0]) },
		'summary/summary3' => ->(b) { points(b, 332, 108, ['##.##.#####', '##.##.##.##', '#####.#####'] + ['##.##.##...'] * 2, 'PS', [344, 106]) },
		'summary/summary4' => ->(b) { points(b, 332, 108, ['##.##.#####', '##.##.##.##', '#####.#####'] + ['##.##.##...'] * 2, 'PS', [344, 106]) },
		'summary/summary1' => ->(b) { points(b, 322, 370, ['#####.##.##.#####', '##....#####.##.##'] + ['####...###..#####', '##....#####.##...', '#####.##.##.##...'], 'ESP', [316, 370]) },
		'pokegear/barfield' => ->(b) { field(b, false) }, 'pokegear/baroverlay' => ->(b) { field(b, true) },
		'achievements/achievementsbg' => ->(b) { back(b) }, 'trainer card/trainercard' => ->(b) { card(b) },
		'riftdex/nodata' => ->(b) { no_data(b) }, 'riftdex/angelofdeathnotes' => ->(b) { corrupted(b) },
		'naming/namingmode' => ->(b) { pages(b, 30, 10, 60, Color.new(224, 224, 224), Color.new(168, 128, 24)) if RetrodexRejuv.italian? }, 'naming/namingcontrols' => ->(b) { naming(b) },
		'voltorb flip/memo' => ->(b) { memo(b, 'Chiudi', 54, 2) if RetrodexRejuv.italian? }, 'voltorb flip/boardbg' => ->(b) { flip(b) }, 'pokedex/pokedexmapfocus' => ->(b) { focus(b) },
		'blessingui/blessingoverlay' => ->(b) { perk(b) }, 'gameover_3' => ->(b) { over(b) }, 'runestory_8' => ->(b) { letter(b) },
		'sakibrainstorming' => ->(b) { guess(b, 'ROUND DI LOTTE') }, 'sakibrainstorming1' => ->(b) { guess(b, 'FORMICHE TURBATE') },
	}.merge(RIFTS.keys.to_h { |k| ["riftdex/#{k}", ->(b) { rift(b, k) }] }).freeze

	def self.draw(b, name)
		seen = SIGNS[name] && RetrodexRejuvTitles.code(b)
		leave(b) if b.width == 512
		return sort(b) if name.start_with?('bag/')
		return if SIGNS[name] != seen
		OWN[name] ? OWN[name].call(b) : known(b, name)
	end

	PICTURES = %r{\AGraphics[/\\](?:Pictures[/\\])?(Titles[/\\]start|Naming[/\\]naming(?:Mode|Controls)|Voltorb Flip[/\\](?:boardbg|memo)|BlessingUI[/\\]blessingOverlay|GameOver_3|RuneStory_8|SakiBrainStorming1?|Icons[/\\]field\w+|fieldapp|jukeboxbg|navbg|spicescentbg|Pokegear[/\\]TimeWeather[/\\]navbgtw|Bag[/\\]bagbg\d|Pokedex[/\\]\w+|Pokegear[/\\](?:pokegearbg|bar\w+)|RiftDex[/\\]\w+|RegionMap[/\\]map(?:overlay|ChangeControls)|Achievements[/\\]achievementsbg|Records(?: Tab)?[/\\]\w+|Party[/\\](?:autohealicon|partyHP\w*|status\w+)|Summary[/\\]summary(?:[134]|Ability)|Storage[/\\]box(?:sides|partytab)|Slot Machine[/\\](?:bg|insert|win|lose)|Roulette[/\\]creditbox|Battle[/\\]BattleStatuses\w+|Trainer Card[/\\]trainercard|Icons[/\\]type\w+)(?:\.png)?\z}i

	def self.run
		RetrodexControls.modify_picture(PICTURES) { |b, name| draw(b, name.downcase.tr('\\', '/')) }
	end
end
# Sentences that the Italian patch leaves in English. Each line is a code, made
# from the original sentence, and our Italian: the patch's own translation, when
# there is one, always comes first. Opened only by this game in Italian.
module RetrodexRejuvWords
	WORDS = <<'TEXT'.freeze
37lotlg481nt0 Seeeeeeeee
1yw14hapfgozj Mi sa che non posso fermarti.
05sl1rreevz9t Il mio vero io va mandato in onda!
0hh1gd5lhsrd4 Charlotte si arrabbier~e0 un sacco con me...
3vzwe01evqrdo Ah, a proposito, questo fine settimana non ci sono.
1fgeuqm57vao6 <char>EIZEN: Sconfitti entrambi in una sola lotta? Oh, ci sai proprio fare...
0ek5fqb2kf16o Ahah! Una ~e8 andata, poco ma sicuro... Ma riuscirai a sopportare la sofferenza delle mie sorelle?
2uan5pese4aft Sei proprio una gran rottura di scatole!
1qrgj8mtnly8z Ragazzini terribili...
20kwmgxr8mrm8 Ooh! Questa non me l'aspettavo...
0vs36t5jpme87 Neanche con i Pok~e9mon presi in prestito dai miei amici... Non sono riuscito a cambiare niente!
2zbbvly6snjey In effetti, credo sia meglio che non spieghi proprio niente.
0bkszkcfzfva3 Oh...oh...
1t4xknap8qe52 Per me ~e8 finita...
2wwba06tgaobv ADAM MIGHT, QUANTO SEI FIGO!
36i9d5x2yx2ws Voglio solo scivolare in bob fino alla prossima dimensione!
3fup5554wnxm5 No... Ho perso! Mamma! Pap~e0! Aiuto!
07zvkfq4na9b6 Come osi.
0d1kcev12ktm5 Resistenza all'arresto?!
2auc7axdmizoj Dannazione!
0i0nqwhuv45vr Attenzione a non cadere nel liquido qui sotto. Sono i fluidi dello Xenpurgis...
05n1l2yut1kq1 Ora che i miei POK~c9MON sono KO, il MOSTRO mi uccider~e0 !
38ocdxbnxi5yj Non sono riuscito a batterti?
1njdjsqnpch7y Evviva!
0by433mvetfbh Affonderemo prima ancora di poter nuotare...
1j39blzycc9hj Ho davvero perso questa lotta?
3r2auarq1c7by Perdere davanti alle telecamere fa male in un modo tutto suo...
00y4owpg5k19j Se smetto di nuotare vado a fondo...
0ygj13iu4ubyv Cosa...? Com'~e8 possibile...
0kw03timpt1k3 Le mie ali non reggono questo vento in coda...
0qigx61fisxv5 Il male che si nasconde nel buio ~e8 ancora qui... Per~f2 vedo anche un barlume di speranza.
3is94w34kwt3n Non ci credo... la nostra combinazione non ~e8 bastata?
3hgejfnh1sndt Non pu~f2 essere vero!
3dl1bgp1ysy0l IO... IL PI~d9 FROTE DEI DIPENDENTI... SONO. STATO... SCOFNITTO..
3g5jwrwcfr3z1 Dovevo usare il mio Pelipper. Sono una frana!
38puco54b6qdz Non ~e8 stata una lotta leale!
0rc15z3uqfkjk Cosa? Di nuovo? La SEC perde?
0xogxixgf9o2b Stavolta mi hai battuto...
3021zgg3q49l8 Ti senti in gamba, eh? Idiota...
2f3yhj3l8hp48 Oh, non fare cos~ec, tesoro.
0r4s18x1cvwqr Oh no... Aspetta, ho perso, vero?
0loq2ggdpclg9 ~c8 sbocciato l'amore!
004shpt2s7e20 Credi in noi! Credi in Flora!
1l5p5nrigw8xr Che forza...!
25cxtjlmtayoq Come se non fosse gi~e0 tutto abbastanza faticoso!
3kpakqgsfaf2u Beh...
1j0w8v6op250o Mm.. Centri commerciali...
1pfwio6i1mbns ~c8... la fine per me?
2invme0mrxizl Sei davvero forte!
1kyps7ibmu0uf Siamo rimasti solo noi...
188k9dzzju2vo I nostri raccolti... Vi prego, non profanateli!
2u48urjd4w19m In fondo sono solo uno scienziato con un titolo altisonante...
0ag8bp1a4wihh Giusto.
13kwoeb1hgkij Ora, se non ti dispiace, lasciami tornare al lavoro.
28fgb1bkjgc2f Intrusi! Intrusi! Intru-- Oh.
3d417uqw1ptnt Davvero...?
3pog1vtekhxzj Cio~e8, sul serio? Farci pagare le Pok~e9 Ball? Non con i soldi guadagnati col sudore.
2wacym9lmhpfq NO? ALLORA NASCONDITI!
1afjq8t00nk2d ...Hanno lottato tutti con tanto impegno? Per me? Che cosa mi sfugge?
10wz3f8hpkzf5 Mi fanno malissimo le gambe...
1s902aevhyjji Dannazione! Ho perso di nuovo?! Dove sbaglio?!
19wo0aqo0gcp1 Piccola peste...
15clgyo2ifr1d Il mercoled~ec si brilla.
1mrlp476k413q Mi sa che ci riuscirai davvero, ma che diamine?
0xzhyzq49gqjr ...Va bene, ma non posso chiudere con una sconfitta. Mi sa che per ora resto cos~ec.
3qwliz47mtz72 Non mi sono allenato abbastanza...
2209tk271dggy Dove sono le montagne!?
0nsvhkf8zc8f0 Non voglio catturare Pok~e9mon, voglio vincere pi~f9 lotte Pok~e9mon!
0qz4ltym949zv Sei pi~f9 forte di quanto dicesse il Maestro Gardevoir...
2ci8qzqvje08g Signor Neved... Non si arrabbi troppo, signore!
025smgqmyp3jy Lo stile non mi salva dalla sconfitta, eh.
0z9i1usqlk8yc Ops, stavolta ho combinato un bel pasticcio!
3tvmqib2wo0zo Cos'~e8?
0e2yeusocmfe7 P-Principessa?! Che cosa state facendo?!
3ssq5br89rai7 Ce l'avevi un permesso per battermi ?!
036f9bet3g2q9 Dobbiamo allenarci ancora un sacco!
06tyi4p61p7da La mia Megapietra...
238gd276ctg7j Voglio sentirmi di nuovo vivo.
3ie0ny2fivjg5 No... Il nostro piano!
1v4bxio1exems Che scoop!
327hf66gr8bws Perch~e9 hai cos~ec tanta forza?
3ckszztlrsltx Beh, non posso dire che non me l'aspettassi...
31tqg3br44vlq Ryland?! I prossimi ordini, subito!
3n7mi5rhymep7 Smettila di colpirti da solo!
0w9m4nkisvhyd Il mio impero... La mia corruzione... Sta svanendo tutto? Dopo tutto questo? L'Interceptor... Zed?! Perch~e9? Perch~e9?!
3ky1rgosjcj9n Che razza di accoglienza!
0y61x7vmhz447 Il fallimento... Non ~e8 ammesso.
263g075z7wy5j Uh. Beh, devo raccontarlo a mio fratello!
1889e6s6143hs Ma perch~e9 mi fai questo?
0vx2n05td981b La tua forza... ~c8 tutto ci~f2 che diceva la Strega della Fine, e anche di pi~f9...
0hwhyqkcvrsdr Non arriverai mai in cima!
1mocmxb4q1b6e Complimenti! Ti va un'altra lotta?
04be6u4vukk33 Gli artigli sono affilati come sempre.
2skkvmrfenutn C-Cosa? Volevo solo un taglio gratis!
33o2ctbp1n4js ~c8 un osso duro... Abbiamo perso entrambi??
0qwk15rud9hwa Dannazione! Che schifo!
1rjzqt091g76a AUWGH! I miei sistemi non rispondono!
2m0islgqcokvi C-Cosa? Non il mio Tuff-Puff! Tutto ma non lui...
17zjz0wuwwo4p <char>EIZEN: Mi sono dissociato... 
1huf9idvy3bh4 Tutto ~e8, tranne che un bel momento...
091tjqcbvx41v Qui sto cercando di lavorare! Lasciami in pace!
3no7347xy58mb Beh, questa ~e8...
11dg4z5ju7ym0 ~c8 un sacco di lavoro. Davvero!
3jhuobhzjc58l Che altro ti aspettavi?
1ort8j2vjwjb6 Non ora! Sto guardando le mie dirette!
0s9w7zsvui82m Le mie previsioni erano sbagliate?
00mbi2y7xutea ~c8... Questa la mia fine?!
2tjhy8p1ghh6k Che cos'~e8 questo? Perch~e9 lo fai?
2nonos8t4vcdu Io non... Mi fermo... Fermo? Fermo...
26jp8rtpqtm40 E poi voi due puzzate!
0v6gqzsqsyrcx ~c8 una cosa... Da pazzi.
2g93sqamo84mq Devo inventarmi trappole migliori...
0rnmub51okpis ~c8... ~c8 inutile lottare contro di te...
330cfgy2qtss6 E con questo ~e8 tutto... Sei in gamba.
2tr0dux8gc435 Forse 8k? Hm... Prover~f2 qualcos'altro.
1qi5kciouel5q Hrk... Che ostacolo...
3evm7x6x1nkec Uffa... Eppure ce l'ho messa tutta!
3fqizbiugw7pz La torre porta la sua responsabilit~e0...
1q9n1l5lgl1kh Accidenti!! Ti decidi a comprare una scatola?!
3v0rp7ksh3rws Quel che succede, succede. Sai com'~e8.
0vmayhg6li4mx Io qui non ci volevo neanche venire.
30278wnvlnima Non pu~f2 essere...
1pzegawzecoif Ah... Ho perso. Che delusione.
2u4tww03b4ytf Hihi-HuHu! Eravamo solo illusioni fin dall'inizio!
210mwupvm8920 Che forza!
0wz0flbgzf1jf Le mie ali... Si rifiutano di volare oltre...
0lzcygi88k8hs Ah... Dolce liberazione.
0738pnr1a3zm0 Il mio orgoglio di uomo ~e8 in frantumi!
1j0pvtxprlka4 Cavolo, ma dai. Dovevo vincere io...
1zjqwzm014kn2 No... Il mio avocato. Avvocato, scusa.
17ps64tw0hf1l Perdere fa parte della vita di un Allenatore! Devo solo impegnarmi un po' di pi~f9.
0kfzwdrobnjdo Ggh... Dovremmo collaborare per risolvere questa cosa!
049sdj3qjhqzl Bladestarrrrrr!!!! ...Di nuovo.
37bvj30ro7e5l Perch~e9 va sempre a finire cos~ec!
3g66taa2vzk28 A forza di tenerti d'occhio abbiamo perso di vista la vittoria...
2czybjaodw6tn ~c8 meglio cos~ec.
0s02zr54rr3zz Louis, lascia perdere questa peste!!!
0gwcsvpsdnl1h Ma le nostre Pok~e9 Ball? Che fine faranno?
22086blg9p3r8 Beh, ho fatto del mio meglio. Scusa, Cassandra.
0uws1ehnfjthf No... Non posso deludere Madame X!
1y6iab1l183l0 Oh cielo... Le luci lampeggianti della lotta...
3s1p7xp3jsyjt La mia forza non ~e8 bastata...?
1of5vksveowza <char>BARTZ: Sig.na Madelis... Mi dispiace...
1ooeqvnvaz7xx La magia... A che serve?
3urcbzhxka1v2 Una lotta cos~ec gli sarebbe piaciuta un sacco.
03uhupehekwxo Opsi dopsi...
2p1tx9yokveaj PerCheSycitPARla?
3jrqreetndxls Hai visto l'abisso? Ci~f2 che tutto divora? La Strega della Fine ~e8 misericordiosa...
3d00hxbflc8ox Neanche la maledizione dello Xenpurgis pu~f2 fermarti?!
105t60y94w9r5 A quanto pare ti ho giudicato male.
2rq26qv0o2xky Rgh... Resto comunque uno splendore.
1xwemox2vwd7b Beh, adesso faccio solo la figura dell'idiota.
385hvs58ndoww Oh, andiamo, un po' di comprensione!
0iczm0oi4vad9 Quando ho detto che ero in pausa, non parlavo delle mie vittorie.
0htwztji8smlg Hhgh... Questa forza ~e8 semplicemente immensa!
0wrq9um8edx5z Wow, niente male! Niente male davvero!
3i4tmdggy10fz Bel lavoro.
2u0scyli3imn4 OOOH!!! ADESSO L'HAI FATTA GROSSA!
03mzw7kt5khu2 LA REGINA ? !
3iaimgf8s6jr5 Non ci credo, ho perso... Non pu~f2 essere la fine?!
2bmnw0b2qje5f Sei davvero in gamba!
3jir06jt7yjao Ma se invece...
098abjt7oi7uv Eh?! Ho perso?!
03v1nrn1928qh Un momento... Questi due li ho gi~e0 visti...
0azor93gi48yt Ah... Mi sa che va bene cos~ec.
25jgzlzmqjkmz Mi ha rubato i soldi!
3phri0r3x3xi5 UFFA, non doveva andare cos~ec!
0fehqi7w62avk VOGLIO ESSERE FANTASTICA COME LEI.
16jrywrw4bz4c MALFUNZIONAMENTO.
01zytzckl0sno Squadra sbagliata, testone!
2qms61qwpdary Maledizione... Maledizione!! Perch~e9?! Am###!!!
2lcq66fp4bj6k Ho fatto di tutto per fermarti...
3mi2a48h2hmch Questo potere...
15bypwd36dfyb Lo Xenpurgis sta rovinando tutto!
018owdloo3gdm <char>???: Sublime! Assolutamente sublime! Il nostro Maestro ne sar~e0 felicissimo!
29frpc6qdachj Analisi completata!
1b0w79q2gbsrw Ack! C'~e8 una prima volta anche per le sconfitte, immagino...
0r7vzvx7z0p40 Iiih...
1s5ueu91fac1n Ma la ragazza infrange il suo destino...
0tttrv0bf2nd2 Non ti ~e8 piaciuta la mia esibizione?
03hfye8t35pfz La Verit~e0 Ti Render~e0 Solo
1n3lb99lwfxk4 Non... Non ho mai visto un Allenatore cos~ec forte...
3blqta5e821wd Aspetta, ci siamo gi~e0 incontrati?
3lal2jii9ws4l S~ec, s~ec. Ammira la gloria di... Aspetta.
28l60jvbqeam0 Tipico.
0s9hip3u74bf8 Pensavo che avrei avuto pi~f9 potere. . .
3pja1pwdp55pd Non sono bastato.
2ys9c05pbfl2g La nostra sauna dovrebbe essere il nostro baluardo di pace...
2fpau8hkm03iv Eh?!
1rfjayqdy8pwd ~c8 stato inutile. Non ho tempo per queste cose.
2kbqarzvkpwni Mi hai battuto in una lotta? Ma io ti... Ma io ti!!!!!!!
06vdvi1usvszz Com'~e8 possibile !
3kst7ialuwjrh Dovrebbero insegnarti le buone maniere!
2n7d9drqdbvo8 Non mi abbasseranno la paga per questo, vero? Diritti dei lavoratori!
1w4a45n5i8wcy Elettrizzante!
0ggdda1os2dva Che carino. Prima mi butti a terra e adesso ci derubi pure!
0h8g4261obvxv Che forza! Quanta forza!
38p0w1wpfpnqj Questa forza...!
2gxl8lyhfmsx0 Non pu~f2 essere giusto...
0p752tj4nymlv ...Interessante.
2tdkcxbg2uzdw Va bene, me ne vado.
0ff6vh233cb2g Credi di essere il massimo?
0kmxxuh18xxr5 Sto studiando per l'esame della settimana prossima!
3p5tg6k4ytq3b Forse ~e8 comunque ora di smettere di pescare...
1m21yd2fls6u7 P-Principessa?! Da dove arrivano questi Pok~e9mon?!
39x43nfnc9rz8 Ce l'hai fatta!
0ihaapzi0clea S~ec, il lago ~e8 molto bello.
2yt9vz10avtvc Eppure la giustizia della Strega ~e8 ancora pi~f9 forte.
26dg2h04fsdxw Qui si mette male...
30uo4jxfpvqdq Ottimo lavoro!
33wyej03k6x8f Accidenti, spero che il mio capo non ci abbia visti lottare...
18tmt41hw4z2a F-Faccio solo quello che mi ha detto il capo!
3vsbicb3nfk9g Oh... Che diavolo?
1v2zjdtukn5bf Per favore? E se dicessi per favore per favore?
3fp48x2c3umi1 Io nOn ce la fAccio
2tt6rcsddo276 Come ci sono finito in mezzo a tutto questo...
36jmb9sh774ol Impossibile! Inconcepibile! Io non potevo perdere!
1o7odmzbtlwl5 Se hai fatto tutta questa strada, allora...
3oz6fpv99uijo D'ora in poi muoviti con cautela.
0rs44oq98bja1 La risposta ~e8 tutta nell'Io.
08lal9lbacf95 La verit~e0 ~e8 che questa era la mia prima lotta Pok~e9mon.
22jcuj4xvd761 Lascia perdere...
05ytjo02ebu37 Accidenti! Ho perso!
2y1b00c05ubnx Non sono servito a niente...
0hnbedlvqpx6a Dai, perch~e9 me l'hai dovuto rovinare!!
18im35l1fhblo Allora ~e8 finita. Bella lotta!
2et91qj6pw549 Sia lodata la EON Corp !
135ccincl5r08 L'ho detto che non sono un Allenatore, no? Sto perdendo, ma... Mi diverto...
3s7ewryyv2y8x <char>RAGAZZA INCAPPUCCIATA: No, basta cos~ec. Dopo questo non ne mando in campo altri.
35yxoptopvfqm Uhm, che cosa si fa adesso...?
0237ezp3jyh85 Forza, Saber. ~c8 la nostra prima lotta Pok~e9mon! Andiamo!
16cj3ozuoekq7 Sai una cosa? Gi~e0 che ci siamo, ti insegno un trucco. Con i tasti {L} e {R} puoi esaminare i Pok~e9mon in campo! Provaci!
276ag8nid630f La Regina ora ti riceve...
222bg7uta8wq7 Non ho ancora versato una goccia di sudore!
2vl00gpr0vaar M-Maria, stai andando benissimo! Sono cos~ec fiera di te!
3is8a6jw4lup7 La fortuna del principiante finisce presto.
10eg1dzompu31 Ti direi di seguire il mio esempio, ma questo non lo puoi imparare~7e!
287n1ncym5vxm Questo... ~c8 davvero inaspettato.
3c1mya2h4nc5s Oh? Ti difendi bene.
0cuh3tzl71xvz Aspetta, aspetta, aspetta! Non pu~f2 essere vero, giusto?!
1wvl9krc7huju I Pok~e9mon di Allen hanno reagito all'Archetipo! Hanno raggiunto una Velocit~e0 Accecante!
0atp9a9mivaq9 I Pok~e9mon di M2 stanno reagendo al suo Archetipo!
388duitlvq48c Ninetales ha reagito all'Archetipo di Allen!
0gabntrmjo2kn Una fonte inesauribile di sarcasmo.
3psvz1d7whrih Un dono pu~f2 essere pi~f9 sincero di chi lo porta.
23wvcal6qyxp4 Grotta di Alfornada
02eb1c2gqzj68 Percorso 3 di Alola
29d050buv0sbh C'~e8 sempre stato. Stranamente protettivo con me.
2jyvx3e3zb1ay C'~e8 sempre stato. Un tempo mi guardava con la fame negli occhi.
0exkwgkct3r5u Antico Rifugio
17xs5gmggmg3k Costa di Arcturus
01597u5xm4hhh Auriga City~0aL'unico membro della mia prima famiglia arrivato fin qui con me...
2iyicpzwl1g4k Axis High University~0aUna risposta falsa, ma un amico vero.
051a6bwdkgnfn Landa Desolata di Byxbysion
3diwtep2d6dwv Villa Carnelian~0aUn dono di mio padre: pensava che volessi un animaletto.
3478h253pnun6 Villa Carnelian~0aUn tempo domestica di casa mia. Mai stata brava, purtroppo.
336nkugvf2j49 Villa Carnelian~0aMamma adorava questo Eevee. Mi dispiace tanto...
2h9o8dz0uxr1z Discarica di Celandine
1cxqgj5ab8o3h Celestopoli
35xyf15c7f4x6 Deux Finalis~0aUna pallida imitazione di ci~f2 che lei mi ha tolto.
2ipf17lbazy2f AMARANTOPOLI
18kwtddawhy09 Amarantopoli
3veowj9gvxpz3 Foresta del Tempo~0a"Anomalia. Alla deriva nel tempo"? A chi lo dici.
3nyob8v9qkjxt Quartisola
2o4jw40qick1u Fo#e##a d# G#ld##wo##
2bncjmogvsllw FIORDOROPOLI
16sphsbdy6zmg Grande Sala
3dnvtzcksvc6l Reattore Hadron
1mrmdfpmjattu Cuoripoli
23c5dk6o72n1o Cimelio degli Shigeru... Eppure nessuno lo usava da generazioni, prima di me.
2qzscuq87d76s Camera Rituale Nascosta
3sr7zt75rcpw5 Palizzate Cave
1p26n3e7055vc Ghiaccio, fonte cristallina di vita. Preserva il mondo e chi lo abita.
288m8cl5upxmv Motore Ligosomnia
303kaz5i6y49s Lillica Town~0aCompagni per la vita! Era destino.
1cqhuql6v7w54 Lillica Town~0aSi era intrufolato nel laboratorio e da allora non se n'~e8 pi~f9 andato.
3h1dnof6xm412 Lillica Town~0aMia madre pensava che non sapessi difendermi, quindi...
1tgtbpq02adnt Lillica Town~0aChe gioia averlo visto nascere e averlo cresciuto io...
30wdlyrhs417i Foresta di Lillidine
1v2ghfeh2h2qb Foresta di Lillidine~0aL'ho trovato ferito in un cespuglio e da allora l'ho tenuto con me.
1atkbk32ezv36 Cercava il disastro e ha trovato proprio me.
05yjiqsey60wf Boschetto Lunare
1fsjji56brou5 Dispettoso, ma resta il mio Fan pi~f9 devoto.
38qwubl14on31 Riva di Steamington
1zqb9qz539awt Monte Pira
2fulit3i9i75n BORGO FOGLIANOVA
00dhe65usa161 OLIVINOPOLI
1f70mmy6fu3hg Gola di Oricalco
1m9768kgsghj7 Parte del seguito reale.
1a7ax8e6dwi6u Distretto Peridoto
2kc0590yv8jug Phoenix Academy~0aChi ha bisogno delle ali per volare? O almeno per sfondare un tetto con stile.
3slz7twieejo5 PERCORSO 32
3vjl0048yh71r PERCORSO 36
1of0hbvbehef7 PERCORSO 39
1gdhs898skc2k PERCORSO 44
0m9l3g155oe4i PERCORSO 45
2p9550x2tcvvl PERCORSO 46
1gotuvjvvw3bd Nave dei Ranger~0aUniti dal cibo "preso in prestito": i ranger non se la presero.
3abv9sl01gms7 Cavalcando l'onda chiamata oblio.
0z4o9gj915ge0 Percorso 116
1hunw1v84jx38 Percorso 12
2028mzoj0vbf8 Percorso 4~0aIl piccoletto mi ~e8 caduto in testa da una rupe, dal nulla!
1bidvm58p76xv TORRE SPROUT
0o85ca709gwzm Familiarit~e0 Infranta
059kup1vhehcj Giardino Trofeo degli Shigeru~0aUno dei miei pochi amici~0anei giorni prima di...
0tkjdtwxg5n8w Da qualche parte, ritrovato.
1krdsoqpa5idt Da qualche parte, perduto.
0nd07o0iyryq2 Un luogo che conoscevamo.
08qt1b28h20vb Base Splicer (Sud)
20xbyb120li7n Vicolo di Spotlight~0aTestardo, sfacciato e attaccabrighe. QUESTO RATTO ~c8 UN MITO!
3retmotebn0rv Spotlight City~0aNon smetteva di seguirmi. All'Accademia come adesso.
1cyryp2wi9zyk Foresta Stellata~0aSempre nei guai: se la tua famiglia non ti vuole, sar~f2 io la tua.
25cgtd18cehly Foresta Stellata~0aCavaliere come me al servizio di Lady Nymiera.~0aInvestito dalla Signora.
221rmz20nsd5n Acciaio, forgiato Strumento dell'Uomo. Proteggi chi non pu~f2 proteggersi da s~e9.
2z0jv527aoqwh L'albero radicato nel nucleo del pianeta.
17y55ls41bgtf Il vero genio non merita di morire di fame per strada,~0asignor cavaliere.
2t639mgw3gxe4 Ultramegalopoli
1n4qdsr3y06m2 Ultraimpianto
3u82i4k83wxqy Boschi Inesplorati
2dlqp6xlfwgbg VIOLAPOLI
338v6r1itjqbo Zondopoli
0tqwtyfjb5erk Covo della Landa Desolata
18ofxg9tdu955 Regno di Yvosa
27laktok3yr49 <char>ANJU: Regice, io..
0nhal6kxsu0qh <char>ANJU: Regice, a te!
1x0vxr0m9rsza <char>ANJU: Non dovrebbe neanche essere possibile!
2dgbp0sfcpo3n <char>BARTZ: Attivazione della Materia della Frattura! Questo cambier~e0 le sorti della lotta!
2q9erewolikoc <char>BARTZ: Giurisdizione, attivazione!
0ckb6emk6ltvx <char>COMET: ...Quante probabilit~e0 c'erano?!
30kat3xh35cfg <char>COMET: Mi dispiace tanto. Farigiraf, perch~e9 ti agiti cos~ec?
29sr5jq1an5a3 <char>COMET: Perch~e9 mi tratti con tanta gentilezza?
10dm3x6iiw0yx <char>COMET: Perch~e9 vuoi lottare per me a ogni costo? Se solo sapessi che cosa ho fatto...
3k0v2ey7m8hxw <char>CRESCENT: C-Cosa? Perch~e9 tu...
2bpuyvza7fy8n <char>CRESCENT: Nessuno a parte te riesce a spingermi FINO A QUESTO punto...
29egj37wu7npg <char>DAMIEN: Facciamoli a pezzi, Latios!
1161fzvt5oyg5 <char>EIZEN: Non faresti mai del male alla mia tartaruga, vero?
06ig8b3gl93pa <char>GEARA: Gengar! Prendi per te il potere della giurisdizione!
1et3ond2f7iou <char>HAZUKI: I-Impossibile! Lo scudo di Antimateria dovrebbe essere indistruttibile!
19c5m8z865zw9 <char>HAZUKI: Registeel! Dai, ancora un piccolo sforzo!
0gmxcpjzgljk4 <char>HAZUKI: Registeel, proprio come in allenamento!
0nyuxns7zo50m <char>KAINA: L'Archetipo che porto in me... Ecco come si manifester~e0. Le mie falene divorano ogni luce. La tua risplende proprio forte...
234rd2o81lfx1 <char>KAINA: Le falene si raccolgono attorno a una fiamma. Ci sar~e0 ancora, quella fiamma, quando tutto sar~e0 finito?
18gvijbslq8ve <char>KIERAN: Rendiamo le cose un po' pi~f9 piccanti, ti va?
2d6vc5bd8zyfq <char>MADELIS: Bartz, caro, daresti una mano al mio adorato Houndoom?
1drkwsv6lvmy0 <char>MADELIS: Assaggia questo!
1nl0mnvi9zxnf <char>MADELIS: Che ne dici di cambiare scenario?
33gudcttpnzns <char>NEVED: L'acquazzone ci deruba tutti. Della vista, della prospettiva.
1okrlhu429xow <char>NYM: La pietra dal colore incandescente... Brucer~f2 tutto quanto!
1psouaazqczhc <char>NYMIERA: Nulla di buono verr~e0 dalla strada che hai scelto. Far~f2 in modo che finisca qui.
33t1s8z3dk3cl <char>NYMIERA: Xerneas... Noi siamo una cosa sola. Porta la vita in questo mondo!
380er3hdwtvug <char>PERCIVAL: Sapevi che al gallio basta poco pi~f9 della temperatura ambiente per sciogliersi? Immagina come se la passa adesso!
0sha1qj9gbgfj <char>PERCIVAL: Il Monte Rovina permette ai miei Pok~e9mon di superare i loro limiti naturali. Non ~e8 una meraviglia?
2xfv7a6xwx8x8 <char>SAKI: Ehi, guarda qua!
0clfiurih3e5q <char>SHAYDA: Ecco un ultimo assaggio del nostro lavoro!
04w4lx98agicy <char>VITUS: Un ultimo asso nella manica. Pittoresco, non trovi?
137oq6hnbb95x <char>VITUS: Nel gioco della vita e della morte vinco sempre io. Permettici di mostrarti perch~e9.
3mpe1atml7oqe <char>VITUS: La pietra dal nero elettrizzante... Ridurr~f2 tutto in polvere!
3kfn3tvkoiz4i <char>VITUS: Ancora questi trucchetti da quattro soldi? Ho ucciso centinaia di tuoi simili. Uno in pi~f9 che cosa cambia?
1yuhtnyis350y <char>MAGO XEN: Hypno infesta i tuoi sogni?
0tt5qn3n9dccf <char>MAGO XEN: Flygon, che la tua ira ti dia forza!
1tz2vkir405d4 <char>MAGO XEN: Muoviti!
2io39zljp4xpn <char>MAGO XEN: Goodra, ricevi la benedizione della Terra!
0xy1opot8fvtg <char>MAGO XEN: Heracross, il nostro potere ~e8 tuo! 
3vicaf0hycy1a <char>MAGO XEN: Ho la magia di potenziamento pi~f9 forte della squadra!
1w57wkosm6g8a <char>MAGO XEN: ~c8 solo un normalissimo Krookodile!
06s4up2dujp5i <char>MAGO XEN: Libera le ali della libert~e0 e indossa le catene d'acciaio! 
225fqam8nczrj <char>MAGO XEN: Mettiamo su un po' di muscoli!
03q0jysbo2mmq <char>MAGO XEN: Voliamo avanti!!
0nyhwk83gp0r2 <char>MAGO XEN: Che il tuo corpo sia duro come l'acciaio!
0tvpqrd5fkkcs <char>MAGO XEN: Che il tuo corpo bruci come il Fuoco!
0eehp9vqhq2im <char>MAGO XEN: Abbandona la tua forma eterea e diventa tutt'uno con la foresta!
3kez85czh1yoy <char>MAGO XEN: Sul serio? Datti una mossa!
3megyo5tmf3q1 <char>MAGO XEN: La feccia come te merita di cadere!
1u4ir901bssrc <char>MAGO XEN: La vaniglia ~e8 cos~ec sopravvalutata. Avanti con la fragola!
1ynzriadxk4ee <char>MAGO XEN: Vikavolt! Sprigiona il potere che hai dentro e diventa il tuo drago interiore!
2myowmlfkqtn1 <char>MAGO XEN: Attenzione, questo Audino ~e8 un assassino a sangue freddo.
1pim1fm7dpj5m <char>MAGO XEN: Non batterai mai il mio SAMURAI D'ACCIAIO!
1sm7titucscnz <char>MAGO XEN: Stai diventando una vera seccatura, lo sai?
3cpp134zlo871 <char>MAGO XEN: Mi stai facendo incavolare!
2uf84twao41b4 In alto ribolle un temporale!
37ikmlvdq2s4e Oh... Hai paura? Fai bene. Ti mostro di che cosa ~e8 capace una Strega del Covo!
37fdcafudny54 Lasciati consumare dall'abisso eterno...
21x8c3cjnsmq6 Purificati con il fuoco del mio uccello! 
13zk999cjd7en Diventa il concime che far~e0 germogliare le vite di tutto ci~f2 che hai causato!
0x8ghb1bemclg Mordili! MORDILI!
13ytm82sgt1uv Rinforzati!
1b52xo4w5hujp Per grazia della Strega della Fine!
3lgejroxwahg3 Per grazia della Strega della Fine...
162wnhqsocfs8 DAMIEN: Abbiamo una sola possibilit~e0, Latios!
2q171otvcyp2c Sfida le regole del tuo mondo!
2emga8jjiqnjw Secondo te il mio Gorebyss sa leggere nel pensiero?
2uw9movi4mbit Affoga nei tuoi peccati. Perch~e9 pesano!
24wovqs4tshvc Beccati questo!
2dtnq95fnfrk6 Il fiore di Glimmora ha iniziato a sbocciare come nel dipinto di Sir Simple!
37gblxdbtklwk Hehehe... Prova a toccare questo...
3p2yqdjjck2b8 Odio...
34w1uqg8s59xm Il mio amico non ~e8 un vero Morbidone?
12v70xyzvcvem Klefki si ~e8 potenziato!
3h6e37ckjqobe Divertiamoci un po', eh?
1qkwcm7odi0ny Milotic se la sta godendo!
2318j7rnf07od Depotenziate questo!
2qo9dp22abts7 La Materia della Frattura ha potenziato Houndoom!
1njompfy47kkh La Materia della Frattura ha potenziato Mandibuzz!
28a544fsarrpa La Materia della Frattura ha potenziato Muk!
2bupa3ju7enrz La Materia della Frattura ha potenziato Scrafty!
2lyw27f1su7vd La Materia della Frattura ha potenziato Spiritomb!
35b6tx1v101ra Il ruggito di Salamence ha risollevato il morale degli alleati!
29clopz8wmwze Sir Simple ha iniziato a dipingere...
1p1a8cmjow7wd I dipinti di Sir Simple hanno preso vita!
3mkv7onp8jj38 Sneasler ha imitato la posa dei dipinti di Sir Simple!
3qzqwz48ovk48 Pi~f9 forza!
2rvu1zwqagzoy Prendi questo!
0g1f5k60qtgkw La corrente elettrica che scorre in ognuno di noi ti porter~e0 alla rovina.
2u9rqbnu7dmqn La gemma sull'elmo di Madame Shogun ha iniziato a brillare intensamente!
35ez54waopdfy Le anime nella giurisdizione hanno risposto al richiamo di Clefable!
2wjbor45p5tmu Quanto sono dure queste rocce, eh!
3iekte5o5yqfa Prova un po' questo!
3n7ak7nwaijn6 Ehm... Io ci provo!
13x1q05yagv4d Indebolisciti...
2wgvii09ojn0s I Giustizieri Xen hanno un solo compito. Giustiziare.
0kex457jiow0b Non hai solo tu le Benedizioni. La fortuna ~e8 anche dalla mia parte!
0k04q63ktjzgv Le tue "Benedizioni" impallidiscono di fronte alla potenza dello Xenpurgis!
3pgr8l70cwzj2 La tua avidit~e0 sar~e0 la tua rovina!
2da3qgrdp2nzg <char>AMBER: LA SMETTI DI BARARE E SCEGLI UN CAMPO???
2iphschmpkxc5 <char>SAKI: Anzi, forse ~e8 meglio questo...
1e1dpns60q64l <char>SAKI: ECCO FATTO!
2b2rhf5zeyosq <char>SAKI: ok mi annoio~0aAMBER: STRONZA??
2vkz4vx023ta8 Datore di Vita,
0emio7zgwg8bx La magia Garufan ha alterato il tipo! Bersaglio: {1}!
3nvka638iotsq Huey ha lanciato una strana fiala! Bersaglio: {1}!
1496qt69c4rq3 La tossicit~e0 di Samantha ha aggiunto il tipo Veleno! Bersaglio: {1}!
11i2lbxonct2r {1} ora ~e8 di tipo Coleottero!
3h3kdt1pdw0db {1} ora ~e8 di tipo Terra e Acqua!
1jdlfyrhvbds2 {1} ora ~e8 di tipo Roccia/Lotta!
06l6hbme2bw25 {1} ora ~e8 di tipo Ghiaccio/Folletto!
0fx0axxkbwzp1 {1} ottiene un'enorme quantit~e0 di Difesa e Difesa Speciale!
3b8edw7jpgtdd {1} ottiene un'enorme quantit~e0 di potenza e velocit~e0!
384ia0qio8fre {1} ottiene il tipo Buio!
2sh5bjcl3arrj {1} ottiene il tipo Drago!
2y5v5xio0doat {1} ottiene il tipo Spettro!
3gjp09c1wl5co {1} ottiene il tipo Normale!
2c3kjr7ijqelt {1} ottiene il tipo Acciaio!
0xj73p8kc9ytt {1} emana un'aura Psico!
1ri8f4fi9xf5r {1} ha un lampo malvagio negli occhi!
3n4db82fvk984 {1} danza tra le fiamme! Ottiene il tipo Fuoco!
1b8hc31lthfg8 {1} ha un aspetto diabolico! Ottiene il tipo Buio!
2sp3ux01ortx3 {1} ha un aspetto regale! Ottiene il tipo Drago!
17pbaqjmmgokv {1} ora agisce al contrario!
1ymbe8s1xresj {1} inizia a trasudare tossine...
0obnx15hw49j5 {1} si riempie di potere della lotta!
3v31t2mcu1fsq {1} si riempie di potere del fuoco!
1hdtesulythhj {1} perde il tipo Spettro, che appassisce e lascia il posto a una flora ardente!
3tv14sun1b6p2 {1} perde il tipo Roccia e ottiene la potenza dell'acqua! Il suo motore a vapore ~e8 in funzione! 
37sl0mn4y9j3c {1} trasuda polvere di fata e... schegge.
2xdfyc85a3a6y {1} irradia luce e calore.
3558c666rvdxn {1} ora ~e8 di tipo Buio/Veleno!
12fpld4t7xqtn {1} ora ~e8 di tipo Elettro/Volante!
1hq99onutzok0 {1} ora ~e8 di tipo Erba/Fuoco!
2ofcyo4b3bnp7 {1} cambia tipo e diventa Roccia/Lotta!
3t9v993igw949 {1} ora ~e8 di tipo Acqua/Fuoco!
2ex4r6kp6lj8i {1} ora ~e8 di tipo Acqua/Ghiaccio!
2eeiqmsqp0kb5 {1} cambia tipo e diventa Acciaio/Folletto!
12llym1gxe1pb {1} cambia tipo e diventa Acqua/Fuoco!
0d1j4apes14mb <char>SAKI: Ma io sono una ragazza di citt~e0!
3j4s8klupkxn4 <char>SAKI: ok mi annoio
32m3ku77ouykj <char>VITUS: Una pietra dal nero elettrizzante... Ridurr~f2 tutto in polvere!
3tc9nhwjs4bc5 L'Archetipo che porto in me... Ecco come si manifester~e0. Le mie falene divorano ogni luce. La tua risplende proprio forte...
3q39xif6bisce {1} perde il tipo Roccia e ottiene la potenza dell'acqua!
0g4ii5uyw5wih Il meteorite ha raggiunto il Percorso 4!
1q4o78qkssnvx Yveltal sta consumando tutta la sua energia per tornare nel bozzolo! Chiudi in fretta la lotta!
16xaoc3mdl5l6 Mewtwo sta caricando il suo attacco...
1zz9ft29pqutq La corona della Regina Nihilego smette di ruotare e prende la mira.
1r9dnsd5kdaz0 Charizard si ~e8 lanciato nella lotta!
0x24k1hhmtcjd Il Guerriero del Tuono ha ridato energia a Charizard!
0uwilgwhcvjvb Il richiamo di Zygarde ha fatto accorrere Yveltal!
0kx2pirwh9su7 <char>???: Basta \PN.
03i1hhwn4orer <char>EIZEN: Da qui in poi ci penso io.
1xime4xgikneo <char>GEARA: Distruggili, Giratina! Mostra loro la potenza di un Pok~e9mon Leggendario!
0aldkiqjrmy08 <char>MELIA: Oh cielo, mi dispiace tantissimo!! Buneary! Smettila!
19k2kc0gr27e0 <char>ODESSA: Ammira la potenza dei mari!
3leu4obdwece6 <char>PERCIVAL: Di nuovo da capo, Mewtwo. ~0aUna Palla Ombra dovrebbe bastare.
119v3o32yf1it <char>SHAYDA: ...? mA cHi dIaVoLo ~c8 qUeSt'UoMo??!
0fog0egcydfo5 Un'aura oscura avvolge il Daywolf!
0amxfb5aqogno Un'aura oscura avvolge il Duskwolf!
10b9hsy57opao Un'aura oscura avvolge il Nightwolf!
1hutblowwk79d ~c8 apparso un Volcarona focoso!
02al5ir2pd1p2 Una grossa zucca attacca all'improvviso!
0pn93r0hn3tg3 Lo sguardo di Absol ti trafigge l'anima.
27935nt9ih5fk L'Archrift Galvantula emerge dalla sua Regina...
1qctcg8qhmbce Azelf si sta difendendo!
2uz0qvi5w8i5l Big Betty non arretra!
2i4u3kxrd9rdz Big Betty non arretra... di nuovo!
0g08acacl7hrh Cadarellia ha un po' di capogiro.
1bh95nsjo0l8o Carnivine balla la samba!
2tgeve5mfnye8 Celebi sta provando qualcosa.
3db81to7qx4na Celebi ti guarda con aria molto scocciata.
0dnwu8xn032w2 Celebi sembra molto riconoscente!
2k4eljlwl0yqr Charizard sprizza energia!
17019olwkpocg Coalossal trabocca di potere!
3meg66rfqyqf3 Conkeldurr ~e8 agitato!
1q3fi5rdep82x Cresselia fissa la luna con tristezza.
3hmtg302hyjhg Darkrai avverte l'angoscia di Cresselia...
1hcbq1klswprq Deoxys esce dal pezzo degli scacchi!
3lhtc1u7ktpkf Deoxys alza lo sguardo verso lo spazio... Appare qualcosa.
1o45gf2pwqyu8 Doxie ha fame.
306vak7zg7c4x Dragapult ti guarda con aria famelica!
2625rx39bi3at Duraludon trabocca di potere!
3j73i52z77d5f Entei ~e8 apparso davanti a te!
0fx5xjmhhfm53 Il tempo instabile genera un disastro...
1pavpw9dfskjb Gardevoir ti fissa dall'alto in basso.
30h4cz9x7h6i2 Giratina sbarra la strada!
2lnl6xy1xgvfz Gothitelle fa sul serio!
3vjd3yxl2omzl Groudon attacca su comando!
0swoala6nu849 Haru resta ben saldo!
082hhq9i8tjoq ~c8 apparso l'Uccisore di Dei che scuote i cieli.
2dq9jx9uu0krm Ti mangerei in un boccone <3.
2x2kb2kptlpes I Joltik brulicano sull'uovo...
1gdj4pagmc3h0 Kawopudunga ~e8 pronto per il banchetto!
38ipfipk11eyv Il potere di Kyogre ~e8 travolgente!
0w3adrm9hy26g Il lungo corpo di Meowth riempie la stanza!
3qpx4idnyvnb2 Mesprit si sta difendendo!
0dsxwrfw8y57u Il potere di Mewtwo sta crescendo!
2vo5tzc16bgsl Mistral e Foehn si avvicinano!
2xtlket3rv0b7 Mistral tiene Foehn per mano.
1vi7499ubwcn7 Naganadel ~e8 pronto a uccidere!
1rjskvovt5vll Campanelli eolici di un altro mondo risuonano nell'aria...
0k16o4nvx2zg0 In guardia! Il Re dell'Acqua ti ha sfidato a un duello all'ultimo sangue!
0n6rzr29yvc8x Raikou ~e8 apparso davanti a te!
3r2nctlxshx7w Regirock inizia a tremare...
0ojspdm1bhbh2 Reshiram divampa di fuoco!
29kr14k4gy5qa Rift Aelita sta prendendo la mira...
04mjvqfre5sur Rift Ferrothorn si prepara ad attaccare!
01mst1ygzrr3q Rift Gyarados attacca infuriato!
35l3sym540g3n Rift Gyarados vuole vendetta!
0us65zzsr29kr Rift Hippowdon riempie l'arena di sabbia!
3ipcau2rkrq5n Rift Volcanion emette un fiacco brontolio...
25l5nh22bs2rl Ruth sembra sul punto di piangere... Ha tantissima fame.
2m9y2t7r99bkx FERMO L~cc! Hai infranto la legge! Paga una multa alla corte o sconta la pena. La refurtiva ~e8 confiscata.
06qztwo39cvwk Tempo Frantumato si prepara a sfondare le trame del tempo...
3u26pollvayi1 Si va in scena! Che il pubblico osservi con attenzione!
20uxhdo8ckl9q Spacea finisce ci~f2 che Tiempa ha iniziato!
30aaeslu88o4g Spacea sembra pronta ad attaccare!
3giv01of2cm9v Spidops tesse una tela con un teschio disegnato al centro!
3bdflzsi8gsze L'elettricit~e0 statica crepita nell'aria...
1n56sykm65wu9 Suicune ~e8 apparso davanti a te!
0fls6foy5obbe Talon avanza barcollando verso di te...
3n2lm8asf957c La Banda A e i suoi Pok~e9mon provano un orribile senso di inquietudine...
1pcrl8mqjfii2 L'Angelo ~e8 allo stremo...
3efrj303ie6be L'Angelo della Morte appare assetato di sangue...
2vcpm2scw01mq L'Archrift Volcanion chiama la madre!
0u4u59eabagr9 La bambola di Clefairy attacca!
1uajdv757k213 Il Crobat attacca con furore!
0mzsqtnjnhwis Il Dusknoir ti minaccia.
23ut3z2mrybb6 Il Garbodor si ~e8 avvicinato!
06qfzumhaah72 Il Guardiano osserva ogni tua mossa.
35b4a8i9l53q8 Il Falenaferrea ~e8 pronto ad abbatterti.
05wn2r55mcsjk Il Mecha-Aggron attacca!
2hgzrks5bl70q Il NANO DRIVE sta analizzando...
0la20p6bm9q5j La Sentinella si carica!
0qj1m0h2are5h Lo Stalker non arretra!
22nvldsrtnmnc Il Guardiano di Pietra attacca!
0iosxcrx58o21 Il Guerriero del Tuono ~e8 pronto a fare a botte!
0dl1u75rxg0ei L'Unown trema sul posto...
0eo7sa8xnd7do La Strega ~e8 entrata in campo!
2kib42rlj86j6 Il Re Lupo si avvicina...
28bso8nmozoz4 La battaglia contro gli incubi ~e8 iniziata.
1nm04ivc8b1t0 Il pericoloso(?) Musharna attacca(?) di nuovo!
1rok7xcu38uey Il pericoloso(?) Musharna attacca(?)!
1hpjltw0ayeyi L'uovo trema in modo incontrollabile...
28ncyc0ys0s0e L'Arcanine appena evoluto attacca!
23eoy04x5ke7b Il Pok~e9mon fuso attacca all'improvviso!
2m6yd848a4npu Gli ingranaggi stridono!
00ih7lmnux5j9 Il roditore grottesco attacca!
0wbwo2l4b6ntt Il re ~e8 avvolto da un'energia draconica!
0bupkl9ioqjbb Il minaccioso Cofagrigus attacca!
023q8gtru0osp Il dispettoso Gothitelle ride di te!
3ebxzx287jg5b L'incubo finir~e0 presto.
09fwzmnl9w2ek La regina divampa di fiamme roventi!
0cfzh73lj22wa Il Rift Garbodor infuriato attacca!
0sn0l52oippob Il... Burattinaio? Attacca?
12q3tywo3kzm2 Questa gemma non ha luce n~e9 splendore.
2y1p33qj15q6t Tiempa finisce ci~f2 che Spacea ha iniziato!
0jyammoe8k22u Tiempa sembra pronta ad attaccare!
3mppd14s2jyrg Tornadus non ti riconosce.
10yjmzdufo9e6 Tremate! La crosta terrestre si sta squarciando!
04k1trbj9x938 Tyranitar trabocca di potere!
1lj9jqw7nx18u Una magia d'ombra avvolge Gardevoir!
0auftpup2x4h4 Una magia d'ombra avvolge Shiftry!
2gcw4thtott0m Uxie si sta difendendo!
1c72eu6b8j72o ATTENZIONE! ATTENZIONE! ATTENZIONE!
1ogcatpyfub9e Lucertola Matta fissa il vuoto.
3gvhca1iu68kf Crogiolati! Dolcezza e asprezza, che bellezza! Resta intrappolato nella linfa dei Re delle Mele!
2k6ehrbz45knc Con o senza la mia morte, la fine del Team Xen comincia da me!
0rzs8uyip02jv Xurkitree trabocca di potere.
2ffy9qe3q1z1n Non riesci a distogliere lo sguardo dalla Stella...
0p28pngqcrbhv Provi un terrore pesante e paralizzante...
0kwhvglmg2pef Senti il tuo splendore affievolirsi e spegnersi.
2euleep3znyv2 Yveltal incombe dall'alto.
2c9ucgyyzuo27 L'aura oscura di Yveltal non ti scuote affatto.
0vj0nypj812l0 Lo sguardo torvo di Yveltal ~e8 intenso.
21rl9agomraey Zekrom crepita di elettricit~e0!
06l6o7tg2pmit Zygarde ~e8 pronto...
2n20t01628xdo <char>HORACE: Lo spazio-tempo in quest'area sta crollando! Dobbiamo finirla in fretta!
0u8esipcmmfi3 Un bagliore prismatico seppellisce i dintorni!
2usc2r5ix9fn8 Si ~e8 formata una palude di mele spappolate!
1l6yyvcz7g60d Gli incubi di Aelita prendono forma nella realt~e0...
110kbtlowmzkm CHE PAGLIACCIATA!
0mbwfqrxm2k0n L'oscurit~e0 avvolge l'arena!
11qpofrequ606 Entei ha cambiato la realt~e0 intorno a s~e9!
1mq4lsf9aqtvn La determinazione di Goomink ha preso forma!
3ejla9kr5mf7d Gothitelle ride della tua faccia buffa. Che cattiveria!
1do9bv0s14hqn Il Megapotere di Mewtwo si ~e8 esaurito...
11rzm0cnrd96w Pulse Musharna ha sparso nebbia ovunque.
2i4y7zzq7eefc Raikou ha cambiato la realt~e0 intorno a s~e9!
2dkf1rcgl6dxq Rift Gyarados ha incendiato l'arena!
0c51yqhkiim24 Rift Gyarados ha trascinato la lotta nel lago!
3e0h92dc5e84z Un vapore bollente avvolge il campo!
2btr8k851k9nj Suicune ha cambiato la realt~e0 intorno a s~e9!
2m422mq6tan7i Il Distruttore di Terra pesta il suolo e rende il terreno montuoso!
366rp8m8mzsjf L'arena si ~e8 sciolta in scorie tossiche!
0qjc2girqiz6y Il campo di lotta ~e8 stato spinto in mare aperto!
2i4e056yhoz0f Il campo si ~e8 riempito di rocce!
2z9nib5rh2pub Il campo brucia di angoscia!
232oaq8mdpndu Il campo ~e8 coperto di fiori!
35g1qjlwqjmjq Il campo risplende!
0op8b5fovkhv2 Il campo ~e8 stato travolto da un'inondazione!
2pr2y9utdegef Il campo si ~e8 trasformato in uno Squarcio Dimensionale!
1mc7evtpo4fn4 La lotta ~e8 ripiombata nelle viscere!
3kfw0t4rmk7c3 La lotta si ~e8 spostata nella sua tana tra i monti!
2c1qmzs2fbfmg Il castello di ghiaccio si sta sgretolando!
3kae7jb4394vn La stanza si ~e8 tinta all'improvviso di un rosso cupo...
2p41xi06dl5yh Xurkitree cambia posizione.
2lp8f8vsjt9ao L'esibizione di Yulia ~e8 diventata una seduta spiritica!
078rc2l20cfsq Yveltal ha trascinato la lotta nei cieli!
1e4qxqls500fs .... tI pREgo.... bAstA....
37jade0h2yzah .... fErMaTi.....
0ykqdccer4vnz <char>ACE: mI hAnNo PaGaTo!!! iL nOnNiNo ~e8 SALVO!! bAlLaTe TuTtI
1ensspvzc0rdc <char>ACE: nOn tRoVo uNa CurA... PER~d2~d2~d2 hO tRovAto uN beL LavOro...
2jh6aheykmp86 <char>ACE: iL nOnNiNo ~c8 mAlAtO!!!!!! dEvO tRoVaRe SuBiTo UnA cUrA!!!!!!!
1yg21nhrcgtlc <char>ADMIN: Un altro fallimento. Devi diventare perfetta!
3hf4ptaqx0aqg <char>ADMIN: Fa' esattamente ci~f2 che ti chiedo, bambina egoista.
2ab2ibwt1y1ts <char>ADMIN: La nostra ultima resistenza...
04dhqw0azifjd <char>ADMIN: Senza di te, non saremo in grado di affrontare la tempesta...
3n5vazednhg08 <char>ADMIN: Devi proteggere la tua padrona... Se cade lei, cadrai anche tu.
1j3nrci78qcng <char>ALICE: Soldato! Proteggi la tua Regina! Usa tutto quello che hai!
29kbgm516wqxc <char>CRESCENT: Quei cristalli sulla sua testa stanno caricando un attacco... Non so se riusciremo a evitarlo.
195ru11drjo8x <char>EIZEN: Quanta furia... ~c8 cos~ec che si tratta una signora?
15vdi8dfg63iw <char>EIZEN: Credo che questa sia la parte in cui ti addormenti.
3nlglb3v9tfxo <char>EIZEN: Se ti svegli, non ti piacer~e0 quello che vedrai...
17w3s6g7i4pel <char>EIZEN: La mia tartaruga ti ha appena ringhiato contro.
1t9vjo5huy6mb <char>EIZEN: Non ~e8 una fiaba, ma non ~e8 neanche la realt~e0.
1i95fc4dihem5 <char>EIZEN: L'Angelo della Morte desidera vederti.
21n6zbihn4wiu <char>EIZEN: A questo punto il mio Angelo dovrebbe evocare i suoi servitori. Ma forse non succeder~e0.
2sf8apxjln7x9 <char>HORACE: Pribi sta preparando qualcosa di grosso... Se non la abbattiamo, nessuno di noi sopravvivr~e0...
2zr9id6f8hdrp <char>KARRINA: vI vEnDiChEr~d2... vi VENDICHER~d2.. vi...
3vec0kry4p3ec <char>KARRINA: mAmMa, SoNo A cAsA!  !!  mAmMa? cHe SuCcEdE? cHe cOsA ~c8 sUcCeSsO aLlA mIa cAsA
1hh3d9g11nyos <char>KARRINA: cOn Me In GiRo Le StRaDe SoNo SiCuRe!!
2sewtw6cymbu9 <char>KARRINA: lA bIbLiOtEcA nAsCoStA... ~e8 ApErTa?? pErCh~c9... MaMmA?? PaP~c0??! cHi... SiEtE... vOi...???
3vp8xqmvfsl66 <char>KETA: Dobbiamo sconfiggerlo in fretta, altrimenti...
34pvow93yfv7y <char>KIERAN: cLeAr, dObBiAmO tEnErE d'OcChIo eDeN. sTaNnO dIvErGeNdO.
1luhjxtin6zyl <char>KIERAN: eDeN, lAsCiA sTaRe QuElLa RaGaZzA... PeNsA aLlA mIsSiOnE...
0dl0ocp3irupz <char>KIERAN: eDeN... dAi... pErCh~c9 tI sEi SpInTo CoS~ec OlTrE?
2ag1n190xpwzt <char>MADAME X: Questa ~e8 la mia ultima resistenza...
3v8cqspex2c44 <char>NASTASIA: A Deoxys non resta molto da dare, ma possiamo ancora aiutare!
008gx0kn4mw9n <char>ODESSA: Il Principe pu~f2 comandare i mari stessi. Come si addice a un Principe! Purificati nelle acque sacre di Kristiline!
17n9lexk2b0ro <char>ODESSA: La coda del Principe del Mare risplende. Lasciati accecare dal suo bagliore!
0mz782lfoik62 <char>PERCIVAL: Sono davvero io il mostro, qui...? O sei tu?
3o7ujocrgd47z <char>PERCIVAL: Un bis non baster~e0. ~0aMewtwo, perch~e9 non usi un bell'Inibitore?
357yrpioxt4oa <char>PERCIVAL: ~c8 chiaro che questa strategia non funziona. ~0aChe ne dici di cambiare tutto?
1ipg6ddabpxha <char>PERCIVAL: Ma... Com'~e8 possibile? Melmetal, riprenditi! Subito!
3mmr3a60w56mi <char>SPACEA: Basta... BA... STA!!!!!!!
20sg8usvobw1a <char>STORM NYM: Avrei dovuto occuparmi di te prima che diventassi un problema cos~ec grosso...
0r3pz025qhewo <char>STORM-NYM: Posso ancora vincere... Posso ancora vincere! Te la far~f2 vedere! La far~f2 vedere a te e a tutti gli altri!
3eey2ykyu36d6 <char>STORM-NYM: Impossibile!
0ep2pqj74jxtu <char>STORM-NYM: Regina Nihilego! Vitus! Che cosa state facendo?! Non sapete fare niente di giusto?!
27o8niw5ndlag <char>STORM-NYM: La tua ribellione ~e8 divertente, ma inutile.
07oxlqhkg0c43 <char>TIEMPA: Il destino si inchiner~e0 pure a te... MA IL TEMPO NO!!!
2kcay5vwsnrna <char>TIEMPA: Basta un solo errore...
1xzm47u09lbwr <char>TIEMPA: Stai perdendo il tuo tempo, Interceptor...
3opoiikgnd9nc <char>V: Mi dai sui nervi. Alziamo un po' il ritmo.
10m6rejzcdhjf <char>VIVIAN: Quel Deoxys ha evocato un altro meteorite... Dobbiamo fermarlo prima che distrugga tutto il Percorso 4!
1jge4wl6oqxuj <char>VIVIAN: rIpArEr~d2 tUtTo CoN zYgArDe
13l7r70ekzc6k Un senso di calore emana da Rift Chandelure...
20e1ou99dyj46 Un nuovo mondo sorger~e0 tra cinque turni...
1487u3cqanilo Un riparo di sabbia protegge Rift Hippowdon!
1d9nsm9h0ddaw Un odore dolce e nauseante ti assale il naso...
2xouni2d0ynho ADMIN ha tratto potere dalla terra...
0gj9mohyyp7mb Alakazam sta concentrando nel suo nucleo tutta l'energia psichica!
2u3gcopsq1roe Tutti cedono al dominio del Burattinaio...
02xcpojosflba Un finale Aereo! Shiftry porta la lotta in alto nei cieli!
0nz8i5xht7uja Azelf ~e8 avvolto dal fuoco infernale!
39waght55q0xm Attenti alla maledizione del Faraone!
3e1scjag210wk Buneary ha scosso i fianchi e messo il broncio!
1yg6tv1lc1n4z RAFFREDDAMENTO...
1535v4pfpl5ni Sapresti battere almeno un Pidgey? Probabilmente no.
10g1gy40z12yz Carnivine ha ballato il jitterbug ed ~e8 diventato di tipo Coleottero!
3l6lh825sq743 Carnivine ha ballato la robot dance ed ~e8 diventato di tipo Acciaio!
19dcacsjr3wco Le Cellule di Zygarde iniziano a creparsi e a staccarsi...
39akacxdkxz8g Coalossal si sta arrabbiando!!
386d7e43qqucq Conkeldurr ha costruito una citt~e0 in miniatura per la rabbia!
03b6ye9j1utak MODALIT~c0 DISTRUZIONE ATTIVATA!
1iu4agilfiap2 Particelle di dati brulicano tutto intorno!
35py8638k3gne Deoxys ha cambiato forma!
0y11hfdb6cpz6 Non dormire... Non svegliarti...
0omacxnug3a81 Dragapult inizia a disperarsi!
2tdk70nzqq0lv Dufaux ha provato a ripararsi...
38wcp0m9ty4zc Dufaux ~e8 uscito dal suo guscio!
3enjf3jw3v1w9 Duraludon ~e8 concentrato!
0nf85quc42lf6 Dusknoir sta per venire alle mani!
31yzqfqqq5s4a Il Distruttore di Terra riduce il terreno a una landa desolata!
2sbww3gnbr1g1 D i v e r t i m e n t o c o n i l b r u t t o f i n a l e d i t u t t i
09jd8lyho7iw9 Si sono formati vortici di fiamme!
03ow1uwqvnc41 Foehn prende Mistral per mano! Lottano insieme!
1tspav7t3oi05 Foehn si mette davanti!
17heh2m195ude Garbodor si ~e8 ingozzato disperatamente delle rocce vicine!
3heexlsw8duov Garbodor si ~e8 ingozzato di bacche marce!
32y6modsqqs0n Garbodor si ~e8 ingozzato di rottami!
1tcsk1t2jrdkh Garbodor ha cambiato tipo!
3chxon6tmtr23 Appaiono ingranaggi dappertutto!
2u9alctzzmgwt Giratina ha tratto potere dal Mondo Distorto!
0ym2czszno195 L'aura di Giratina ha avvolto il campo di lotta!
3mzwwn7hgk3z9 L'aura spettrale di Giratina ha ridotto i valori offensivi!
0pumam0vak6c6 Groudon ha evocato violente eruzioni!
2el0492264uqc Stancati...
3v6ypep7vk3kd Kawopudunga ha cambiato tipo!
3s0nmf6lu3eaf Kyogre ha lanciato un ruggito terrificante!
2c6y4ffgb02mb Kyogre ha evocato una tempesta e allagato l'arena!
3mewfxranrn76 Latios si ~e8 trasformato!
3mam4u85w7692 Lena d~e0 tutto nella sua ultima esibizione!
3nlzcha00n3ru Lunatone ha preso il controllo!
1ujh1jv0vlvmb Lunatone ~e8 disperato!
15tzjd32zuzct MADAME <char>X: Vediamo quanto sai adattarti...
29gmrv7kotpk2 MADAME <char>X: Nessun rimpianto.
3isz5lvr8acsf sIgNoR LuCk pErCh~c9 nOn SoNo BaStAtO...? nOn vI hO dIvErTiTi?!
1awevrqrt8gog Madame Shogun d~e0 tutto in un'ultima frenesia...
11q2a0faomuoe Madame Shogun ha cambiato posizione!
0b6c0b4yz761l Riaffiora il ricordo di essere bruciati vivi...
19fiwy43hy5ul Mesprit si ~e8 circondato d'acqua!
0hwu3zojuc3sv Mistral spinge via Foehn!
32wtrrzl1nzdw La signora Scizor si ~e8 separata!
0tx05j110tsd3 Incubo...
0ov3a65g7lrxq Nihilego ha sviluppato tossine corrosive!
1trbf6sjp3xvw Nihilego si ~e8 ricostruito!
0tve9dpb4sqjf Nessuna fiaba...
056rd2fiain3f Pulse Musharna ~e8 diventato tutt'uno con gli insetti...
00v4mkuridfns Pulse Musharna se ne sta pigramente sdraiato tra i fiori...
1mhmg6nugke27 Pulse Musharna ha dato un ordine di difesa!
0l1v3lwokb9hj Pulse Musharna ha dato un ordine di cura!
05xucvhavvyk1 Pulse Musharna ha dato un ordine di attacco!
0zetd0py7dr5i Regirock ha tratto potere dalla terra...
2nmes05qst0yc Regirock si ~e8 indurito!
32bbjr70gnbcx Registeel si ~e8 indurito!
2d3roef9k0z8f Rift Aelita sta armando la pistola...
0axgwhi0kjk6a Rift Aelita ~e8 alle strette...
10r4fjr83l43z Rift Aelita ha lanciato uno strillo lacerante!
02syb14fgolkw Rift Ferrothorn si ~e8 liberato da ogni freno!
1pmjlem8yk091 Rift Ferrothorn ~e8 fuori controllo!
1jgd1udcl4rjb Rift Galvantula ~e8 uscito dall'uovo!
0pzfbrl3fz5h6 Rift Gyarados si ~e8 messo sulla difensiva!
17sorlwj8ovp3 Rift Gyarados ha cambiato tipo!
2d18ynyaimf5l Rift Hippowdon ha espulso tonnellate di sabbia!
0dureu7dzfndz Rift Hippowdon sta bruciando!
2f904jc1585ze Rift Hippowdon ha sparato sabbia dappertutto!
03apxbzbuzsvq Bacche marce rigurgitate sui tuoi Pok~e9mon!
0dz5aaz4r6fbm SEQUENZA DI AUTODISTRUZIONE ATTIVATA!
3ft0alhbrppdz La sabbia turbina tutto intorno!
2gh1trbejwgsx Diverse teste hanno divorato delle bacche!
3oszsufs2w1kz Il potere di Shadow Mewtwo cresce!
3d90whvniz2xm Tempo Frantumato inizia a disperarsi...
39s8aj3mhbf4l Shiftry perde di colpo il legame con la flora...
3aor9cabb5mh0 Solrock guida la carica!
2a31g5qdfur73 Spacea ha distorto lo spazio intorno al campo!
355yt0g4njezo Tapu Koko ce la sta mettendo tutta!!
1ef8v8w910b6o L'Angelo della Morte ha sguainato la falce.
27h9s4ysb7l5o L'Angelo della Morte ~e8 in preda alla furia.
17k5zdcmetghe L'Angelo della Morte sta attingendo potere.
10xuyx6jffqw2 L'Angelo della Morte ha evocato dei servitori.
3sn50a8g129n1 L'Archrift ha cambiato tipo!
0eg3gs1z5smdr L'Archrift ~e8 molto motivato!
2dz5hiv1rd8kd L'Archrift ha rinforzato le difese con una ragnatela!
2u4ial6lwp9uh Il Distruttore di Terra mette su massa!
3p4nuysmqs0o2 La zucca di Halloween si ~e8 accesa!
3ob1onc6wzqf9 Il Re dell'Acqua ha tirato fuori i CANNONI!!!!!!! OH OH!!!!
0frpj1t296wdb Il Re dell'Acqua flette la mente!
056hybv2hi072 La Regina dei Klinklang sale di giri!
2nc3lzlfmch9j La Mostruosit~e0 inizia a disperarsi!
1gxpniwrkgqlf Il NANO DRIVE sta per chiudere la lotta...
1iqkwhwy2oviw Il NANO DRIVE sta pianificando...
352h1bduubr6f La coda luminosa del Principe inizia ad affievolirsi...
2g4koms05q6xv La Sentinella ~e8 fuori controllo!
3qra2j5p19s01 La Stella Cadente scintilla!
0s5zxpv05vkpb Lo Stalker adotta una nuova strategia.
1vkt0419rc7ch La Tempesta ~e8 cambiata! 
2xdj5c7wig7sl La Strega ha lanciato le sue maledizioni!
3k10sysfgwn8f La Strega ha evocato fiamme spettrali!
3j85mp0fhhmku L'aria ~e8 fredda e umida...
2jro23naij7g0 L'arena si surriscalda ancora di pi~f9!
0x62eaerr90sl La nebbia aromatica ~e8 rilassante...
3oogzoeliwz4e L'inferno di fiamme ustiona i tuoi Pok~e9mon!
0z5lcms16a46b L'uovo ~e8 rinforzato da fili tossici...
2v82q4s8lkddp Una sensazione di esplosione imminente ti corre lungo la schiena...
28k2l1ku789zo L'elettricit~e0 statica si sente dappertutto...
0r1g9lvmxlal4 L'aura draconica del re ~e8 opprimente!
1wnp7rn4o32r2 La citt~e0 in miniatura ~e8 stata distrutta...
2oreviiz6gwjt L'inferno di fuoco della regina ~e8 travolgente!
01cglkq7no9w7 Il ritmo della musica ~e8 cambiato!
1nw1meo3ta3pt La tempesta di sabbia indebolisce i tuoi Pok~e9mon!
0qmro7r8rbswn Le sabbie ardenti hanno provocato scottature!
0na7eph46364s Il vero incubo ha inizio.
3vgwvk9bb7nzz Le sabbie vorticanti sono roventi!
01k16cikuy3vs I venti ululano pi~f9 forte di prima!
3h2pm3v60ie4z Tiempa si concentra sullo scorrere del tempo!
1lg1q8ui728a4 Tiempa sta distorcendo il tempo intorno al campo!
0um8emv9e8mkz Tiempa rallenta i movimenti!
1i9rs02p79z0h La concentrazione di Tiempa ~e8 stata spezzata!
0y2imto9544zv Brilla, brilla, stellina...
16dat35fcojml Tyranitar non si arrender~e0 facilmente!
29zjuofejd3a4 Uxie ha tratto potere dalla luce delle stelle!
2q91x6i1c51b8 Volcanion sta perdendo la motivazione...
0xk618rj0tdd1 Lucertola Matta ha cambiato tipo!
2e566dpyrvwth Accogli la fine...
100m9pfey1p8u Si stanno formando dei mulinelli...
38o2dj56lyrpk I mulinelli si sono formati del tutto!
2ni1t42rqfal3 Ti... ricorderai anche tutto questo? 
0gu5l5n3rvgg8 Xurkitree ha preso fuoco! Ora ~e8 di tipo Elettro/Fuoco!
2e1mhhixpuqkm Senti lo sguardo della morte in persona su di te...
26uqt53mwrfe7 Yulia si toglie con eleganza la polvere dal vestito e ricomincia! Ascolta il suo canto del cigno!
073gbjywsynr6 un Vir us d av  ve  ro 
0w9el9ii7hb42 tUtTi I bAmBiNi rIdEvAnO e GiOcAvAnO cOn Me... nOn ErA aBbAsTaNzA?
19bug3wv5ha4d tUtTiAmAnOiMiEiTrUcChItRaNnEtE........... 
1m5jmo4sssemk oUu.... nO.....
2y36fp7d7kdd2 Rocce fluttuanti schierate!
1ey0o5iji2guc ADMIN si ~e8 ricostruita.
1cqxw7y7nd1wx La Regina resta del tutto impassibile!
08gmb5rrhyn05 La Banda dell'Immondizia si ~e8 avvicinata!
31ryw7nrwg27q L'elettricit~e0 pervade l'area!
1bj0la1c735e7 Il campo di lotta ~e8 stato portato in mare!
2o58o52eup7by <char>ODESSA: Il Principe pu~f2 comandare il mare stesso. Proprio come si addice a un Principe! Purificati nelle acque sacre di Kristiline! 
0p25p8tj61aia <char>TIEMPA: Basta... BA... STA!!!!!!!
1khwyxabh2a5f <char>V: Tu... La nonna aveva ragione su di te. Adesso basta.
0tz4jn81vd5mm <char>MAGO XEN: Nel tuo ultimo atto, fa' ardere il tuo odio!
100maxt5qb6tc <char>MAGO XEN: Fa' che conoscano la paura!
2ds7fdoazhbec Aelita ha lanciato uno strillo lacerante!
2ij2u7e6az3p1 Belial ~e8 alla sua ultima resistenza!
3pkhnq5xt8jza eRo CoS~ec SoLo, mA tU mI hAi SaLvAtO...
14vcbhtatc7xs Mesprit si ~e8 immerso nell'acqua!
19a5yr1si4crd Shiftry prepara la sua lama...
26akng8vtlvvm L'Angelo della Morte sta evocando potere.
2aqa1poy2lp1k Tiempa ha distorto il tempo intorno al campo!
1oz2e9sda6v15 Il potere di Yveltal sta crescendo. Chiudi in fretta!
2prliyv19mkwn Foresta di Goldenwood
0rmgvklv7qazq Castello di Rudra
2zpofmms1xjtw <char>BARTZ: Subito, signora!
159nlnnmwuopu {2} ora resiste all'acqua e ottiene Assorbacqua!
3a8q7y9rrqode La villa ha cambiato forma!
0a59f4hhom4pw {2} ignora gli ordini...
3gwgkyon2x5i2 Le Psicolame di Nim hanno disattivato gli strumenti dei tuoi Pok~e9mon!
0wpp1op1n76dq {1} ha creato un Riflesso!
1g0sq5qi797uq {1} ha creato uno Schermoluce!
3vfjqsbud85dv Le dimensioni si sono distorte!
35blbjaw3abx9 <char>ODESSA: ...~c8 questo il potere di chi ha sconfitto Angie!
03ler06lgwymb {1} ha alzato una barriera che respinge gli attacchi fisici!
0gv5wur4o4whv Una forte sensazione di sonnolenza...
0y9ahhlstd5yy Delphox ha previsto un attacco di fuoco!
0jahvwe1fpw5o Un campo elettrico si ~e8 riversato sul terreno di lotta!
2zqkhrgb79492 {2} inizia a fluttuare nell'aria!
3521rbcpdb5h3 NESSUNO!
3q8hd9yf25bjz Riva Azzurra
3uhvldirgng9h <char>SAKI: Aspetta, cavolo, non ~e8 questo!
0u68ylmfq6he8 <char>SAKI: Forza, ~e8 il momento del D-D-Duello!
19gvquh8rjxh2 <char>SAKI: Il preferito della nonna!
2d7ltxq73j833 <char>SAKI: Nel dubbio, si torna al buon vecchio classico!
390fwsew695zf <char>HAZUKI: Un cambio di scenario, un cambio di posizione.
26npp1so35q37 Percorso 1
2cxlzi5pbe07z Registeel ha alzato lo Scudo di Antimateria! ~0aLe mosse senza contatto sono indebolite!
0hmem8vb6aocu Un freddo estremo ha avvolto il campo di lotta!~0aIl Ghiaccio Perenne inizia a crescere...
1vg75pgyyka1k l'inizio di tutto.
0sb4vm47ozrt6 Due met~e0, un solo intero.
2gm9jrx5ka8ie Un riflettore illumina il lato sinistro!
04jv7kkk4vj8z Margine di Seaforge
2x531cznhh8rn Re Vitus
0w9io6xtane0m ERRORE INTERVALLO DATI
048hkciahgxsz Re Ieisel
0x7sqo7f2q6nu <char>VITUS: Una pallida copia, ma dovr~e0 bastare.
3t1dt0lfkgyej Chien-Pao ha creato una Salvaguardia!
0gueo2vck20mq Chien-Pao ha creato una Nebbia!
0gcthe3mbdb3q {2} ha riversato il suo rancore sul bersaglio!
0vfw4g7dpllnl {2}: i suoi residui di sale sono balzati sul bersaglio!
0vt2tns425nfx La tempesta ha portato un acquazzone!
3tc1calj475zd L'acquazzone ~e8 svanito...
1asjbmvlyrh1v Un fulmine colpisce e infligge danni pari a 1/4 dei PS.
2sxv79yprov50 Un fulmine devastante si ~e8 abbattuto sul campo!
3bps5p2lyxk0l <char>NEVED: Eravamo preparati a questa eventualit~e0. Manectric!
1uu262teev2u0 Huey ha infranto una strana fiala...
26wkml5npjlt7 {2} verr~e0 cancellato tra 2 turni...
3ji9kvo65479m {1} si ~e8 avvolto nel Magivelo!
3e4h1a86w7bk1 Una maledizione colpisce la squadra avversaria!
0q6wldpi9wqae Le dimensioni sono cambiate!
133mt9woybaj3 Fielepunte sparse sul campo!
1b5dzjlgp8wr3 Latios si ~e8 potenziato con la sua energia draconica.
3f8colmpkk209 Belial si ~e8 avvolto nella Salvaguardia!
3hkcnoe9ugl7t Gusci d'uovo rotti si sono sparsi ovunque!
0ixk2wyi2xthc Punte sparse sul campo!
1clozyna0wy5m Gardevoir si ~e8 protetto in fretta!
3agrc6ve2cezl Riflettori su di lei! Ammirate la sua meraviglia!
2ehfqlwf2o65f Degli irrigatori spuntano dalle cime degli alberi! Scende la pioggia!
3bwddyba8jaes Il vento si alza con forza!
0cvppw2flpkwl Il sole oscuro ti brucia la pelle...
3c1gf6872nwpa Le schegge del meteorite in arrivo si sono abbattute sul campo!
1jjg7p6w4boys Punte nascoste sparse sul campo!
1sqh84tnrc7xh Le tempeste di sabbia continuano a formarsi...
0q8uyambt2eup Fielepunte schierate sul campo!
2t0bancd6g5aw Il fuoco emette una luce intensa...
37so71psw8tol <char>EIZEN: La mia tartaruga dice che ora avrai ancora pi~f9 incubi.
1oxbnxwq0von6 <char>EIZEN: La mia tartaruga dice che ora avrai degli incubi.
3osdqp8wyul01 Rift Ferrothorn ha alzato le difese!
1j6gcqumiftiu Ora dormi, con questo trauma che ti toglier~e0 il sonno!
1wrnu8jfukwbl La sabbia emerge dalla Tempesta!
3uz0k7s5c95y6 Piove dal cielo?
3utascmu9cb3g Il fuoco avvolge l'area!
295s0g8ftq8tq La Bestia del Karma si ~e8 collegata al Nucleo!
0i86rhqrwv41h La Bestia del Karma si ~e8 avvolta in una fitta nebbia...
1t5d9s8833qgu \se[]\c[11]???: Eh?\1
2iilqeoa6lp4k \se[]\c[11]???: Pensavi davvero che te l'avrei lasciato fare?\1
1saheou0gxs5c \se[]\c[11]???: Chi credi che ti abbia dato la possibilit~e0 di <i>Ispezionare</i>, tanto per cominciare?\1
0ipqs34u0vryu \se[]\c[11]???: Ma,\|\se[SFX - Blip] se vuoi proprio oltrepassare cos~ec i tuoi limiti,\|
3vpzmmzg1xcfj \se[]\c[11]???: ti rimetter~f2 semplicemente nella tua gabbia.\1
29gdt0mn0e8df \se[]\c[11]???: E poi, che cosa pu~f2 fare un uccello a cui hanno strappato le ali?\1
1k2vis4fc296n NON SI SFUGGE A COFFEE GREGUS!
3a5nrgtogl6sm Ti senti altamente infiammabile...
04fabnfy69mlx La morte ~e8 imminente...
2znse663c15cu Le abilit~e0 sono state annullate!
0dllv11k7046n La Pioggia scende a dirotto!
1iw4rxfz777ls Ice Soldier si ~e8 avvolto nella Salvaguardia!
3dl89jszam6vy Uxie si ~e8 avvolto nella Salvaguardia!
3335h9k4sa738 Mesprit si ~e8 avvolto nella Salvaguardia!
0if69zxqdfvme Azelf si ~e8 avvolto nella Salvaguardia!
2jf18or3xdq41 Uno strato di Punte ~e8 stato sparso sul campo!
1rg5n50uksjms L'enorme massa del Distruttore di Terra ha trascinato la lotta al suolo!
3htqjjweom148 L'acqua della palude avvolge i Re!
1oues2k7miqzx I Re sono velati dalla nebbia.
1k2bc9ayca7rv Deoxys ha creato un Riflesso!
3uik7yr5c9kpn Deoxys ha creato uno Schermoluce!
3cnw1iu2xcx73 Tyranitar ruggisce e solleva una tempesta di sabbia!
0u0ts5b5otuq2 I tuoi Pok~e9mon sono diventati altamente infiammabili!
3pdf7aml5e9jr Un acquazzone improvviso!
32bptiwuut4ql Una luce solare intensa cade sul campo!
186uzgl902rf4 Lo Stalker ha sparso delle Punte difensive!
0atly1aw5sknu Lo Stalker ha disattivato tutti gli strumenti!
1nzlvj3s8nuqb Lo Stalker ha disposto delle rocce difensive!
1yzlmllvubzmb Le parti meccaniche di Cadarellia sembrano guaste!
1bh1rhzjvt9df Il Mago Xen ha evocato Levitoroccia!
0nkl0h7kst9l6 In un luogo laggi~f9, molto tempo fa.
265o8mklfe006 Assegnato a Vitus.
0k04dptlc5aac Yveltal ~e8 sotto tiro. Non pu~f2 evitare gli attacchi!
18x61v5evk2bf Una bufera di neve ha avvolto l'arena!
2d38qtdyzbuyi Una maledizione colpisce la tua squadra!
2wro2gsqx2dyz Una luce radiosa ha avvolto l'arena!
2vku625lk4bb9 Madame Shogun ha evocato una barriera contro le mosse di stato!
3kxm4lvcj0yzx Madame Shogun ha preparato una trappola!
08rcsim3g32me {1} andr~e0 KO tra 2 turni!
0ufl0vpqngqaa Il vento si alza all'improvviso!
2k65roa3veg6f I venti della tempesta sono piombati gi~f9 ruggendo!
16s01z1olr77h Absol ha cantato una canzone di rovina.
0j97micyewoy8 Lo spazio circostante si ~e8 deformato!
3ihdkzqebyj2q Yveltal ora ~e8 di tipo Buio/Fuoco!
324ylvgfk37il <char>SAKI: Ma questo ~e8 un classico!
0gvc9jb6a0d4d <char>AMBER: STRONZA??
1ibq50sr6x4w9 {2} si ~e8 avvolto nel Magivelo!
3qlyt4wcnbc3u \PN ha trovato una Cellula di Zygarde!
1qkvee3lwmz74 \PN ha messo la Cellula di Zygarde nel Cubo Raccoglitore!
2zc9sgkrvmil7 Esca Standard $2.500
39521y839etdh <i>In che epoca</i> siamo?
3iskbxsliln9c Quello che ~e8 venuto a Reborn a cercare macchine PULSE rotte.
2ccxt5muj1pki Qui sono tutte persone trasformate in pietra...
2t5dhzhigbbba 2~b0 Livello
0bkdz23opekhc E non solo: nel casin~f2 puoi trovare degli sponsor che puntano somme enormi sulle tue prestazioni.
3uu9qvfwki1et DON CARTO: Far~f2 da sponsor alle tue lotte per guadagni x10. Va bene?
21nyqvvtjkrrr DON CARTO: Ottimo. Buona fortuna con le tue lotte.
32untgkfxhl03 DON CARTO: Ah, beh... Per voi due l'offerta ~e8 sempre valida.
1bgnfrw9ojt7b DON CARTO: Capisco.
234o6s0dar0ck DON CARTO: Accidenti! Beh, ecco la risposta!
0exdyxpolsso8 DON CARTO: ...Capisco. Le mie scuse. Lascia che mi faccia perdonare.
0jpun05gj2165 AELITA: Non conosciamo il codice... Qui ci conviene rinunciare.
285cg8os3sf1o Pare inoltre che, se esposti a Erbe e Rametti dello Specchio, possano insegnare queste mosse ad altri della loro specie.
2snd1ye9sezfm Tra due settimane da oggi avr~e0 inizio il Torneo dei Sogni.
3ncwjxuyt7s3s Salvare sua figlia e \PN vale di certo il rischio.
1er5dlxuma4o7 Lo voglio <i>davvero</i>.
10sp784strab3 "Strumenti Lotta Pt. 5 | Timbri necessari: 7\nTimbri attuali: \v[348]."
0qtxcpgkzfq26 Qui nessuno riesce a stare fermo, e c'~e8 <i>sempre</i> qualcuno che tormenta qualcun altro.
0llcepbvqzmhg ERIN: Se ci credevi davvero, allora forse <i>c'~e8</i> ancora qualcosa che non va in te!
1p5v2oj7fni4v \GOttimo!\nEcco il tuo Pok~e9mon.
1w3646dpa0e01 La tua squadra ~e8 tornata in forma!
06zbwiqy2hs5e CURA DELLA SQUADRA...
03gh23qjh621y Gli Allenatori esploravano Terajuma e raccoglievano Reliquie come prova della loro spedizione.
3tgfqli09a2ew Cose cos~ec le ho viste solo nei film. Speriamo che siano pi~f9 sicure di quanto sembrano...
1bbo44okbrcue Non mi stupirei se di conseguenza considerassero \PN una minaccia.
2p5plpu41ruhj Sto lavorando a una mia invenzione molto speciale, ma mi serve un Upgrade...
29hmpkqgsi0z6 Se mi dai un Upgrade, ti dar~f2 la mia invenzione speciale!
1futq2qp913nw Hm? Non mi sembra che tu abbia un Upgrade...
18pk14tgue1hw Grazie per l'Upgrade e goditi la mia invenzione!
00zgsx5lnpyvj Non aveva alcun legame con i crimini segnalati, quindi l'abbiamo lasciato stare.
0wgzu42sci1wj MAYBELINE: Dopo aver sconfitto Chuck, sei riuscit\gg[o|a] a catturare un altro compagno per il tuo viaggio!
2ubx4y9buspnd Se continui su questa strada, Terajuma cadr~e0 in rovina-- Questo ~e8 certo.
2lrl3rpetpjdu Quante morti inutili di innocenti ci saranno, se dovesse accadere?
1qva6ldvqq33u Prima mi mandano via, poi mi chiedono di eseguire questo stupido rituale...
11nvznycx3ate Mi piacerebbe vedere un Pok~e9mon di tipo Lotta. Hai qualcosa del genere?
21hmpmwyqj75h VENAM: S~ec, stavi proprio per dirci che cos'~e8 successo a Saki e agli altri. 
0i4d4ugq1lbss C'~e8 un guaritore spirituale, da qualche parte a Grand Dream City, che potrebbe aiutare Aelita. 
2m7pt29mxf5w2 AMBER: Abbiamo dovuto svuotare il frigo, perch~e9 saremmo state via per tantissimo tempo.
0hcspb51fxni2 So che cosa si prova a essere soli al mondo. Mi sono trovato nella stessa situazione.
1qnqea83jqmz9 TESLA: Mi servir~e0 una mano per montare il proiettore, quindi se voi poteste...
3at7t9q3ques0 AELITA: Oooh, non ho mai fatto una serata film con gli amici! Che emozione!!
19o6vdonjm228 Vorrei solo che Tapu Lele avesse guarito anche gli altri... In fondo hanno aiutato a liberarlo.
2gn916hn8o4ng Ma abbiamo pi~f9 o meno lo stesso potere politico di un Tynamo randagio nella Cava Pietrelettrica.
2rspptoo0n429 A questo punto credo che tu lo faccia solo per darmi sui nervi, e indovina un po'?
0kwhn3oucnuhi O qualcuno se ne uscir~e0 con una spiegazione comoda, tipo "~c8 stato Tapu Lele".
2ex7wxf0medpj Non serve rimuginarci sopra. Vogliamo dirvi che abbiamo recuperato la Reliquia dell'Oceano.
2py1bhdmda3hz Se ci siamo riusciti una volta, possiamo rifarlo. Anzi, per me sarebbe la quarta...
26se9l3lmw3kq VENAM: Se ~e8 questa la nostra stanza per i prossimi due giorni, allora ne ~e8 valsa la pena.
376dcr760ngfu A proposito... Sono sicuro che presto farete conoscenza con Bladestar.
39nfdh5a3bqvq Quando verrete tutti a vivere con me, le vostre azioni influiranno su come mi vedono gli altri.
0wqed07azi506 Sentite, la chiamata sta per finire. ~c8 stato un piacere conoscervi, ma devo scappare.
25473kb4s6ncx ~c8 con il cuore pesante che annuncio che il nostro caro Capopalestra di tipo Volante...
0vrlvs5pidp95 MELIA: Credo che in parte sia il fatto di non sapere come stanno queste persone.
004ewfyhicik3 ???: Mi chiamo Anju Carnelian. Sono la figlia di Angelica e Din Carnelian.
2pwrcxm2o9ogs Sono cos~ec felice. ~c8 come una fiaba. Un giorno che non credevo sarebbe mai arrivato.
261a30n7wko0m Hanno detto che si sarebbero separati... Non potevo lasciare che mi abbandonassero di nuovo...
2tv6pig5ysx7o .ittepsa e idraug im ehc onuclauQ .ocilppus it ,imarebil onuclauQ\^
006tl23ab1uwv Ma ora che siete tornati, possiamo riprenderci l'isola tutta per noi!
0ho6kiqo8ii5g Molto meglio dei tappetini per il mouse di Castform dell'ultimo festival, non trovi?
2lc7tougfjgpy Mi sono avvicinato ciondolando e ho toccato l'uovo. In quel momento ha iniziato a schiudersi!
3rxudh27ec5vs Ridatemi il mio Miltank e forse prenderemo in considerazione l'idea di restituirvi le vostre preziose truppe!
1jq58u8idvuxz MR. LUCK: Quell'affare sar~e0 pure finito prima del tempo, ma io sono ancora in gioco!
08di1uj2sskez PATTY: S~ec~ec~ec~ec~ec~ec~ec, quindi mi sa che lavorer~f2 per questo tizio ancora per un po'!
2vwu5v0ltm1o0 PATTY: Oh, vedila cos~ec, capo! Hai fatto una buona azione...\c[6]\ts[2]GRATIS!
3j47oeb9e6r79 AMANDA: Oh no... Che schifo... Non pensavo che sarebbe andata cos~ec male.
077x64xga835z KELVIN: Hrm... Per costruire questo ponte servono molti materiali specifici e speciali.
2mlde69lbc6lh APRIL: Aspetta, Kanon... In realt~e0 c'~e8 una cosa di cui vorrei parlarti.
2bxbn2uejx5w8 Sali le scale che portano in soffitta. Vedrai che le mie storie non mentono.
0won5u8fwp5cv FLORIN: Oh! Uh, sono il capo della GEPA! Il Grande Ente per la Protezione dell'Ambiente.
2lb7luxhnwouj Cura totale della squadra - 100 T
203a859zhj1xa RHODEA: La squadra di Florin ~e8 strutturata in modo che ogni Pok~e9mon copra gli altri.
1mnuhdiwyx93t ANJU: E ho fatto creare un cimelio su misura per me e la mia famiglia sull'Isola Kristiline.
2f0q8jhuyj3gj HUEY: \v[12] sta bene?? Dimmi di s~ec. Mi viene da vomitare. Oddio, sto per vomitare.
042whos1j41vw Hai pensato almeno ai tuoi cittadini?! Che cosa avremmo fatto se le cose fossero andate male?
1dn6bdd3htlrd Ultimamente succede qualcosa di strano. Alcuni dei nostri Miltank sono spariti...
0wmh86tsq7rut FLORA: In queste udienze sono state dette molte cose terribili su di me.
38euw9zevtjmc Hm... Vedo che hai parecchie medaglie. Sei forse tu l'Allenatore che sto cercando?
2fu0h3ezv3e6c Ovviamente il caso pi~f9 famoso ~e8 quello di Rune, professore alla Axis High.
2my1lvgat1dkl Eh? Non l'hai sentito? Pare che fosse cos~ec stanca da cadere e battere la testa!
3s05qn38cbkro Non ricordo di aver mai detto che fosse il mio nome. Solo che "Melia" andava bene.
2pnxasfdyq2mp Questo la rende in un certo senso mia figlia? Ah, l'albero genealogico si allarga ancora.
22zl5n8r0r1mv KANON: Eccovi, finalmente... Ero venuto a dire ad Alexandra che non vi trovavo.
0yyekh7g7117w ALEXANDRA: \PN, credo che questa torre sia ci~f2 che Nymiera chiamava l'Obelisco.
0481m7d0zx4ta Ora che ~e8 tutto sistemato, dovremmo tornare a casa e parlare di che cosa fare dopo.
1q4l5svx6dziv Ho toccato il pannello solo per vedere se succedeva qualcosa, ma niente.
19sh9lsuopa3n INFERMIERA: Sei in terapia intensiva. Sei stata vittima del fenomeno della pietra.
3fifw99aaxzjc ~c8 stata una lunga giornata di viaggio! Mi sto solo godendo il mio frapp~e8 in santa pace.
14xij3zbt0nx4 Pensavo che servisse a farci imparare l'individualit~e0, ma questo sembra diverso.
1jsetmtpgzd1a ERIN: Dovremmo indagare un po', ma non abbiamo molto da cui partire...
0nega4nc6z41g SABER: No, ~e8 solo che sembri il tipo che fa piangere gli altri bambini, tutto qui.
2smixerdui5hs SABER: Siamo vicini di casa e amici d'infanzia, quindi ci sono abituato.
28tjezy1vbqqs ADELINDE: Ah, quello era uno starter rimasto dal gruppo precedente.
02l8tg6jwmuip In realt~e0 ~e8 l'unico starter rimasto con noi per pi~f9 di una stagione della Lega.
0z4i7a9cva5pv SABER: Sicurissimo. La mia vita ~e8 stata piuttosto tranquilla fino a questa faccenda.
2r75yqr7mwp8t ENYA: Forte, ti sei alzat\gg[o|a].\| Vuol dire che adesso puoi fare la lotta in Palestra?
2er0t4kkbmelg E poi voi tre avete aiutato moltissimo a salvare la citt~e0, quindi il resto pu~f2 aspettare!
0l51qzkaf0rb9 SABER: Accidenti, che spavento! Non puoi iniziare una lotta cos~ec all'improvviso!
1794vqh2rniq1 Sono io, o il municipio ~e8 pi~f9 vuoto del solito nel giorno dell'apertura?
1vyh4o7qqad6o DRJENKEL: Capisco........................ Io............. continuer~f2............
217ikorohy81h Mi crederesti se ti dicessi che sono nato quaggi~f9 e non ho mai visto il sole?
3u2gs3yvflp0c ???: Ehil~e0. Benvenut\gg[o|a] nel Sottosuolo. Una diretta estensione di The Under, a Orre.
0vvf0iwewoqo4 PARTICIA: \PN, ti hanno trascinat\gg[o|a] nel fango perch~e9 questo stronzo si annoia.
2nhbvllrhagzs ANA: Deve aver tolto la corrente a tutte le uscite finch~e9 la taglia non sar~e0 chiusa...
1zn4hd32iepdl Oh, grandi Dei Minori degli inferi! Vi porto qualcuno di assai curioso!
10excw9jspucs Come diavolo hai fatto ad averlo cos~ec in fretta? E come sei arrivat\gg[o|a] <i>qui</i> cos~ec presto?
3ljv7sohviyep Non pu~f2 andare in giro conciata cos~ec. N~e9 qui, n~e9 in superficie.
1zcilcv2e3w4s Allora la corona ~e8 l~ec da prendere. Sar~f2 io la Regina del Sottosuolo.
3ds35mdfm51ow VENAM: Che succede qui?! Lasciaci andare, mostro!
1hjdjkmjb7j02 C'~e8 un libro che sporge. La quarta di copertina dice: \n"FENOMENI DI PIETRIFICAZIONE."
1hhjjg1lmalm7 Il fenomeno della Pietrificazione si verifica quando l'energia vitale di un soggetto viene prosciugata oltre il punto in cui il corpo ~e8 in grado di rigenerarla.
2b3qdowucutxi L'anima ne resta danneggiata e il corpo inizia a spegnersi, mentre il suo aspetto esterno si trasforma lentamente in pietra.
1mdg0ghbauiw4 In lotta, gli studi mostrano che un Pok~e9mon Pietrificato perde lentamente i suoi PS e non pu~f2 recuperarli in alcun modo.
1sbend2ib8g7m Si ~e8 scoperto che alcuni Pok~e9mon, soprattutto di tipo Roccia, ma anche quelli con l'abilit~e0 Cartavetro e altre, ne sono immuni.
1hfd3uwhhapvk Sentite, voi potete anche dimenticarvi di me.
3l57p4kf4g062 Di recente ci arrivano dei Rametti dello Specchio. Ne hai sentito parlare?
2rwmtmbefm4nh Sono versioni pi~f9 piccole dell'Erba Specchio di Paldea, pi~f9 facili da piantare e coltivare, e funzionano quasi allo stesso modo.
3bneks994m754 Fuori dalla lotta, s'intende. Ho provato a usarne uno contro Keta e, beh...
0gmr7ew4d10ja Comunque, se lo fai tenere a uno dei tuoi Pok~e9mon alla Pensione, potr~e0 insegnare una delle sue mosse a un altro!
04he7d9ms8tn0 A patto che l'altro possa impararla, ovviamente.
2pf7rlvybck37 Probabilmente ce n'~e8 qualcuno qui in giro. Provaci!
250kfszfwy872 \GOttimo.\nEcco il tuo Pok~e9mon.
1kmtt20b7si3u MATTHEW: Un Upgrade...
376tmttvlotud Poi devo prendere l'Upgrade e usarlo l~ec... 
3it5tzfpnziks Ricorda, ci serviranno 1 Pok~e9 Ball, un Upgrade e una Calamita. 
0wu3fcli4glkx Non so dove potrai trovare un Upgrade, ma le Calamite le trovi sui Nosepass selvatici. 
0f0wha2rr72rq ERIN: Adesso non ~e8 il momento...
0abr858ljxphs MAMMA: ~df~bb-~a7~e6~df~bb-X+3~a7-~a7~e6~df~bb-~a7~e6 ~a9-X+~a74~df~bb-~a7~e6~a9-X+~a74~df~bb-~a7~e6
2fi0nkwu0v1xy A Ana e \PN: Hola, como est~e1n~7e!
0r462y98p9164 L'ha scritto una persona di nome...\| Sierra?
1idoaqglcdzjp VALARIE: Scappare? Non fraintendere. Sto...\| Sto solo controllando una cosa.
04l8mocfjxnwb Hai fatto passare l'INFERNO <i>a me</i>.
1b43akjgvohj3 Voi non capite... Isha ha compiuto 45 anni da poco...
1d1bd4t6csiee Lei ci fraintende, dottore. Lo capiamo benissimo!
1ku6isbhz4h45 DAMIEN: Certo che conoscevo Adam. Era il mio migliore amico. Era.
1zg097jqt80oz ~c8 il Cristallo Timesplicer che Venam ha frantumato con Seviper...
1tl1jl4lb0m6n REN: ...S~ec, cio~e8. Non so che cosa rispondere.
3q1w5txudm6op CERA: S~ec, sei sordo, stupido cotton fioc?!
0v891f1lvwmib KANON: Hai me. Qualcuno che capisce la tua situazione.
3m7e71y5pa0eq KAREN: Ooooh, il piccolo Damien si sta innervosendo.
3hg7pff9wkm7e AELITA: N-Nim? Sei davvero tu?
2cwt8fm6c6v3k Ti dispiace se gli do un'occhiata?
1mdhw3mgrcj75 .ittag i ais inac i ais onoiccaip iM
0nwmvh7osk9ri AELITA: Hm... Okay! Se lo dici tu.
149tzghl786jr SAKI: Va bene, riproviamo!
0d0py07xstzba AELITA: Di qua non serve andare!
36c9lpgnixajo AELITA: S~ec! Lo sapevo! Entriamo!
2yf9667g001ov AELITA: Ehi, bestione. Stai bene?
2copc59hvrh2s RISA: S~ec, hai ragione, ragazzo Xen.
333wu2a2mif3s REN: Finalmente, dopo tutto questo tempo!
18sat974o1102 AELITA: Audino, che cosa c'~e8?
03b8txt9jjxfa Stavolta starai bene?
0up8vq8c2yqu5 Quindi dobbiamo cercare delle scale che vanno-
2hu5thblt0xho RECLUTA: Come mi hai chiamato?!
0jbugokslvi0g Dobbiamo... solo capire come.
3fl2cqoze9pu8 CYRELA: Allora non te lo meriti.
0hy1t0y6onk2c Siamo in una sala sacra, la pi~f9 sacra...
1a0ta0vkonjku Altrimenti non funzioner~e0. Chiaro?
386iw1mwui1oj AMANDA: Stai fermo e fai il bravo.
39ibew0uxodb2 Questa ragazza ~e8 di un altro livello.
2igm6vco6nlkn L'EMP di Amanda ha disattivato questo attacco!
0so39l1eg3rxm AMANDA: Avete avuto... solo... fortuna...
2qol6ak3pau8g AMANDA: Per voi ~e8 la fine!!!
2ahwsuz8xanh1 MELIA: Mi... Mi dispiace tanto, Erick.
3j0ucykwu7bq9 REN: Dov'~e8 l'acqua, Nastasia?!
0as6e5kocgiue ERIN: L'hanno fatto... tutti per me?
27gu940d0tjq1 Sono stata una stupida e una pessima amica.
196p32usqwbez Quanto all'ultima... ~c8 Venam.
25ve3o8ome0tx REN: Sono...\| tantissimi.
09tqbbg1kd3f2 Quei Corsola hanno dei coltelli!
0ovplqfuv6qqv \PN <i>troppo</i> forte per Goomink. Goomink non avere speranze!
07231exq51nzs AELITA: Wow, Erin... Volendo, potresti trasformare questo posto in una bella villa sulla scogliera!
14nlc4bqhe04o DAMIEN: Non so se possiamo abbatterlo del tutto, ma di sicuro possiamo rallentarlo eccome!
1us93z5qp0ujf Chi ha disertato, o si ~e8 rifiutato di combattere per Madame X, ~e8 stato confinato in questa stanza.
2e1c50n8x0l7s Non andavamo sempre d'accordo, ma avevamo <i>una forma</i> di rispetto per i nostri titoli.
1x5jjlyvtqa38 Ora so che stavi leggendo, perch~e9 io non intendo rileggere mai pi~f9 questa voce.
17kj9h9ndhqeb SABINE: Non vedo dove altro potrebbe essere... A meno che Celebi non abbia congelato nel tempo anche lui.
1hajusucumirk .iriges rep itaf onos ilopecsid I .itirem it ehc ~f2ic oirporp ~c8 :MYN-MROTS\^
121kkmle162so VENAM: Inizia davvero a darmi sui nervi... Io dico di provare ad abbatterla qui!
2si2mxvz47rqg E per fortuna, perch~e9 appena sono tornato al ranch, KABOOOOM!!!!
2xdzcnyhcdalf Prima ho perso contro \PN per la mia arroganza, ma ora so di non doverl\gg[o|a] sottovalutare.
07wu02cmvaz6t AELITA: ...Se vogliamo il Gioiello della Vita, allora dovremo proprio prendercelo!
3rk2yzdund8si L'Archetipo non ha ancora raggiunto il suo pieno potenziale, eppure ~e8 gi~e0 travolgente.
3bbonepmted48 MADAME X: Questi sono gli alloggi di Foehn e Mistral.
19l9fdk31lwg7 Se siete pronti, possiamo proseguire. Ma se dovete fare delle chiamate dell'ultimo minuto...
1m9avts26h550 ANJU: Il mio ghiaccio la preserver~e0, cos~ec non si deteriorer~e0 oltre.
0402jofzm7bed Beh, allora non facciamola aspettare, \PN. Vediamo che cosa ha in serbo per noi.
2wavqjisueap2 VITUS: Grazie per le tue parole. Neanche nella mia rovina ci sarai a vederla.
3kc32cj7nt894 Lady Nymiera, non sono nella posizione di chiedere qualcosa a una persona come voi.
2nbcn656w94z5 NYMIERA: Quindi l'hai notato? Che questa stanza si sta squarciando, ma non del tutto?
0pw0zi1aouwb6 BERTHA: Beh, non importa. Probabilmente la password ~e8 nella \c[6]Stanza di deposito.
0spzq329xekfj Idea per una nuova invenzione! Creare una macchina che renda possibile il concetto di ovst!
1qta7pbfnhlm8 Archivio 02:\ch[1,5,Capsule 02, Severance Pods, Project Gear, Purification Water, Close]
1i11etbhwn5yl ERIN: Quindi, per farla semplice, il corpo di Melia non regge il potere che ha dentro?
1kyxz7xayrvmm Vorrei dire che ~e8 stato fatto senza farci scoprire, ma sarebbe impossibile.
0zste0hs6rypq Invece di raccontartelo e basta, perch~e9 non ti facciamo fare un giro del mondo stesso?
0gk3erdqix24b STORM-NYM: La mia piccola "nipote" che non ha retto tutta la pressione della sua vita?
1f0t5pyne60o1 Non serve a niente, sai? Ho gi~e0 scoperto chi sei davvero.
0sh0lvmwhykj9 MELIA: Mio fratello e mia sorella non sono qui. Alice e Allen, li hai dimenticati?
1f0qs5aawx6u0 Le prove e le tribolazioni fanno parte della crescita. ~c8 importante incontrare ostacoli.
0b6xgik3xqry6 Tutto va di pari passo. Non puoi essere felice se non c'~e8 anche la tristezza, sai?
3rx16g511kpfj Allora, che cosa vorresti sapere?\ch[2,4,Damien,Deux Finalis,Suggestions,Nothing]
2kxkskvmxt7f8 AELITA: Allora, che cosa scegli?\ch[2,4,Damien,Deux Finalis,Suggestions,Nothing]
2jhxnaky2ltp8 Non che abbia mai ricoperto quel ruolo. Nessuno ~e8 mai riuscito ad arrivare fin qui!
3l98kb792gh5q Ho provato a ridurre la potenza dell'arma, ma non sapevo quanto male gli avrebbe fatto.
15y9biez7pwds REN: Non sto battendo la fiacca... Mi diplomo letteralmente la settimana prossima.
2jl4ocsm234dy STORM-NYM: Perch~e9 si mostrano sempre sorpresi quando arrivano a questo punto del gioco?
11qpx27tfkqh4 STORM-NYM: Ah, povero Interceptor. Gravato dalla scelta di brevi frasi improvvisate.
0jprdgk4a9e2n Ma per ora mi tocca sopportare i tuoi infantili tentativi di farmi arrabbiare.
1b7jsw4brq4a0 STORM-NYM: Beh, c'~e8 un motivo se questi Interceptor perdono cos~ec spesso.
24gz8imfdq2xi VITUS: Anju ha resistito solo quanto bastava per congelare Marianette nel suo ghiaccio di conservazione.
1taphyq0yfasx So che non ~e8 stata colpa sua, ma non sono ancora riuscito a liberarmi del mio odio.
2tu349vue1zvn Tutti gli Interceptor che ho rovinato... Tutte le loro speranze, i desideri e gli amori.
1q2vxmnz4sf6p Nella prossima lotta, se ti serve il nostro aiuto, \c[6] chiamaci senza esitare.
3qnmov552z21f Io aiuter~f2 Erin e gli altri qui fuori. Aspetteremo il vostro ritorno sani e salvi.
0jnduvoqnw8mz Non so bene come dirlo, ma ~e8 come se avesse gi~e0 visto questo tipo di guerra.
22h7zlawq7hvl ANASTASIA: D-Davvero?! Vuol dire che \PN ~e8 vissuto felice e contento con la sua mamma, giusto?!
18b9rzzhz4o3h ANASTASIA: D-Davvero?! Vuol dire che \PN ~e8 vissuta felice e contenta con la sua mamma, giusto?!
3pwgz2r3nq23x GIUSEPPE: E quella che vedi qui ~e8 l'amministrazione di sistema di questo stabilimento.
2xz1d9p6v0nzg GIUSEPPE: Oi vey... Inviti qualcuno a casa tua ed ecco come ti trattano.
2n1ztvtuf4ldv Quella tecnologia ~e8 stata creata da poco. Com'~e8 possibile che sia presente qui?
0av9ctq2r54qj REN: Non ne ho idea, ma, uh... A guardarla, ~e8 tagliata in due con grande precisione.
0n3w3buvraq56 REN: ...Non ~e8 solo lei. La maggior parte dei profili qui risulta deceduta.
3rp49mrmbfd8r \ff[1e]Come hai fatto a scoprire dove abit-- Sai che c'~e8? Non importa...
3v4b48rin4wgj VENAM: C'era un Cristallo Timesplicer in citt~e0, e anche nel Bosco di Kugearen, ma...
0d8kqff00g8sq Che li prenda io o il mio Nihilego, non fa differenza. Il risultato ~e8 lo stesso.
3lm8bnbf1gcjh Voi tutti... Credo sia ora di vivere una storia che nessuno conoscer~e0 mai.
1kywonjji3ip9 \c[10]<i>Sarebbe</i> uno spreco cancellarti prima di potermi prendere ci~f2 che ~e8 mio.
1vsf4os3p9o80 Se perdi contro una squadra di morti come quella ~e8 imbarazzante, e dovresti vergognarti!
2n76rs7gka280 AMANDA: ~c8... la madre di Venam. Gi~e0. ~c8 nel Distretto della Speranza. Cercatela l~ec!
0tevl6ad4s7cy Ed ~e8 un bene! Se vogliamo sconfiggere il Team Xen una volta per tutte, dobbiamo essere uniti!
2fard6ub42d54 Quello che sto cercando di dire ~e8 che c'~e8 gi~e0 chi combatte per te, \PN.
1i4d3njtzv7y6 AMBER: In due su Talonflame staremo strette, ma ce la possiamo fare.
3r4osb2x9f9q0 KIERAN: Un'ult~a94~df cosa...
3vru71crwy2o8 S~a9... Se tu ~a7Xtessi finire il lavoro cXmpleXXamente, sarebbe fantastico.
3cpik4ecuy6wk ENYA: Quando uno cade, un altro sorge.
30rrfb1hms3e1 BEATRICE: Non andrete oltre.
3r53n5a4xnec8 ENYA: Non vincerete.
3ourz8l2olygs em id ~f9ip otlom otussiv iah uT .ereviv imaicsaL ...opmet otnat ad iuq ogaV
1fy1o0jmr4u5r -aidna ,~ecS :MANEV
29guok34ivw1r !atsab e omaidna e\notsop ortla nu omailgecS :NONAK
13vt8lfl1oa43 .olour out li adrocir ,ecilA arac aiM
38t2a3rdcwy8h ...etnein icraf ossop non e aloppart ni onoS ?~e0retuia im onusseN\^
3dkt2s8rtxzri ....atitnes ebberva im onuclauq ehc ovasneP\^
0p6qfri76tfla .alos ad alecraf ossop noN\^
2notjlea8spcn ...ituia im onuclauQ\^
106qihby6h1oq .odnecucs ats is odnom lI\^
0db2zfai6kzxq .inidro orol i onougese apmeiT e aecapS\^
36xxyohpz0kg2 .etunetnoc eresse onoved orol ehcnA\^
3qvxd0x19jo0m .iuq ~e8 odnom li otnarfni ah ehc ieloC .avresso iC\^
3ck3maawwvr1o \cl...ituia im onuclauQ
00tuaj2loxcsv \sign[X]?ROTPECRETNI ottaf ~e0ig omaibba'l etlov etnauQ
0bezpj4121u26 \sign[X].atidart iah im otnup otrec nu A
1vr3k5rnl8kvv REN: !attepsa ,atileA
2w46n2xyk0fh8 REN: .onavni\nam ,amirp alrirpa da otavorp oH .are oL
06nqkhctatj7v REN: .ero 3 id ~f9ip ominim emoc onnarrov iC .issasnep otnauq id oiggep ~e8 esroF ...mmmH
06v138j0corgq REN: .atileA ,ottaf neB
3hft4709sw7lb hahahahahahahahahahahahahahaaahH .resal nu ereva OREVVAD ierrov arO
1376iey3jsc42 .os noN .omissinarts otnes iM ?iov E
0kigstwzinkrp !IEIM onos itad orol I !itidnerrA\^
09rj9texbr8u0 !erallom odnauq oirporp ias noN ...deZ ...id roma'l rep ,hO :MYN-MROTS\^
12f0ygtw2bhin ...oiddO\^
29vjhw128jkmu ...iats asoc ehC ?maneV-V :NER\^
1nthghfz01pp7 ...itranicivva noN ...amreF\^
369y9ju95239e Attacchi <icon=typeELECTRIC> <icon=fieldChange,tts="change to"> x1 contro <icon=typeGROUND> quando . . .
2pumdqmanndkx Il Samurott di Unima ottiene lo STAB e le resistenze del tipo Lotta. Le mosse da taglio sono sempre brutti colpi.
0qdk12gga1utx Quando l'Electrode di Kanto attacca, la Difesa del bersaglio ~e8 dimezzata. Le statistiche diverse da Attacco e Velocit~e0 aumentano del 10% della Velocit~e0.
2f4k0tlecx66p Effetti di assorbimento e Difesa Speciale aumentati del 30%. All'entrata applica Riflettore al compagno.
23y6lz4fvvi3r Chi la usa sprigiona l'energia del suo teratipo. Usa la statistica pi~f9 alta tra Attacco e Attacco Speciale.
1v9wwh9z60lck Un attacco tagliente con artigli o zanne incantati. Colpisce attraverso le mosse di protezione con danni ridotti.
35hyo7r7v4csu Potenzia le mosse che prevedono un contatto diretto...
2kyzlmpzs3pxq Crea Velaurora per 2 turni dopo una mossa sonora.
3o2529nfudt7n Questo Pok~e9mon passa gli aumenti di statistiche al compagno...
0d0nqfmvkiifc Aumenta del 30% la potenza delle mosse da contatto del Pok~e9mon.
3jlwx9mm7w50e Aumenta del 50% la potenza delle mosse da taglio del Pok~e9mon.
18m4xmf0575p1 Dopo aver usato una mossa sonora, il Pok~e9mon evoca una brina che agisce come Velaurora. Gli alleati sono immuni alle sue mosse sonore.
0sw3115h6g6gz Questo Pok~e9mon passa al compagno gli aumenti di statistiche che ottiene.
19lg0n940zp41 Elettrocontagio <icon=fieldPlus> il bersaglio diventa di tipo <icon=typeELECTRIC>.
3d9rnzx1qmkev Supplicolpo <icon=fieldPlus,tts="additionally inflicts the"> effetto di Provocazione
3jmc7dbz3f1z6 Doppiatesta <icon=fieldPlus,tts="additionally"> <c=green>ignora</c> le protezioni...
12bn6brgaeglu ...infliggendo il 25% dei danni.
3nazucz2vshfe Alcune abilit~e0 <icon=fieldUp> la Velocit~e0 ogni turno . . .
21zqvkmo80znt Fornace a Carbone <icon=fieldPlus,tts="additionally"> <icon=fieldUp> Velocit~e0 ogni turno.
1k6pq112jtrzm ...quando si usa {movesOr}, o quando si usa due volte {movesOr}.
09j3tgi1nhekd Ultimotocco <icon=fieldPlus> <icon=fieldPetrify> chi attacca.
18d5zywyt6n15 Strega del Covo
0bmy4s8ufh7qk Forma Mega Z
07u6fadflfnm6 In quanto ad abilit~e0, chi possiede questo ~e8 tra i migliori Allenatori.~0aLo vendiamo a {3}.
06qt7yv6tgtb3 Trova Erin.
2j4qtsagfhxsn Pittore di Stranezze
18dhgaxd19m35 Questo pittore sul Percorso 2 vuole che gli porti ogni genere di Pok~e9mon. Non so perch~e9, ma penso che lo aiuter~f2. Magari pu~f2 farmi un ritratto dei miei Pok~e9mon? Sarebbe fantastico.
31bsp842lgutz Pittore
2vpm06vjsi05l Portami un Cherrim.
0l5dramlek2bp Portami un Camerupt.
0vonrg9hhi61b Portami un Emolga.
1c4gr4wovpjcw Miracolseme, Carbonella, Calamita e una MT speciale!
0zrehnrsd3rrp Indaga su quel qualcosa di speciale.
23gnd35a69f8p Trova (1) Pok~e9 Ball, Calamita, Upgrade.
3ob4ptnffo3w1 Cattura Regirock.
0l95x38g8cypa Esplora la casa di Dylan.
39jjnxdhaquxv Porta Ana al 3~b0 Livello.
04mlb0ofd6zby Trova Dylan.
20mx231kmndu5 3~b0 Livello
0vqd3a287kqd0 Parla con Dylan.
07mg57hwtxgti Usa l'H-Disk per attivare l'ascensore.
34596rm6ve9kq Trova Ana.
271gl2lhis14i Colosseo Nascosto
2jr596zpakvc6 Fai visita a Madame Peony.
1iyla6seqebey Parla con Particia.
1dqxidgcmj2b7 Fai di nuovo visita a Dylan.
2lxtddyzfo80m Cattura Registeel.
06e1ulkmrpy2o Compra un altro Medaglione dell'Incubo.
1uv9whxuf1apb {1} soffre per il congelamento!
0km2hn321as4g {1} si prepara ad avere l'ultima parola...
2w8u4z3plmz9c {1}: lo scudo \#{2} ~e8 stato infranto
36eqcxi39dwob Magnetascesa: Permanente
1adr54u0vlkor Attratto dal Miele
2t0f4hbargm76 Natura: {1}{2}{3}.
3ffipylaekdxz Concesso a {1}.
190hgb1287se0 Aggiornamenti: numero di versione non valido
27le756rz11f3 Aggiornamenti: versione non pubblicata
0nb68knym09q0 Aggiornamenti: stato imprevisto
1md8y3kfdwon4 Non puoi rimandare al PC un Pok~e9mon che conosce una mossa MN.
1z1j8a1z5cqx3 Archetipo di M2
3lzbo5cbhiu0u CRESCENT: Ricorda, chiamaci se ti serve aiuto!
2z12v7lsoss46 Vuoi usare un Prisma Nero?
07l4t5zcvqkmj Il fossile di un antico Pok~e9mon che viveva nel mare in tempi remoti. Sembra essere una parte della sua vela.
3kq9q8y31kgu7 Il terremoto ha spezzato il ghiaccio e rivelato il terreno sottostante!
32ipiqeyidhov Pok~e9mon a terra <c=red>immuni</c> ai problemi di stato . . .
0nz0fhk0qz64m ...e alla confusione
2c06iw5d1kuff Max registri lotta
0k6q9iuxlmpu1 Il numero massimo di file dei registri di lotta da conservare.
265e8vx4oreny Attesa SOS: {1} turni
3cay3unpnyphs ???: Dico sul serio, fate finta che io non ci sia, okay?
3l6pt748vcunl ERIN: Quelli li prendo io.
3cjtahfhqfjr5 STAFF: Spiacenti, al momento non ci sono ricompense disponibili per te.
0b80obbvcth8o STAFF: Questo ~e8 lo sportello del Centro Assistenza di Kristiline.
1jod6qcrs2l70 A quanto pare, proprio ci~f2 che cercavo di evitare era inevitabile.
1bebdiwdbeeal Questa vasca riporta la scritta: Corsola di Johto e Relicanth.
1lnpjfpkmhgux I treni per Grand Dream City sono al momento bloccati dopo i recenti attentati. Si prega di riprogrammare il viaggio allo sportello.
33ap919mil4st \PNUpper: (Formiche turbate, vedo...)
3r3jh64p7cig1 \PNUpper: Allora io vado! Ci si vede!
2zt4a4pl79ndw \vu[12]: ...Buona fortuna.
2c7vzge7gsdng \vu[12]: Fai attenzione, ti prego.
3tiw9jh32u1dg \vu[12]: Fai attenzione, ti prego. Niente sciocchezze. Ti aspetto proprio qui.
0gaz8k28hfvtg Salv. normale
2y1t9jtosaip7 Salv. automatico
1kdz5xgjcvs1a Ghiaccio Perenne
15aisviim4ppc Prima dello scontro con Kaina
238p0uv0r2wwl L'inizio di questo finale
3ohyc5qqrtxxv La scelta finale del finale delle 24 ore
03bmulke6g0t6 Che cosa fai?
2mkk4k934wl2u Salta anche tu!
3vn2e41gkri2n Vattene subito.
2p017udo0pdea Guarda con disapprovazione.
37ehqkg98vtxo Resto a casa a rilassarmi.
0h3lqzcx73f42 Esco con gli amici.
2i9l2kmcnnqjt Leggo un buon libro.
22f9rapqlnno9 Gioco ai videogiochi!
1rig9asswkouf Piatto vegetariano/vegano.
2xby7anrzi9ym Mi offro!
0f6oi7l08ntqo Mi guardo intorno con ansia...
0fgfhrv5rtkow Faccio finta di niente.
15zvdx3lvahv2 Lavoro comunque per conto mio.
3p9on4p3nwz1g Mantengo il segreto!
0ngu7twsyf5v8 Lo dico al gruppo.
2j68l34tjz866 Lo dico a tutti!
00mrt4vmiphsn Ignoro. ~c8 solo una voce.
1h705dbomx0rp Lo tiro su di morale!
14jup7qmyxeic Gli parlo.
0sygu3sdxivf3 Tutto bene?
1ma5ywi82yupy Fingo di non notarlo.
0trak97t59ayx Mi nascondo dalla vergogna...
0l78xh8835ymd Ci rido su!
3de0ijteue0eo Piango.
2c435q12rus9g Piango e non torno mai pi~f9.
15jx8h0qaj3dq Lo prendo da parte e gli parlo.
0wo660ezcfn02 Ehi. Sta' zitto.
123d2v612nid0 Faccio ancora pi~f9 rumore.
1uobfx443sggd Lascio la festa.
1r1ioz2mwucpd Non mi interessa.
14t1k2bgezmzf Accetto con umilt~e0.
1t6kfqeush813 Accetto con sicurezza.
2hthwx5q0ys4v Rifiuto con rispetto.
2m36igrruoavl ~c8 stato divertente.
10ow4gf9ncduy Mi mancherete tutti...
0gzruyboqgaen Ci rivedremo!
26d7pxhp57nq1 Ciao.
3q2b0cl2wl38e Via Principale
3rjsr4f5aeuoi Basta cos~ec
2y2y9845mykcd Basta cos~ec
228mtyi6s3cod Merce Rubata!
1sso33re1ywfh Recupera uno Strumento!
21x1bp60qhv6s Richiesta di Lotta 2
33wdqccznnfz7 Affrontami Ancora una Volta!
21pmwgerc6e7m No, grazie
32bqa61gtcmo9 No, grazie.
1yn2y6jc3eyq4 No, grazie
03eml695rn1fb No, grazie.
2tvzjjxtwf22h Il Segreto del Frammento Nero
23uguvei9p2sc Ti hanno programmata per amarmi?
3o2wparz8xmot Ti penti di avermi aiutat\gg[o|a]?
2setq4zikhfl9 Vivere sulla S.S. Oceana con i miei amici.
3ja1yktgzf6et Vivere sulla S.S. Oceana da sol\gg[o|a].
1luj7dqp1e8fx Accogliere la fine con la mamma.
3elikjmk0jfmx Il nostro obiettivo?
22ancmgq79b0r Quanto tempo?
0nz7c1koro8uu E se non giochiamo?
3uugxy053x3zr Altri giocatori?
0qifzp536hinp Perch~e9 sei qui di nuovo??
0ri4yl2mielzo Nessun'altra domanda
3vkga4eyqan7f Portalo a passeggio!
2eg0wt59niexl Rilassati con lui!
19hfr8fa09uc7 Gioca con lui!
3d4kyrezrk94d Mangiate un dolce!
1k6nutokb53ou Gelato al Cioccolato
3jp7pj8fqnqei Gelato alla Fragola
364qay7oi0fhm Non ne ho...
088v30vevnvxy Studios\gg[o|a]
3g517nsnf1j2t Determinat\gg[o|a]
37pvg1bf7vxhj Stravagante
2xx7evaw1cdag Stupid\gg[o|a]
15bzqfziv6jv0 Biologia
22ydx51dofuor Ingegneria
04z1mnm0dfy5z Matematica
3gems0ghh5y87 Inglese
2p00nvdcd4q2u Competenza in Ingegneria
2vvqpfcezdod1 Competenza in Matematica
34bgqyvoiaymq Competenza in Botanica
12kgfy38rxul9 Competenza in Inglese
2uqqrqdyjir3h Competenza in Medicina
21ju50cw7li8w Competenza in Teatro
1kvfx71k8jzf9 Esperienza di tirocinio
15tvb162yjdsj 3 anni di esperienza
2jgh1u6jujsmq Ho abbracciato un albero
1kp1941jrqmfs 10 o pi~f9 spettacoli
21l4ay8uplamp Media del 10
3exv0aq07y64c Contratto Strumenti
17qxv1t9py3oe Contratto Ricchezza
29206rqplp7rh Contratto Cromatico
2i3mxmlsrzos1 Contratto Eredit~e0
0b6ghhp5j8vdp Contratto Aevis
0u7ql9az8cwfz Contratto Aevia
17zpdd71wialj Contratto Axel
1fyzt8m91mdef Contratto Ariana
0vaz92brjx8wi Contratto Alain
2nb1bwey5fsps Contratto Aero
378lwl50qojsw Contratto ANA
3ctykek6wbu9d Contratto Tecnica
2zojitzuoqhss Nessuno.
2k2yx1qwcscoz Cresta di Cincinno
2cu3avivwduqj Madre Scomparsa
2rfy85bnigaho Lettera d'Amore!
1hwdzah190cml Pok~e9mon Pericoloso!
1rmie8mylb37i Richiesta di Lotta!
2uc3ozc583lm4 Nessuno
1t8ixw0pobasl Porta a spasso Growlithe!
18eppm1gpnoj4 Accarezza Growlithe
1ijdiz8noq2st Gioca con Growlithe
3eec4jsc0pmem Dai un osso a Growlithe!
1405o82om6hqt Spacea e Tiempa
00m77twq98fcg Da dove vieni?
03xom4b8nptb4 Cibo preferito?
2g2e1hxtopp01 Perch~e9 hai ingannato Ren?
0zh23ch4akqex Hai davvero ucciso Eden?
2kzt0ulsp5xn6 La tua arma...
1laj6eclx1c3a La tua et~e0?
1pqhiwzlf9ebw Gemme
0vkj9ofgg3by4 Strumenti Lotta Pt.1
2fxynnlcf98zc Strumenti Lotta Pt.2
0d3g86vktwqew Strumenti Lotta Pt. 3
23b3whq26yva4 Strumenti Lotta Pt. 4
3vch3uctvzb5p Strumenti Lotta Pt. 5
00p3osv1pf38l Pok~e9 Ball Speciali
2t1iqi4mhjbg1 Pietre Evolutive
1gw2k0ok16yvd Vitamine
22qi79b2moj6e Vitamine e Rimedi
2ov3rmh27q5vp Bacche da Lotta
24kixzj7ytjey Strumenti Evolutivi
26c50scmppwpx Semi dei Campi
3ngqoxqjbuks9 MT 1
1lkrk9b15wcq1 MT 2
21odsshsi1uh4 Cristalli
1gizwvhib2emf Caramelle Esp.
1u3pk9ae9w3sq Basta cos~ec
386n9bhzos42o Qui ho finito!
390cuzphjvm31 Che cosa fai alla Axis High?
0l36ith4njib2 Che ne pensi di Grand Dream City?
0hotmmreboojv Come sta Saki?
04pl9nvgvva3g (Chiedi altro)
1pd8z9862xyzo ~c8 tutto
141svs8p5ygp5 Com'eri da giovane?
1yp9uaqxs13k1 Saki sta bene?
2zxagvq26f2kl Custodia della Casa
2ckw72aq8zsje Biblioteca Nascosta 3
32pd0nihtvflt Pok~e9mon Rift
0g5a9henyvfxt Madre
1ngp3heyb0hti Stazione Grand
25qqklt2076o2 Fatto.
2of468j5jlpt2 Fatto
1fen7h32aytsc ~c8 ora di far festa!
2o7zp3ar9n4dj Tema Lotta Rivale 2
2pv0b3l7x21ag Palestra Classica
22iouy1mdypdf Atmosfera - Magica
2mh1yhpmhem4x Lotta Rivale 1
1icdtr3f9tvgz Palestra Normale
22sm5e4hzaipv Posizione MT
3e429wbxqni2q Posizione Pietre
3l29nodezuqpp Voce 1
1qsus4pdo2fj4 Voce 2
0348e4yyexqxg Voce 3
2db8tm6oqjj8a Voce 4
1ft5wq7bjuuhg Voce 21
1jlkrh0k42ztz Voce 304
266ie3gjguf3j Voce 406
1eck3j1gi72db Voce 2211
2rv8kkofmie17 Voce 1 (Splendida)
0ygdigmplc0ng Voce 2 (Stupenda!)
3jicsghkk1n8u Voce 3 (Bollente!!)
2st9ctp6n94km Voce 4 (Sensuale...)
01s7wdzs25klq Voce 5 (Innocente)
2jhhcqd75b7rp Uccidi
3ber4immkozav Esplosioncina
0sy5g1cdzntwg Chi sei?
27r22pw1pwbhw Perch~e9 sei qui?
0ldoi8hmp6s06 Questa casa?
2sh8gcsgcwepr Tre Pok~e9mon?
3qgkfnhan9oek Fendivento
1apq6qs17s60h Extrarapido
16sk5umpd29c1 Abbraccio di Luce
0196ff0clm3lz Martello Saki
3jsnvitj4szw3 Botta Saki
0p5j14u6lngv8 Ribaltone Saki
3bhr65z5u8nhu Locomotiva Saki
3o0ece9ia5xsg Su Percival
20tl3qh16zp68 La verit~e0 sul Team Xen?
0qjjxjuto0bwm Lo scopo di questo nastro?
1flc5jbd4vpxp Il tuo ruolo nel Team Xen?
2bglo4tajdcpu Capsule del Tempo?
1d88tw869mfvo Reclute Xen rimaste
3nfejexmnxy88 Horace e Sabine
17j7yuondecu3 xk~e9 sei vestito cos~ec
22vmgyyhms91h Capsula 02
1nehongtfgv94 Capsule di Separazione
3o49v6z87qbff Progetto Gear
0ea66ami3uxy8 Acqua di Purificazione
37dmoq9j92kem Chiudi
32efl3g7uf1j3 Cofondatore?
0pujj9fs1ifxv Cacciatori di Tempeste
241phdui56epe Streghe dello Spazio
34virayh13f32 Cella
105p25jtkgzcs Stazione 148
13eefpv7mo7od Parco Centrale
1n1c788x8zg10 Cattedrale
1xciqodcteu2c Ingresso
1kiery2oga72r Qual ~e8 il tuo piano?
00dc9m5nkqq7k Tutto bene?
2ov3oyatapsu8 Dov'~e8 Geara?
1tiqb9fy4fgtl Vieni con noi...
1x4s8111enkx0 Ci vediamo...
2sza2x7cv1j9e Perch~e9 sei scappato da Narcissa?
0jb9qco7xui5l Ti meriti la GALERA!
0jpeh7sz7byy8 Niente... Ciao.
0x7vt1ptsctl8 l'arte dell'immortaLit~e0
1cu5bkvq0da0y l'anneXione
2bw0vhox3b2l4 tutto finisce e L~ec inizia
39cn2c3f4dcr0 Vincere la natura
10br90bxd0gxi Gruppo 1 Saki-Adam-Valarie
0t2qulu1khdxc Gruppo 2 Amber-Venam-Ren
3tyjquuku27rf Gruppo 3 Florin-Talon-Ryland
0wwn5ujcc8l3w Gruppo 4 Kreiss-Martin-Narcissa
1v3c286h5fwto Gruppo 5 Damien-Allen-Erick
13sc6d7u7jigr Gruppo 6 Aelita-Alexandra-Crawli
1xu2m2w2hsv1s nessuno
3jc2phwvyz7ud Dove eri?
3mynewg357tnz Niente.
0ffegxde30omq Davvero non hai paura di morire?
2bwmfl7kvtu5l Ci rivedremo?
0m1nznh2sgxlb Vuoi cambiare set?
21uoehupadzvj Vuoi continuare a guardare gli ologrammi?
0yhzzsfaagoc2 (automatico)
1uh17e5nxuwk4 Piedi Stanchi
2g09rovr7vuoq Cammina per il mondo.
1byrc2zta2rer Prendili Tutti
0m1a8m1azwcqx Cattura Pok~e9mon.
2nv3ohq4s0yzu Di Corsa nell'Erba Alta
0jzuomkxv8smw Incontra Pok~e9mon.
2pspblif72atz Una Lotta al Giorno
1qq7fk9413xon Affronta lotte con Allenatori.
1nycvear2bsno Gli Strumenti Servono
29yit983b67b1 Usa strumenti.
27c1k9iba2ljq Fare Provviste
04t7ocddo7cx4 Compra strumenti.
3ucmqkj6uo3yf Venditore
3ruaerwujj3hz Vendi strumenti.
1t719cuk7wi87 Cacciatore di Tesori
05mcbixe0rjd8 Trova strumenti nelle Ball a terra.
3n7kngvyujigw Lotta Feroce
04aeysrjsdm2w Usa mosse in lotta.
2cs7cd0n2j1ms Manutenzione in Lotta
059uk2umrd8qe Usa strumenti in lotta.
1ig9u6r7e8uy8 Istinto da Cacciatore
02tlgcz0u0cwd Cattura Pok~e9mon cromatici.
057uu8owo3b6r Baby Boom
0cvtytnrfazzo Fai schiudere uova.
1wbkark7tc54l Sforzi Fruttuosi
2yjr7svmzhib9 Fai evolvere Pok~e9mon.
1aaoolp5859ta ~c8 una pietra, Luigi
1eqo4ccgj7krj Fai evolvere Pok~e9mon con una pietra evolutiva.
3bdv6mb8gdr2d Spazzino
27gjdu7mhg2dh Raccogli strumenti con Raccolta.
2x8nmrthr63bd L'Amicizia ~e8 Magica
1ljsu5h977cd4 Raggiungi l'amicizia massima (255) con Pok~e9mon.
2pqjzifvh57oi Obiettivo raggiunto!
2bc801b7esudx PA ottenuti
1iib4gijaws7t Regione di Aevium
01cyxq25n4t33 Regione di Aevium (Passato)
3pqumjxzhfrim Nessun Segnale
3m6ilbg1gctb5 Banda della Spazzatura
2995xdgy778wm Meccanismi
22cdtndverrqq Striscia Dorata
0bqd9w2nnzrb7 Striscia Viola
2fncky6ferx56 Striscia Verde
1rtdg6utg0kkx Studente Qualunque
0yyi98hi0qll5 Principe Allen
1pb1chtfppasm Principessa Alice
05bjwdyvhgcav Squadra 01
277oy8cor7mhw Squadra 02
3iupgzztu07ju Squadra 03
3uk5tguvo83nb Cofagrigus Dominante
0xu7iv8b1612r Eli e Sharon
1ixu94qfk4f4r Sam e Kat
064zqbsux0c62 Drake e Sherry
0dwkre6np306i Vitus e Nym
1hved969b6fez I tuoi Pok~e9mon sono tornati nelle Pok~e9 Ball.
3d6zbmxq6qvpk Ora {1} ti segue!
31f0ozw1yq37s il Pok~e9mon
0kll96uwe0026 Ora ti seguono {1} Pok~e9mon!
3ggs141d544u8 \c[2]I Pok~e9mon pi~f9 grandi possono coprirsi tra loro.\c[0]
1gyracxoc2db8 Non hai Pok~e9mon da far uscire.
3efj5ny5c3jlk Nessuno
18qrq3wubre0k Annulla
1xetmf00m3olh Chi ti segue? Tutti fino a:
1ljcn45n23ded {1} ~e8 rientrato nella Pok~e9 Ball.
3c5u4movdnviu Il primo Pok~e9mon della squadra ora non pu~f2 seguirti.
0t0x6ijcsaj38 Scegli quale Pok~e9mon deve seguirti.
3exuiyvr4phvw {1} ti segue gi~e0 in quella posizione!
1m5366h82wbs3 {1} ti segue gi~e0 in un'altra posizione!
2vdgvmmfjayyu {1} passa in testa alla squadra e ti seguir~e0!
2sbrngik0afyk {1} passa alla posizione {2} e ti seguir~e0!
0ck3qjmfzvhne Quel Pok~e9mon ora non pu~f2 seguirti.
06px3e26teb7r {1} trema per il veleno.
1hhqkelufejg2 La scottatura di {1} sembra dolorosa.
08a94mz424g6z {1} trema dal freddo.
1ueqaa5xngnyy {1} sembra avere molto freddo. ~c8 un blocco di ghiaccio!
2un3qm0at127t {1} sembra avere molto sonno.
2oi6foaonuerq {1} resta immobile, scosso da fremiti.
0nni806bij3rb {1} si sente a suo agio.
25yik4v5k5yss A {1} sembra piacere il rumore delle onde.
1t6tzcm5zv55x {1} prova a costruire un castello di sabbia.
102t9p7n53qt9 {1} guarda gli alberi con grande interesse.
0qan47ivzq4a7 A {1} sembra piacere il ronzio dei Pok~e9mon Coleottero.
0g8suah55nbyo {1} salta di qua e di l~e0 nella giungla.
26c5qdpj0s6uf {1} fa uno sbadiglio beato.
3b7objzgep37f {1} ha riposato bene e vuole partire!
2rmyogfbuuteb {1} sembra voler toccare i macchinari.
0qzkjxx51f27q {1} volta la testa di scatto.
3t036u08v7waq {1} emette un verso irritato.
2o63c389x0ej7 {1} ti guarda male: non si fida per niente di te.
1oqlmyht5fe2l {1} si agita sul posto. ~c8 molto contrariato!
0qjmadtdzkhvt {1} sembra ferito e non vuole guardarti negli occhi.
213bfd242n0g9 {1} ti fissa, come per sfidarti ad avvicinarti.
0y8lsl4bwsbsx {1} sospira e guarda altrove.
1smp7b3y5c331 {1} sembra perso nei suoi pensieri.
13grgpbz1s8ba {1} si abbatte un po' ed evita il tuo sguardo.
19a2caqblmtkk {1} resta vicino, ma sta in guardia.
2zmalug9w73nl {1} ti d~e0 un'occhiata, poi guarda subito altrove.
0qtq04tnp7t6r {1} emette un verso basso e inquieto.
1z7obvipcqucv {1} ti tiene d'occhio in silenzio.
0bj7u0j0syayx {1} segue con attenzione ogni tuo gesto.
2v710l5wx0lhf {1} piega la testa: non sa cosa pensare di te.
0j9b1os89tbwe {1} non sembra convinto, ma nemmeno ostile.
1idxs79gf13sv {1} esita, come se riflettesse su ci~f2 che prova.
0hs59kpo4bk7o {1} ti sta vicino, ma con prudenza.
3neqsncz0h3r1 {1} ti guarda sempre pi~f9 incuriosito.
0z7ccn7idm50i {1} si avvicina un po', poi si ferma.
2q67yyzkpob18 {1} ora sembra pi~f9 calmo vicino a te.
1nrvsvoy1zjpp {1} si rilassa un po' quando ci sei tu.
1hdrvzy8dz70p {1} ~e8 ancora prudente, ma meno teso.
0eg42wjz8fh4n {1} ti studia, come se cercasse di capirti.
16l294txthqz8 {1} canticchia piano mentre ti cammina accanto.
3podt5otgiogi A {1} sembra bastare starti vicino.
1iai8alr4opl9 La tua presenza sembra rassicurare {1}.
0xuaz5ccmvzfj {1} tiene il tuo passo senza pensarci.
3ebno84dwfn4k {1} ti guarda con tranquilla fiducia.
2ntcf42mjf22z {1} ti lancia uno sguardo affettuoso.
1mwy2l9ktjl2r {1} resta proprio al tuo fianco.
2o7kpjpskosci {1} si sente del tutto a suo agio con te.
1ywzsyg9uq5r8 {1} fa un verso allegro!
0wd699h1wdnjv {1} sembra orgoglioso di stare con te.
2m88p2zstlt7b {1} sembra calmo, felice e rilassato.
2uuujc9k5q7ii {1} si rianima appena lo guardi.
3n0ggi634z4uw {1} ti saltella intorno felice!
1wjh5zi7596cu {1} non riesce proprio a stare fermo!
354nzj87oyekp {1} sembra molto legato a te.
2z6tews4v04c3 {1} sembra davvero felice.
09gfac2j0yfqx {1} saltella tutto eccitato!
0fuyu28h5wbkh {1} ti sta appiccicato: ti vuole proprio bene.
3m2y7vgforwgg {1} non sta pi~f9 nella pelle dalla gioia!
0ns5ep8ltfwgy {1} si mette in mostra per farsi guardare da te!
3p4hos1jm89ha {1} gira su se stesso tutto eccitato!
03b74na9x1vkf {1} non riesce a contenere l'entusiasmo!
2by6tx1uzaeyq {1} ti seguirebbe ovunque!
0n8e6ztz5th8q {1} ti guarda con totale fiducia.
0sp8no6btf92p {1} ti resta accanto con tutta la sua devozione.
0g0pgkmjhh6tm {1} ti guarda con un affetto incrollabile.
2e4occ5yb7dnh {1} sembra orgoglioso di starti accanto.
08fk5xpqexlwi {1} si appoggia a te con dolcezza.
0831ii9fi3k64 {1} ~e8 davvero felice al tuo fianco.
1gy06geaheee2 {1} ha uno sguardo vivace e sicuro.
3u7jol4tjl1bd {1} sa che il suo posto ~e8 con te.
2uon4du7w0c03 {1} ti guarda con profonda gratitudine.
3or0afquq55n2 {1} sembra commosso solo a starti vicino.
1ys58r468vxf8 {1} ti guarda con gli occhi lucidi.
2wghaxp6mfafj {1} sembra tenere a ogni momento con te.
10ools206nrpl {1} ti mostra in silenzio quanto si fida di te.
2xo2pfjhfbrnf {1} canticchia piano, in pace con il mondo.
3ilvg2a3glsbt {1} ti cammina accanto con naturalezza.
3d41pxttwi94t {1} ~e8 in perfetta sintonia con te.
2b9wb7c29ke1z Nessuno ti segue nella posizione {1}.
2eiliykyfk0pf Quale animazione vuoi provare?
1wvw5vdzfavuu Quale emozione vuoi provare?
0yjdariqgowgh Parla
27wapt29ubsad Controlla l'affetto
00v7i3vldtf4x Riepilogo
338dexs4u5rub Rimetti nella Pok~e9 Ball
0ulymwjjbeq2q Scegli chi ti segue
20tmft0vns610 Metti in testa alla squadra
1qeulexutjrto Cosa vuoi fare con {1}?
176bem7gpb1t2 Affetto di {1}: \c[1]({2})\c[0]
09lg8c8aw5me9 {1} ~e8 tornato nella Pok~e9 Ball.
27s4x4gz8zama {1} ~e8 passato in testa alla squadra!
TEXT
	def self.code(text)
		bytes = text.b.gsub(/[ \t\r\n\f\v]+/n, ' ').gsub(/\A +| +\z/n, '')
		((Zlib.crc32(bytes) << 32) | Zlib.crc32(bytes.reverse)).to_s(36).rjust(13, '0')
	end

	# Not translated: the game gives the text back, at times with other spaces.
	def self.same?(key, text)
		key == text || (key.is_a?(String) && text.is_a?(String) && key.gsub(/\s+/, '') == text.gsub(/\s+/, ''))
	end

	# Only the patch's own translations inside the block.
	def self.off
		before, @off = @off, true
		yield
	ensure
		@off = before
	end

	def self.table
		@table ||= WORDS.each_line(chomp: true).to_h { |line| line.split(' ', 2) }
	end

	# Sentences of the patch with the words in the wrong order: the code of the
	# game's text, that of the patch's and the right one. Another text stays.
	FIXES = <<'TEXT'.lines(chomp: true).to_h { |line| (key, was, now) = line.split(' ', 3); [key, [was, now]] }.freeze
35p3nir0l8wnq 092r8uqaji0l0 {2} di {1}
1n8q9nvo84ikb 32wii35y8ptgk {2} di {1}: Abilit~e0 acquisita!
1slhij7vb89su 0ygmjlw5p649p {2} di {1} ha bloccato il calo di statistiche!
33z441jtrrsyp 08axv6l16gx2a {2} di {1} sta reagendo a {4} di {3}!
1zkgako1q9v3v 3biwh50too20o Con {1}, {3} di {2} si attiva e aumenta {4}!
1iu9fcww0g5sj 2mqihusc3tdbi Salvataggio {1}
TEXT
	# Letters of another alphabet that look the same, but not in every font.
	ALIKE = ["\u0430\u0435\u043e\u0440\u0441\u0445", 'aeopcx'].freeze

	def self.right(key, text)
		return text if @off || !text.is_a?(String) || !RetrodexRejuv.italian?
		text = text.tr(*ALIKE) if text.match?(/[a-z]/) && text.match?(/[\u0430\u0435\u043e\u0440\u0441\u0445]/)
		return text unless key.is_a?(String) && text.include?('{')
		was, now = FIXES[code(key)]
		was && was == code(text) ? now.gsub(/~(\h\h)/) { $1.hex.chr('UTF-8') } : text
	rescue ArgumentError, EncodingError
		text
	end

	# ~e8 is a letter by its number (this file is ASCII); {L} and {R} are the
	# buttons, by the name they have on this device.
	def self.find(text)
		return if @off || !text.is_a?(String)
		found = table[code(text)] or return
		found = found.gsub(/~(?:u(\h{4})|(\h\h))/) { (Regexp.last_match(1) || Regexp.last_match(2)).hex.chr('UTF-8') }
		found = found.gsub(/\{([LR])\}/) { RetrodexControls.label(Regexp.last_match(1)) }
		found = MessageTypes.espandiGenere(found) if defined?(MessageTypes) && MessageTypes.respond_to?(:espandiGenere)
		found
	end
end

# Pokemon Rejuvenation: the titles of the chapters in Italian. The game has the
# same picture with and without the words (_2 and _1): where they differ there
# are words, so the picture under them comes back whole, also under the shapes
# drawn on the third one. The sixteenth chapter has all its pictures in one sheet.
module RetrodexRejuvTitles
	WHITE = [255, 255, 255, 255].freeze
	BLACK = [22, 12, 10, 235].freeze
	ROSE = [196, 150, 168, 255].freeze
	C = 'CAPITOLO '
	END_OF = "FINE DELL'ATTO "
	# words, side they start from, middle of that side, height of a capital, slope, widest
	WORDS = {
		1 => [[C + '1', :l, 14, 318, 24, 14.5, 230], ['IL CROCEVIA', :r, 496, 45, 14, 14.5, 160], ['DEL DESTINO', :r, 490, 69, 21, 14.5, 170]],
		2 => [[C + '2', :l, 8, 21, 29, 0, 260], ['REDENZIONE', :r, 504, 364, 28, 0, 300]],
		3 => [['LUCE CORROTTA', :c, 27, 189, 36, 90, 368], [C + '3', :r, 506, 358, 38, 0, 330]],
		4 => [[C + '4', :c, 63, 142, 32, -71.5, 282], ['ISOLAMENTO', :c, 445, 244, 33, -71.5, 300]],
		5 => [[C + '5', :c, 256, 24, 23, 0, 300], ['IMPRIGIONATI', :c, 257, 360, 23, 0, 300]],
		6 => [[C + '6', :l, 10, 27, 25, 0, 230], ['UN IMPICCIO NIMPOSSIBILE', :r, 502, 367, 17, 0, 336]],
		7 => [[C + '7', :l, 6, 19, 25, 0, 230], ['UN TEILA DI FUOCO E GHIACCIO', :r, 502, 364, 23, 0, 490]],
		8 => [[C + '8', :c, 256, 32, 43, 0, 400], ['QUELLI CHE PERDIAMO', :c, 254, 362, 23, 0, 400]],
		9 => [[C + '9', :r, 492, 72, 34, 10.8, 300], ["NON C'\u00c8 PI\u00d9 TEMPO DA PERDERE", :l, 9, 301, 20, 10.8, 362]],
		10 => [[C + '10', :r, 498, 24, 30, 0, 300], ['FERMI SUI NOSTRI PASSI', :r, 506, 363, 28, 0, 494]],
		11 => [[C + '11', :l, 4, 74, 36, -11, 300], ['ATTRAVERSO LA MASCHERA RIFLESSA', :r, 506, 311, 17, -8.8, 400]],
		12 => [[C + '12', :l, 10, 27, 25, 0, 240], ['RICORDA, TI AMO', :r, 504, 358, 27, 0, 440]],
		13 => [[C + '13', :r, 496, 54, 30, 6.3, 300], ['UNA RIUNIONE CONFLITTUALE', :l, 13, 323, 21, 6.5, 460]],
		14 => [[C + '14', :l, 8, 22, 23, 0, 230], ['MORTE DI UNO, NASCITA DI UN ALTRO', :r, 500, 364, 20, 0, 488]],
		15 => [[C + '15', :c, 255, 24, 23, 0, 300], ['VAGA CHIAREZZA', :c, 256, 355, 25, 0, 400]],
	}.freeze
	LAST = [['PARTE 1', 'TRA IL PARADISO', "E L'INFERNO"], ['PARTE 2', 'TUTTO INVANO'], ['PARTE 3', 'ULTIMA MOSSA'],
		['PARTE 1', 'SOPRA IL PARADISO', "E L'INFERNO"], ['PARTE 2', 'CORRUZIONE DEL NUCLEO'], ['PARTE 3', 'BANCHETTO FINALE']].freeze
	# What the game's own pictures look like (see code).
	SEEN = { 1 => '3vzn1l', 2 => '1vudrid', 3 => '19cck7o', 4 => '1t7u8lz', 5 => '3fj1uk', 6 => 'w3anz1', 7 => 'oae4h2', 8 => '1mt3aa', 9 => '1ykwsm6', 10 => '1k6ie8', 11 => 'iiv5vo', 12 => '1ukewyx', 13 => 'mar10y', 14 => 'zxu96t', 15 => 'n7fsuq', 16 => 'n3304w' }.freeze

	# A short number for what is seen in a picture.
	def self.code(b)
		seen = +''
		(b.height / 16).times { |j| (b.width / 16).times { |i| c = b.get_pixel(i * 16 + 8, j * 16 + 8); seen << ((c.red + c.green + c.blue) * c.alpha / 6144).to_i.chr } }
		Zlib.crc32(seen).to_s(36)
	end

	def self.known?(b, name)
		SEEN[name] == code(b)
	end

	# Words drawn at any slope. They are written big and then every dot looks
	# for its own place in them, four times.
	def self.tilt(b, str, side, x, y, tall, slope, max, ink = WHITE)
		if @kept && (left, top, word = @kept[[str, y, ink]])
			return b.blt(left, top, word, word.rect)
		end
		big = Bitmap.new(8, 8)
		big.font.name = 'Arial'
		big.font.size = [tall * 3, 90].min
		w = big.text_size(str).width + 16
		font = big.font.dup
		big.dispose
		h = font.size * 2
		big = Bitmap.new(w, h)
		big.font = font
		big.font.color = Color.new(255, 255, 255)
		3.times { |i| big.draw_text(6 + i, 0, w, h, str) }
		dots = big.raw_data
		big.clear
		big.draw_text(6, 0, w, h, 'H')
		capital = big.raw_data
		big.dispose
		full = (0...h).select { |j| (0...[w, 80].min).any? { |i| capital.getbyte((j * w + i) * 4 + 3) > 127 } }
		return if full.empty?
		grow = full.length / tall.to_f
		middle = (full.first + full.last + 1) / 2.0
		wide = [(w - 14) / grow * 0.86, max.to_f].min
		stretch = (w - 14) / wide
		turn = slope * Math::PI / 180
		cos = Math.cos(turn)
		sin = Math.sin(turn)
		away = side == :l ? wide / 2 : side == :r ? -wide / 2 : 0
		cx = x + away * cos
		cy = y + away * sin
		half = tall * 0.85
		rw = (wide / 2 * cos.abs + half * sin.abs).ceil + 1
		rh = (wide / 2 * sin.abs + half * cos.abs).ceil + 1
		left = cx.floor - rw
		top = cy.floor - rh
		paper = ink.first(3).pack('C3') << 0.chr
		out = paper * (4 * rw * rh)
		# Fixed point: the place in the big words of each dot and its three neighbours.
		one = 65536
		ax = (cos * stretch * one).round
		bx = (sin * stretch * one).round
		ay = (-sin * grow * one).round
		by = (cos * grow * one).round
		x0 = ((wide / 2 + (left + 0.25 - cx) * cos + (top + 0.25 - cy) * sin) * stretch * one).round + 7 * one
		y0 = (((top + 0.25 - cy) * cos - (left + 0.25 - cx) * sin) * grow * one + middle * one).round
		last_x = w * one - ax.abs - bx.abs
		last_y = h * one - ay.abs - by.abs
		low = ax.abs + bx.abs
		high = ay.abs + by.abs
		hx, kx, hy, ky = [ax, bx, ay, by].map { |n| n / 2 }
		at = 3
		(2 * rh).times do |j|
			p = x0 + bx * j
			q = y0 + by * j
			(2 * rw).times do
				if p >= low && p < last_x && q >= high && q < last_y
					sum = dots.getbyte(((q >> 16) * w + (p >> 16)) * 4 + 3) + dots.getbyte(((q + hy >> 16) * w + (p + hx >> 16)) * 4 + 3) +
						dots.getbyte(((q + ky >> 16) * w + (p + kx >> 16)) * 4 + 3) + dots.getbyte(((q + hy + ky >> 16) * w + (p + hx + kx >> 16)) * 4 + 3)
					out.setbyte(at, sum * ink[3] / 1020) if sum > 0
				end
				p += ax
				q += ay
				at += 4
			end
		end
		word = Bitmap.new(2 * rw, 2 * rh)
		word.raw_data = out
		b.blt(left, top, word, word.rect)
		return word.dispose unless @kept
		@kept[[str, y, ink]] = [left, top, word]
	end

	# Where the words were, the picture that has none.
	def self.clean(b, bare, worded)
		return b.blt(0, 0, bare, bare.rect) if b.equal?(worded)
		a, w, now = [bare, worded, b].map { |m| m.raw_data.unpack('L*') }
		now.each_index { |i| now[i] = a[i] if a[i] != w[i] }
		b.raw_data = now.pack('L*')
	end

	def self.chapter(b, number, layer)
		path = format('Graphics/Pictures/Chapter%02d_', number)
		bare = Bitmap.new(path + '1')
		@reading = true
		worded = layer == 3 ? Bitmap.new(path + '2') : b
		@reading = false
		if [bare, worded, b].all? { |m| m.width == 512 && m.height == 384 } && known?(worded, number)
			clean(b, bare, worded)
			WORDS[number].each { |word| tilt(b, *word) }
			if number == 8 && layer == 3
				b.blt(165, 67, bare, Rect.new(165, 67, 180, 26))
				tilt(b, END_OF + '1', :c, 254, 80, 19, 0, 200, BLACK)
			end
		end
		bare.dispose
		worded.dispose if layer == 3
	ensure
		@reading = false
	end

	# The sheet: a bare picture, one with its bars, then the three parts twice,
	# the second time redder.
	def self.last(b)
		return unless b.width == 1536 && b.height == 1152 && known?(b, 16)
		bare = Bitmap.new(512, 384)
		bare.blt(0, 0, b, Rect.new(512, 0, 512, 384))
		a = bare.raw_data.unpack('L*')
		bare.dispose
		part = Bitmap.new(512, 384)
		@kept = {}
		LAST.each_with_index do |(title, *names), i|
			x = (i + 2) % 3 * 512
			y = (i + 2) / 3 * 384
			part.clear
			part.blt(0, 0, b, Rect.new(x, y, 512, 384))
			now = part.raw_data.unpack('L*')
			512.times do |k|
				up = (k * 0.153).to_i
				# the title, the end of the act, the name of the part
				[[50, 98, 0, 350], [322, 365, 290, 504], [366, 461, 200, 511]].each_with_index do |(from, to, x1, x2), kind|
					next if k < x1 || k > x2
					([from - up, 0].max..[to - up, 383].min).each do |j|
						at = j * 512 + k
						c = a[at]
						r = c & 255
						g = c >> 8 & 255
						u = c >> 16 & 255
						r, g, u = [r + 14, 255].min, g * 6 / 10, u * 6 / 10 if i > 2
						r, g, u = [r, g, u].map { |n| n / 6 + 11 } if i == 2 && kind == 1 || kind == 2 && r + g + u > 150
						next if kind != 1 && (now[at] >> 8 & 255) <= g + 8
						now[at] = r | g << 8 | u << 16 | 0xff000000
					end
				end
			end
			part.raw_data = now.pack('L*')
			tilt(part, C + '16 | ' + title, :l, 11, 72, 24, -8.7, 372)
			tilt(part, END_OF + '2', :r, 488, 270, 19, -8.7, 230, i == 2 ? ROSE : BLACK)
			if names.length == 2
				tilt(part, names[0], :r, 497, 311, 20, -8.7, 300)
				tilt(part, names[1], :r, 502, 345, 20, -8.7, 300)
			else
				tilt(part, names[0], :r, 502, 320, 24, -8.7, 330)
			end
			b.fill_rect(x, y, 512, 384, Color.new(0, 0, 0, 0))
			b.blt(x, y, part, part.rect)
		end
		part.dispose
		@kept.each_value { |_x, _y, word| word.dispose }
	ensure
		@kept = nil
	end

	def self.draw(b, name)
		return unless !@reading && RetrodexRejuv.italian? && name =~ /(\d\d)_(\d)/
		$1 == '16' ? last(b) : chapter(b, $1.to_i, $2.to_i)
	end

	PICTURES = %r{\AGraphics[/\\]Pictures[/\\](Chapter(?:0[1-9]_[23]|1[0-5]_[23]|16_0))(?:\.png)?\z}i

	def self.run
		RetrodexControls.modify_picture(PICTURES) { |b, name| draw(b, name) }
	end
end

# Pokemon Rejuvenation: the cards, letters and documents in Italian. Each one is
# a list of small steps kept with the translations and read only when that
# picture is shown: rub the words out, then write.
module RetrodexRejuvPages
	FONTS = { 'A' => 'Arial', 'E' => 'PokemonEmerald', 'N' => 'Cute Notes' }.freeze

	def self.color(hex)
		n = hex.to_i(16)
		hex.length > 6 ? Color.new(n >> 24 & 255, n >> 16 & 255, n >> 8 & 255, n & 255) : Color.new(n >> 16 & 255, n >> 8 & 255, n & 255)
	end

	# How tall a capital of a font is, and how far its middle is from the line's.
	def self.metric(name)
		(@metrics ||= {})[name] ||= begin
			b = Bitmap.new(80, 120)
			b.font.name = name
			b.font.size = 60
			b.font.color = Color.new(255, 255, 255)
			b.draw_text(0, 0, 80, 120, 'H')
			dots = b.raw_data
			b.dispose
			rows = (0...120).select { |j| (0...80).any? { |i| dots.getbyte((j * 80 + i) * 4 + 3) > 127 } }
			rows.empty? ? [0.7, 0] : [rows.length / 60.0, ((rows.first + rows.last + 1) / 2.0 - 60) / 60]
		end
	end

	# One way of writing: font, height of a capital (size, for the game's own
	# letters), colours.
	class Pen
		attr_reader :lead, :size

		def initialize(font, size, bold)
			@name = FONTS[font]
			@bold = bold
			@smooth = font == 'A'
			@gap = font == 'E' ? '  ' : ' '
			resize(size)
		end

		def resize(size)
			@size = size
			ratio, middle = RetrodexRejuvPages.metric(@name)
			px = size
			if @smooth
				px = size / ratio
			end
			@px = [px.round, 96].min
			@middle = middle * @px
			@probe ||= Bitmap.new(8, 8)
			@probe.font.name = @name
			@probe.font.bold = false
			@probe.font.size = @px
			@wide = {}
		end

		# The spaces of the game's own letters are too thin to read.
		def width(str)
			@wide[str] ||= @probe.text_size(str.gsub(' ', @gap)).width
		end

		# Left end and middle of the line.
		def write(b, str, x, y, ink, shade = nil, edge = nil)
			str = str.gsub(' ', @gap)
			w = @probe.text_size(str).width + 10
			h = @px * 2
			big = Bitmap.new(w, h)
			big.font = @probe.font.dup
			left = (x - 2).round
			top = (y - h / 2.0 - @middle).round
			pass = lambda do |c, spots|
				clear = c.dup
				clear.alpha = 0
				big.fill_rect(big.rect, clear)
				big.font.color = c
				(@bold ? [2, 3] : [2]).each { |i| big.draw_text(i, 0, w, h, str) }
				spots.each { |dx, dy| b.blt(left + dx, top + dy, big, big.rect) }
			end
			pass[edge, [[-1, -1], [0, -1], [1, -1], [-1, 0], [1, 0], [-1, 1], [0, 1], [1, 1], [-2, 0], [2, 0], [0, -2], [0, 2]]] if edge
			pass[shade, [[1, 2]]] if shade
			pass[ink, [[0, 0]]]
			big.dispose
		end

		def dispose
			@probe.dispose
		end
	end

	# The lines of a text as wide as w; a word after ^ is in the second colour.
	def self.wrap(pen, text, w)
		text.split("\n", -1).flat_map do |part|
			lines = [[]]
			part.split(' ').each do |word|
				lines << [] if !lines.last.empty? && pen.width((lines.last + [word]).join(' ').delete('^')) > w
				lines.last << word
			end
			lines
		end
	end

	# x y w: the box; y is the middle of the first line, h the room for all lines.
	def self.write(b, font, args, text)
		x, y, w, h, size = args.first(5).map(&:to_f)
		inks = args[5].split(',').map { |c| color(c) }
		side = args[6]
		lead = args[7].to_f
		more = args[8..-1].to_a
		pen = Pen.new(font, size, more.include?('b'))
		shade = more.grep(/\As=/).map { |c| color(c[2..-1]) }.first
		edge = more.grep(/\Ao=/).map { |c| color(c[2..-1]) }.first
		small = 1.0
		lines = wrap(pen, text, w)
		while (lines.length * lead * small > h + 1 || lines.any? { |l| pen.width(l.join(' ').delete('^')) > w }) && small > 0.6
			small -= 0.04
			pen.resize(font == 'A' ? size * small : (size * small).round)
			lines = wrap(pen, text, w)
		end
		lines.each_with_index do |line, i|
			str = line.join(' ').delete('^')
			next if str.empty?
			wide = [pen.width(str), w].min
			left = side == 'c' ? x + (w - wide) / 2 : side == 'r' ? x + w - wide : x
			middle = y + i * lead * small
			if line.none? { |word| word.start_with?('^') }
				pen.write(b, str, left, middle, inks[0], shade, edge)
			else
				line.chunk_while { |a, z| a.start_with?('^') == z.start_with?('^') }.inject('') do |done, words|
					pen.write(b, words.join(' ').delete('^'), left + (done.empty? ? 0 : pen.width(done)), middle, inks[words[0].start_with?('^') ? 1 : 0], shade, edge)
					done + words.join(' ').delete('^') + ' '
				end
			end
		end
		pen.dispose
	end

	# Is this dot part of a word? d: darker than, l: lighter than, w: whiter than,
	# c: more coloured than, r: redder than, b: blue or white, g: greener than red,
	# a: every dot but the first and the last.
	def self.word?(mode)
		n = mode[1..-1].to_i
		case mode[0]
		when 'd' then ->(r, g, u) { r * 3 + g * 6 + u < n * 10 }
		when 'l' then ->(r, g, u) { r * 3 + g * 6 + u > n * 10 }
		when 'w' then ->(r, g, u) { r > n && g > n && u > n }
		when 'c' then ->(r, g, u) { [r, g, u].max - [r, g, u].min > n }
		when 'r' then ->(r, g, u) { r - g > n && r - u > n }
		when 'g' then ->(r, g, _) { g - r > n }
		when 'a' then ->(*) { true }
		when 'b' then ->(r, g, u) { u - r > n && g > r || r > 170 && g > 170 }
		end
	end

	# The dots of the words, and those around them, take the colours at their two
	# ends in the row. A row of dots is one number: a bit for each, 1 for a word.
	def self.ink(b, x, y, w, h, mode, slope = 0)
		test = word?(mode)
		seen = Hash.new { |all, c| all[c] = c >> 24 > 0 && test[c & 255, c >> 8 & 255, c >> 16 & 255] ? '1' : '0' }
		part = Bitmap.new(w, h)
		part.blt(0, 0, b, Rect.new(x, y, w, h))
		dots = part.raw_data.unpack('L*')
		edges = mode[0] == 'a' ? (1 << w - 1) - 2 : (1 << w) - 1
		rows = Array.new(h) { |j| seen.values_at(*dots[j * w, w]).join.to_i(2) & edges & inside(j, w, h, slope) }
		h.times do |j|
			near = ([j - 2, 0].max..[j + 2, h - 1].min).inject(0) { |sum, k| sum | rows[k] }
			next if near == 0
			near |= near << 1 | near >> 1 | near << 2 | near >> 2
			near &= edges
			line = (near & ((1 << w) - 1)).to_s(2).rjust(w, '0')
			at = j * w
			from = 0
			while (from = line.index('1', from))
				to = line.index('0', from) || w
				a = from > 0 ? dots[at + from - 1] : nil
				z = to < w ? dots[at + to] : a
				a ||= z
				break unless a
				n = to - from + 1
				if a == z
					dots.fill(a, at + from, to - from)
				else
					(1...n).each do |t|
						dots[at + from + t - 1] = [0, 8, 16, 24].inject(0) { |sum, s| sum | ((a >> s & 255) * (n - t) + (z >> s & 255) * t) / n << s }
					end
				end
				from = to
			end
		end
		part.raw_data = dots.pack('L*')
		b.fill_rect(x, y, w, h, Color.new(0, 0, 0, 0))
		b.blt(x, y, part, part.rect)
		part.dispose
	end

	# The dots of a row that are in a box going down to the right: its corners
	# are left alone.
	def self.inside(j, w, h, slope)
		return (1 << w) - 1 if slope == 0
		down = slope.abs * w
		from, to = slope > 0 ? [(j - h + down) / slope, j / slope] : [(down - j) / -slope, (h - j) / -slope]
		from = [[from.ceil, 0].max, w].min
		to = [[to.floor, from].max, w].min
		((1 << to - from) - 1) << w - to
	end

	# A box takes the colours above and below it, softened along the row.
	def self.melt(b, x, y, w, h)
		part = Bitmap.new(w, h + 2)
		part.blt(0, 0, b, Rect.new(x, y - 1, w, h + 2))
		dots = part.raw_data.unpack('L*')
		top, low = [0, h + 1].map do |j|
			row = dots[j * w, w]
			sums = [0, 8, 16, 24].map { |s| row.each_with_object([0]) { |c, all| all << all.last + (c >> s & 255) } }
			Array.new(w) do |i|
				from = [i - 14, 0].max
				to = [i + 15, w].min
				sums.map { |all| (all[to] - all[from]) / (to - from) }
			end
		end
		rows = (1..h).flat_map { |j| top.zip(low).map { |a, z| 4.times.inject(0) { |sum, k| sum | (a[k] * (h + 1 - j) + z[k] * j) / (h + 1) << k * 8 } } }
		part.raw_data = (dots.first(w) + rows + dots.last(w)).pack('L*')
		b.fill_rect(x, y - 1, w, h + 2, Color.new(0, 0, 0, 0))
		b.blt(x, y - 1, part, part.rect)
		part.dispose
	end

	# A row or a column of the picture, repeated over a box.
	def self.spread(b, x, y, w, h, from, across)
		line = across ? Bitmap.new(w, 1) : Bitmap.new(1, h)
		line.blt(0, 0, b, across ? Rect.new(x, from, w, 1) : Rect.new(from, y, 1, h))
		b.fill_rect(x, y, w, h, Color.new(0, 0, 0, 0))
		across ? h.times { |i| b.blt(x, y + i, line, line.rect) } : w.times { |i| b.blt(x + i, y, line, line.rect) }
		line.dispose
	end

	# The cards of the help requests.
	def self.card(b, title, body, clock)
		spread(b, 28, 28, clock ? 408 : 452, 40, 27, false)
		spread(b, 28, 92, 456, 162, 27, false)
		spread(b, 80, 254, 200, 28, 27, false)
		spread(b, 330, 254, 150, 28, 27, false)
		b.raw_data = b.raw_data
		black = 's=00000078'
		write(b, 'A', ['37', '50', clock ? '398' : '444', '24', '19', 'ffffff', 'l', '24', 'b', black], title)
		write(b, 'A', ['36', '109', '446', '142', '15', 'ffffff', 'l', '27', black], body)
		write(b, 'A', ['80', '267', '192', '24', '16', 'ffffff', 'c', '20', black], 'RICOMPENSE')
		write(b, 'A', ['330', '267', '140', '24', '16', 'ffffff', 'c', '20', black], 'CLIENTE')
	end

	def self.step(b, line, ox, oy)
		head, text = line.split('|', 2)
		kind, *args = head.split(' ')
		n = args.map(&:to_i)
		n[0] = n[0].to_i + ox
		n[1] = n[1].to_i + oy
		case kind
		when 'ink' then ink(b, *n.first(4), args[4], args[5].to_f)
		when 'fill' then b.fill_rect(*n.first(4), args[4] ? b.get_pixel(n[4] + ox, n[5] + oy) : Color.new(0, 0, 0, 0))
		when 'paint' then b.fill_rect(*n.first(4), color(args[4]))
		when 'rows' then spread(b, *n.first(4), n[4] + ox, false)
		when 'cols' then spread(b, *n.first(4), n[4] + oy, true)
		when 'melt' then melt(b, *n.first(4))
		when 'cover' then RetrodexRejuvArt.cover(b, *n.first(4))
		when 'base'
			blank = Bitmap.new('Graphics/Pictures/' + args[0])
			b.stretch_blt(b.rect, blank, blank.rect)
			blank.dispose
		when 'card' then card(b, *text.split('|'), args[0] == 'clock')
		when 'tilt' then RetrodexRejuvTitles.tilt(b, text, args[0].to_sym, args[1].to_f, args[2].to_f, args[3].to_f, args[4].to_f, args[5].to_f, color(args[6]).yield_self { |c| [c.red.to_i, c.green.to_i, c.blue.to_i, 255] })
		else
			write(b, kind, n.first(2) + args[2..-1], text) if FONTS[kind]
		end
	end

	# name => [codes of the pictures it is for, its steps]
	def self.pages
		@pages ||= RetrodexRejuvWords::PAGES.split("\n= ").each_with_object({}) do |page, all|
			head, *steps = page.sub(/\A= /, '').split("\n")
			names, codes = head.split(' ')
			names.split(',').each { |name| all[name] = [codes.to_s.split(','), steps] }
		end
	end

	def self.draw(b, name)
		return unless RetrodexRejuv.italian?
		codes, steps = pages[name]
		return unless steps && codes.include?(RetrodexRejuvTitles.code(b))
		ox = oy = 0
		rubbed = false
		steps = steps.flat_map { |line| line =~ /\Ause (\w+)/ ? pages[$1][1] : [line] }
		steps.each do |line|
			line = line.gsub(/~(\h\h)/) { [$1.hex].pack('U') }.gsub(/\{([LRY])\}/) { KEYS[$1][RetrodexControls.keyboard? ? 1 : 0] }
			if line =~ /\Aat (\d+) (\d+)/
				ox = $1.to_i
				oy = $2.to_i
				next
			end
			# The engine copies letters without blending them near what was
			# cleared: writing all the dots back tells it nothing is empty.
			letters = line.match?(/\A[AENt]/)
			b.raw_data = b.raw_data if letters && rubbed
			rubbed = !letters
			step(b, line, ox, oy)
		end
	end

	def self.run
		RetrodexControls.modify_picture(PICTURES) { |b, name| draw(b, name.downcase.tr(' ', '_')) }
	end

	# The button of the phone, the key of the PC.
	KEYS = { 'L' => %w[L [Q]], 'R' => %w[R [W]], 'Y' => ['Y (tenendolo premuto)', '[S]'] }.freeze

	PICTURES = %r{\AGraphics[/\\]Pictures[/\\]((?:13-5|Blackst|Blakeory|clapboard|Completed|Countd|enemy_|FloorP|Karma|Lavender|M2|Melia|Missing|Motiv|nymvitfight|Obelisk|pathways2|player_|Project|Prologue|Quest|Records|RiftFl|Rorim|Saki|TeraRe|Terajuma|tutorial|v13|v135|v14Vitus|wave_|XenT)[^/\\]*?)(?:\.png)?\z}i
end

module RetrodexRejuvWords
	PAGES = <<'TEXT'.freeze
= karmafiles1 1bxaw8g
ink 14 22 484 346 l105
A 19 37 470 24 18 949490 l 24 b|LINEE DI LEY
A 19 71 471 296 12 949490 l 22.8|Il Nucleo contiene gallerie invisibili che avvolgono il pianeta e trasportano le informazioni necessarie a tutta la vita sulla terra.~0a~0aLa posizione di certe persone, bestie e ambienti naturali ~e8 legata direttamente alle Linee di Ley.~0a~0aPur essendo intangibili e invisibili a occhio nudo, le Linee di Ley possono essere perforate. Uno squarcio emette materia fisica che contiene dati corrotti sulla vita stessa.~0a~0aIl contatto fisico con i dati corrotti pu~f2 corrompere aspetto e DNA.
= karmafiles1_1 190dat
ink 14 22 484 346 l105
A 19 37 470 24 18 949490 l 24 b|LINEE DI LEY
A 19 71 471 296 12 949490 l 22.8|Se il Nucleo viene spento, le Linee di Ley smettono di funzionare. I dati che sostengono la vita, presente e futura, non saranno pi~f9 possibili.~0a~0aDopo circa 20 anni, il processo di Morte del Pianeta raggiunger~e0 il culmine.~0a~0aCirca 20 anni dopo il culmine, la terra comincer~e0 a sgretolarsi nell'oceano e gli strati inizieranno a cedere.~0a~0aLa riattivazione richiede la presenza dell'Archetipo.
= karmafiles2 p8t4kf
ink 14 58 484 20 l105
ink 14 80 122 24 l105
ink 200 80 298 24 l105
ink 14 106 484 262 l105
paint 260 20 111 32 000000
A 268 36 96 24 17 d8281e c 24 b|MANCA
paint 137 82 60 16 000000
A 141 89 52 16 10 d8281e c 16 b|MANCA
A 19 67 471 22 12 949490 l 22|Durante il ripristino del mondo, Nymiera.EXE,
A 16 90 116 22 12 949490 r 22|Vitus.EXE e poi
A 203 90 288 22 12 949490 l 22|.EXE saranno eseguiti subito.
A 19 135 471 230 12 949490 l 22.8|I seguenti programmi avranno il compito di mantenere rispettivamente l'ordine di Vita, Morte ed Equilibrio.~0a~0aOgni eseguibile ~e8 stato dotato di un'anima, fornita da tre volontari di un progetto pi~f9 piccolo, separato dal progetto dei Supervisori.
= karmafiles2_1 1c2o62i
ink 14 22 484 32 l105
ink 14 100 484 70 l105
ink 14 246 484 70 l105
paint 282 69 86 26 000000
A 285 81 80 24 15 d8281e c 24 b|MANCA
A 19 37 470 24 18 949490 l 24 b|VOLONTARI
A 20 110 240 70 12 949490 l 23|ET~c0: 32~0aSESSO: Femmina~0aSTATO: Ospite di Xerneas
A 281 110 210 70 12 949490 l 23|ET~c0: 25~0aSESSO: N/D~0aSTATO: Ospite di Zygarde
A 20 256 300 70 12 949490 l 23|ET~c0: 36~0aSESSO: Maschio~0aSTATO: Ospite di Yveltal
= karmafiles3 pynkr8
ink 14 22 484 346 l105
A 19 37 470 24 18 949490 l 24 b|SQUARCI GLITCH
A 19 70 471 296 11.5 949490 l 21|La ricostruzione di TUTTI gli esseri viventi non ~e8 un processo perfetto. Umani e Pok~e9mon sono soggetti alla corruzione dei dati.~0a~0aIl contatto con la materia corrotta delle Linee di Ley trasforma la vittima in uno stato mostruoso, che dipende dall'individuo e ha tratti diversi a seconda della specie.~0a~0aTuttavia, un tratto comune a entrambi ~e8 la presenza di tipi che si pensava appartenessero soprattutto ai Pok~e9mon.~0a~0aForse persone e Pok~e9mon non sono cos~ec diversi come si credeva.
= karmafiles4 1xap5ci
ink 14 58 484 310 l105
A 19 71 471 296 12 949490 l 22.8|Karma ~e8 un'IA che impara da sola, creata dalla responsabile del progetto, Variya.~0a~0aKarma ha il compito di produrre mondi diversi, per trovare quello con il miglior finale possibile.~0a~0aKarma decide se un mondo ~e8 idoneo alla "Fioritura" o se ~e8 destinato all'"Appassimento".~0a~0aKarma ~e8 il Monarca del Nucleo e gestisce il destino di ogni singolo essere vivente.
= karmafiles4_1 1gmyfxp
ink 14 22 484 346 l105
A 19 37 470 24 18 949490 l 24 b|APPASSIMENTO
A 19 71 471 92 12 949490 l 22.8|Mondi ritenuti irrecuperabili. In questo caso Karma abbandona il mondo e il Nucleo viene spento. I mondi in questo stato si deteriorano fino a dissolversi del tutto.
A 19 204 470 24 18 949490 l 24 b|FIORITURA
A 19 238 471 122 12 949490 l 22.8|Mondi ritenuti un successo. In questo caso Karma libera il mondo dal controllo del Nucleo, che si dissolve del tutto, e il vero libero arbitrio ~e8 ripristinato. Da quel momento gli umani scelgono la propria strada.
= karmafiles4_2 1fj62mg
ink 14 70 484 298 l105
A 19 91 471 260 12 949490 l 22.8|Ogni personalit~e0, stirpe, passato, presente e futuro ~e8 stato deciso da Karma fin dall'inizio di ciascun mondo.~0a~0aAnche se questo elimina l'individualit~e0 in ogni mondo, ci si aspetta che Karma "liberi" i mondi durante il processo di "Fioritura".~0a~0aLa presenza di Karma nel sistema ~e8 indicata dal simbolo di un occhio umano.
= karmafiles5 16g2nrq
ink 14 22 484 346 l105
A 19 37 470 24 18 949490 l 24 b|L'INTERCETTORE
A 19 71 471 290 12 949490 l 22.8|Variya ha creato un modo per dare alle persone la possibilit~e0 di decidere il proprio destino: l'Intercettore.~0a~0aPer come ~e8 programmato, Karma DEVE avere un Intercettore attivo in ogni momento.~0a~0aQuesto utente ha la capacit~e0 di sfidare il destino assegnato da Karma.~0a~0aTuttavia, Karma pu~f2 manipolare e guidare l'Intercettore, se necessario.
= karmafiles5_1 wfy9g2
ink 14 80 484 288 l105
A 19 102 471 250 12 949490 l 22.8|Tuttavia l'Intercettore ha dei "benefici", ignoti anche a Karma, per mantenere l'equilibrio.~0a~0aQuesti "benefici" sono custoditi nel profondo di Zeight: la capacit~e0 di accedere a innumerevoli versioni di s~e9 e ai loro dati.~0a~0aSono noti come Vantaggi dell'Intercettore. Questi "vantaggi" non possono essere modificati n~e9 rimossi da Karma.
= karmafiles6 12suueg
ink 50 66 416 90 l88
ink 100 174 316 24 l100
ink 140 218 240 26 l100
N 50 94 412 80 40 8c8c88 c 36|Sei tra gli invitati~0anel Giardino d'Ossidiana.
A 60 188 392 22 12 949490 c 22|Vieni, fai il salto e trovami.
A 60 231 392 22 12 949490 c 22|Ti aspetter~f2.
= lavenderletter_1 11oaqee
ink 48 64 424 206 w150
ink 150 312 200 24 w150
A 60 72 392 16 10 f8f8f8 c 16|Carissima Lavender,
A 60 88 414 180 10 f8f8f8 l 15.9|io e tua madre sentiamo tanto la tua mancanza. Perci~f2 abbiamo deciso che non possiamo pi~f9 vivere lontano da te, a Hoenn.~0a~0aVedi, carissima Lavender, ci hai coperto di vergogna nel peggiore dei modi. Non te ne sei neanche accorta, vero?~0a~0aLa stanza in cui leggi questa lettera? ~c8 tutta finta.~0aNon vedi la verit~e0? Mi fai pena.~0aHuey ~e8 con noi nel Vicolo. Tu non c'eri per lui.~0aTi osserviamo. Fai un rumore e il suo cesser~e0.~0aNon portare nessuno. Ricorda: ~e8 tutta colpa tua.
A 60 324 392 16 10 f8f8f8 c 16|Con affetto, mamma e pap~e0
= m2list,m2list_1,m2list_2 sj3z52,8sxv7d,15s1qtb
ink 140 10 290 38 d215
A 140 29 290 30 22 f25f83 c 30 b|LISTA NERA DI M2
ink 247 251 34 26 d215
A 250 264 36 16 11 f25f83 l 16|tu
= v13talks gripfs
fill 6 66 130 62 300 60
fill 338 92 170 36 300 60
fill 18 284 180 48 250 300
fill 346 262 142 76 250 300
E 10 80 150 60 30 f8f8f8 l 26 o=303030|Come sto?
E 330 107 176 30 30 f8f8f8 r 26 o=303030|Bene, grazie
E 24 300 176 30 30 f8f8f8 l 26 o=303030|Bene, grazie
E 340 280 150 30 30 f8f8f8 r 26 o=303030|Come sto?
= floorplans lbfehg
fill 140 8 270 30 300 5
A 100 23 320 24 15 4a3f37 c 24|Biblioteca Blacksteeple V13
fill 212 44 112 20 330 50
A 213 55 200 20 14 4a3f37 l 20|Libreria
fill 280 107 176 23 470 110
A 281 119 200 20 14 4a3f37 l 20|Area inferiore V9.5
fill 280 151 206 21 470 110
A 281 162 206 20 14 4a3f37 l 20|Sotterraneo inf. (2)
fill 182 197 130 24 330 200
A 183 210 200 20 14 4a3f37 l 20|Scala (1)
fill 20 240 262 28 330 260
A 21 253 330 20 14 4a3f37 l 20|Area inferiore opposta (2)
= projectrapture_1 f4clks
ink 38 12 324 47 d110
A 45 38 400 36 26 141414 l 36|Progetto Rapture
ink 36 72 288 26 a0
A 41 84 290 18 11.5 f9a72b l 18 b|RISERVATEZZA: LIVELLO 5
ink 330 86 134 24 d110
A 334 98 126 18 13 1e1c1c c 18|PARTECIPANTI
paint 334 107 124 1 1e1c1c
ink 36 112 284 220 d110
A 41 126 284 212 11.5 1e1c1c l 19.3|Le informazioni di questo file non vanno rivelate a nessuno Storm Chaser tranne Jenner e Karrina.~0a~0aIl Progetto Rapture ~e8 il piano per ingannare Melia e farla unire agli Storm Chasers. Jenner ricever~e0 la Macchina Cattura da [CENSURATO]. Poi avviser~e0 il Team Xen della presenza di Melia nella Foresta di Goldenwood.
ink 230 342 96 24 a0
A 200 355 118 18 11.5 f9a72b r 18 b|AVANTI >
= projectrapture_2 1f8ur5z
ink 38 12 324 47 d110
A 45 38 400 36 26 141414 l 36|Progetto Rapture
ink 36 72 288 26 a0
A 41 84 290 18 11.5 f9a72b l 18 b|RISERVATEZZA: LIVELLO 5
ink 330 86 134 24 d110
A 334 98 126 18 13 1e1c1c c 18|PARTECIPANTI
paint 334 107 124 1 1e1c1c
ink 36 112 290 220 d110
A 41 126 284 212 11.5 1e1c1c l 19.3|A quel punto Melia dovr~e0 fuggire dalla Foresta di Goldenwood e tornare al Laboratorio di East Gearen.~0a~0aJenner la mander~e0 poi sul Percorso 2, dove le appariranno Spacea e Tiempa. Saranno loro a farle l'offerta.
ink 34 342 292 24 a0
A 41 355 140 18 11.5 f9a72b l 18 b|< INDIETRO
A 200 355 118 18 11.5 f9a72b r 18 b|AVANTI >
= projectrapture_3 xh2n80
ink 38 12 324 47 d110
A 45 38 400 36 26 141414 l 36|Progetto Rapture
ink 36 72 288 26 a0
A 41 84 290 18 11.5 f9a72b l 18 b|RISERVATEZZA: LIVELLO 5
ink 330 86 134 24 d110
A 334 98 126 18 13 1e1c1c c 18|PARTECIPANTI
paint 334 107 124 1 1e1c1c
ink 36 112 290 220 d110
A 41 126 284 212 11.5 1e1c1c l 19.3|Il ruolo di Karrina ~e8 distrarre chi accompagna Melia. Chiunque decida di aiutarla sar~e0 allontanato dal percorso principale. Proprio per questo le abbiamo affidato la MT Frantumaroccia.
ink 34 342 292 24 a0
A 41 355 140 18 11.5 f9a72b l 18 b|< INDIETRO
A 200 355 118 18 11.5 f9a72b r 18 b|AVANTI >
= projectrapture_4 3xlczu
ink 38 12 324 47 d110
A 45 38 400 36 26 141414 l 36|Progetto Rapture
ink 36 72 288 26 a0
A 41 84 290 18 11.5 f9a72b l 18 b|RISERVATEZZA: LIVELLO 5
ink 330 86 134 24 d110
A 334 98 126 18 13 1e1c1c c 18|PARTECIPANTI
paint 334 107 124 1 1e1c1c
ink 36 112 294 44 c50
ink 36 112 294 220 d110
A 41 126 286 38 11.5 8c2020 l 19.3|NON RIVELARE A JENNER LE INFORMAZIONI CHE SEGUONO
A 41 184 284 150 11.5 1e1c1c l 19.3|Al termine del Progetto Rapture si proceder~e0 a eliminare la carica di Jenner. Maggiori informazioni saranno riportate nel file "Progetto Eradicazione".
ink 34 342 150 24 a0
A 41 355 140 18 11.5 f9a72b l 18 b|< INDIETRO
= records_1 328wyl
use records
A 33 134 134 20 12 141414 l 20|Risa
A 176 134 140 20 12 141414 l 20|Elizabeth Raider
A 33 186 134 20 12 141414 l 20|Femmina
A 176 186 140 20 12 141414 l 20|19 giugno
A 33 238 134 20 12 141414 l 20|Gearen City
A 176 238 140 20 12 141414 l 20|18
paint 34 293 330 18 ffffff
A 33 302 220 20 12 141414 l 20|Malattia terminale, diagnosi:
paint 33 302 226 2 141414
paint 259 294 113 16 000000
cols 32 312 200 22 336
A 33 323 440 20 12 141414 l 20|Guarita
= records_2 1iadx8
use records
use nophoto
A 33 134 134 20 12 141414 l 20|Mosely
A 176 134 140 20 12 141414 l 20|Carmicle
A 33 186 134 20 12 141414 l 20|Femmina
A 176 186 140 20 12 141414 l 20|7 marzo
A 33 238 134 20 12 141414 l 20|District of Hope
A 176 238 140 20 12 141414 l 20|8 (all'ultimo avvistamento)
cols 32 293 300 20 336
A 33 302 440 20 12 141414 l 20|Scomparsa
= records_3 12z3ruv
use records
A 33 134 134 20 12 141414 l 20|Lavender
A 176 134 140 20 12 141414 l 20|Bloom
A 33 186 134 20 12 141414 l 20|Femmina
A 176 186 140 20 12 141414 l 20|20 aprile
A 33 238 134 20 12 141414 l 20|Dream District
A 176 238 140 20 12 141414 l 20|16
cols 32 293 300 20 336
A 33 302 440 20 12 141414 l 20|Ricoverata
= records_4 piryce
use records
A 33 134 134 20 12 141414 l 20|Veronica
A 176 134 140 20 12 141414 l 20|Vasile
A 33 186 134 20 12 141414 l 20|Femmina
A 176 186 140 20 12 141414 l 20|26 marzo
A 33 238 134 20 12 141414 l 20|Gearen City
A 176 238 140 20 12 141414 l 20|17
cols 32 293 300 42 336
A 33 302 440 42 12 141414 l 21|Ricoverata, trasformata in pietra.~0aNessuna cura trovata finora.
= records_5 11gfvu3
use records
use nophoto
A 33 134 134 20 12 141414 l 20|Talon
A 176 134 140 20 12 141414 l 20|Atriedes
A 33 186 134 20 12 141414 l 20|Maschio
A 176 186 140 20 12 141414 l 20|18 gennaio
A 33 238 134 20 12 141414 l 20|Akuwa Town
A 176 238 140 20 12 141414 l 20|45
cols 32 293 300 42 336
A 33 302 440 42 12 141414 l 21|Ricoverato, trasformato in pietra.~0aNessuna cura trovata finora.
= records_6 1qb03y4
use records
use nophoto
A 33 134 134 20 12 141414 l 20|???
A 176 134 140 20 12 141414 l 20|???
A 33 186 134 20 12 141414 l 20|Maschio
A 176 186 140 20 12 141414 l 20|???
A 33 238 134 20 12 141414 l 20|Kanto (Isole)
A 176 238 140 20 12 141414 l 20|Circa 53
cols 32 293 300 20 336
A 33 302 440 20 12 141414 l 20|Curato e dimesso
= records_7 waf2zo
cols 14 28 286 25 26
A 19 40 280 22 17 0a0a0a l 22 b|OSPEDALE DELLA SPERANZA
cols 14 57 150 20 78
A 19 67 160 18 13 141414 l 18|Archivio
paint 14 100 480 260 ffffff
A 21 115 472 236 12 141414 l 20.2|Isiah Halvard, eccellente neurochirurgo e medico vissuto ad Aevium prima della calamit~e0. Era famoso per l'incredibile 99% di successo dei suoi interventi.~0a~0aEra un grande, ma purtroppo la sua storia fin~ec in tragedia. Emersero prove innegabili di abusi e negligenze mediche ai danni del suo unico figlio. Fu incarcerato per le sue azioni, ma poco dopo evase, prese suo figlio e scomparve. Settimane dopo fu trovato morto in casa, e del figlio non c'era traccia.~0a~0aMor~ec poco prima del suo 48~b0 compleanno.
= records_9 1ghx7m
cols 12 28 288 31 82
A 19 43 286 26 18 1c1c1c l 26|Ospedale di Hiyoshi
cols 12 63 220 17 82
A 19 71 240 16 10 1c1c1c l 16 b|CARTELLE DEI PAZIENTI
cols 31 105 137 14 154
cols 174 105 138 14 154
cols 31 157 137 45 206
cols 174 157 138 14 206
cols 31 209 137 14 257
cols 174 209 138 45 257
cols 31 275 200 12 355
A 33 113 134 14 9 3f7a2c l 14 b|NOME
A 176 113 134 14 9 3f7a2c l 14 b|COGNOME
A 33 165 134 14 9 3f7a2c l 14 b|SESSO
A 176 165 134 14 9 3f7a2c l 14 b|ALTEZZA
A 33 217 134 14 9 3f7a2c l 14 b|RESIDENZA
A 176 217 134 14 9 3f7a2c l 14 b|ET~c0
A 33 281 200 14 9 3f7a2c l 14 b|DESCRIZIONE
A 33 188 134 20 13 1c1c1c l 20|Femmina
A 176 241 134 20 13 1c1c1c l 20|Vicina ai 40
cols 31 290 446 46 355
A 33 302 440 44 12 1c1c1c l 20|Lunghi capelli neri, cicatrice a forma di chiave sulla nuca. Sposata con Vitus Theolia. Madre di 4 figli.
= v135card 196dicx
ink 30 62 400 206 d165
A 36 72 440 16 10 4a5fa8 c 16|A chi di competenza
A 36 88 440 190 10 4a5fa8 l 15.9|A nome di Lady Angie, io, Cera, esigo varie cose dagli abitanti del Villaggio di Sashila.~0aEcco l'elenco:~0aIl necessario per cucinare~0aUna GROSSA nave~0aBiancheria da letto pulita~0a3 uova / 10 galloni di latte~0aSe le nostre richieste non saranno soddisfatte, il Villaggio di Sashila diventer~e0 una landa ghiacciata.~0aPortatemi queste cose al fortino brutto proprio vicino a Zorrialyn Coast.
= v13card_1 o7tnqc
base V13Card
A 36 72 440 200 10 6f8086 l 15.9|Mi chiamo Lunala e vengo dal 3~b0 distretto di Bridgeport. Oggi mi sono sottoposta all'Archetipo per la prima volta. Mi ha rifiutata.~0a~0aLe forze mi abbandonano... Il mio corpo non ha retto il suo immenso potere.~0a~0aChiedo scusa a mia madre. Non sono riuscita ad avere successo. Dite a Leo che mi mancher~e0. Per me ~e8 la fine.~0a~0aPer la vita. Lunga vita alla Garufa Incorporated.
A 60 325 392 16 10 6f8086 c 16|Lunala
= v13card_2 19tjkmz
base V13Card
A 36 72 440 206 10 6f8086 l 15.9|Mi chiamo Azar. Ho accolto in me il potere dell'Archetipo. Anche se sono riuscito a tenerlo dentro di me... non avevo l'attitudine per manifestarlo...~0a~0aNel farlo, i miei occhi sono andati distrutti. Senza la tecnologia della Garufa non potrei scrivere... i miei ultimi pensieri.~0aMalgrado le cure immediate che ho ricevuto, pare che l'Archetipo stesso stia spegnendo il mio corpo.~0aMarcy... Mia cara Marcy... Non ho potuto salvarti.
A 60 323 392 16 10 6f8086 c 16|Azar
= v13card_3 1g3pq4w
base V13Card
A 36 72 440 200 10 6f8086 c 15.9|Mi chiamo... Jessica. Io... riesco appena a parlare...~0a~0aLa prova della mitragliatrice... Io... non ho potuto... manifestarlo...~0a~0aCos~ec... tanti... proiettili...~0a~0a~0a~0aViva... la Garufa Incorporated...~0a~0a~0aMamma... ti voglio... bene...
A 60 325 392 16 10 6f8086 c 16|Jessica
= v13card_4 jmw0wg
base V13Card
A 36 72 440 200 10 6f8086 l 15.9|Mi chiamo Hannah. Mi sono sottoposta al potere dell'Archetipo. Non mi ha rifiutata, per~f2...~0a~0aPer la mia inettitudine, mi ~e8 stata diagnosticata la Sindrome della Genesi.~0aLa Sindrome della Genesi compare quando il corpo non ha la forza di sostenere il potere dell'Archetipo.~0aPer questo agisce come un parassita e prosciuga la vita di chi lo ospita.~0aAnche se l'Archetipo fosse rimosso ora, il mio corpo quasi certamente non sopravviverebbe. Addio.
A 60 324 392 16 10 6f8086 c 16|Hannah
= v13card_5 1uzgjc6
base V13Card
A 36 72 440 200 10 6f8086 l 15.9|Mi chiamo Gillian. Oggi mi sono sottoposta al potere dell'Archetipo.~0aPurtroppo mi hanno diagnosticato la Sindrome della Genesi. Ho perso del tutto la parola e credo che anche la vista stia svanendo.~0a~0aTutta... tutta la vita sulla Terra perir~e0?~0aPerch~e9 non sappiamo gestire il potere di Dio?~0a~0aEcco cosa ci meritiamo noi umani per la nostra arroganza.~0a~0aLa Garufa Incorporated ci salver~e0 tutti. Deve farlo.
A 60 324 392 16 10 6f8086 c 16|Gillian
= v13card_6 1fownul
base V13Card
A 36 72 440 206 10 6f8086 l 15.9|Mi chiamo Emma. Oggi mi sono sottoposta al potere dell'Archetipo ed ~e8 stato un totale fallimento.~0aNon sono riuscita a manifestarlo e sono stata ferita a morte durante una prova. Pensavo di avere del potenziale... E invece no.~0aI medici dicono che non mi resta molto. ~c8 crudele, vero? La vita ~e8 cos~ec crudele.~0aMa ~e8 la strada che io e gli altri volontari abbiamo scelto. All'umanit~e0 restiamo solo noi.~0a...Ne vale la pena, alla fine? Per che cosa vogliamo sopravvivere? ...Comunque, sto perdendo le forze.~0aLa Garufa Incorporated ~e8 la nostra ultima speranza. Vi prego, salvateci.
A 60 326 392 16 10 6f8086 c 16|Emma
= v13advertisement rbvma
ink 40 30 440 138 d150
A 50 48 420 36 23 0e0f22 c 36 b|CERCHIAMO PERSONALE!
A 60 87 400 72 15 27449a c 31.5 b|Cerchiamo studenti laboriosi, disposti a impegnarsi!
ink 38 166 200 28 d150
A 43 181 200 24 17 0e0f22 l 24 b|Requisiti:
ink 38 202 330 124 d150
A 43 216 330 100 15 27449a l 31.5 b|- Determinazione~0a- Bravura in matematica~0a- Ampie conoscenze mediche~0a- Esperienza di tirocinio
= v13advertisement_1 1lt4eas
ink 30 24 450 134 d175
A 40 47 430 36 23 3d0f38 c 36 b|CERCHIAMO GENTE!!!
A 40 84 430 80 14 c4558c c 27.5 b|S~cc~cc~cc, CERCHIAMO STUDENTI CHE SIANO... BOH, BRAVI A RECITARE O COSE COS~cc! FATECI RIDERE! STRAPPATE PARRUCCHE! FATE QUALCOSA!
ink 38 168 200 27 d175
A 41 181 200 24 16 3d0f38 l 24 b|REQUISITI:
ink 36 202 370 122 d175
A 41 216 370 96 14 c4558c l 30 b|- STUDIOSI~0a- BRAVI IN INGLESE~0a- GRANDI ESPERTI DI DRAMMI (E GOSSIP)~0a- ALMENO 10 ESPERIENZE SUL PALCO
= v13advertisement_2 1qwz92f
ink 40 24 440 138 d190
A 40 49 432 36 24 4b52b8 c 36 b|Cerchiamo personale. Ora.
A 44 87 424 72 14 e8962c c 27.5|NOI DI DISTRICT ELECTRICIANS CERCHIAMO STUDENTI CHE ECCELLANO IN INGEGNERIA ELETTRICA.
ink 40 166 200 28 d185
A 43 181 200 24 16 4b52b8 l 24|REQUISITI:
ink 40 202 300 122 d185
A 43 216 330 96 14 e8962c l 30|- STUDIOSI~0a- BRAVI IN INGEGNERIA~0a- BRAVI IN INGEGNERIA~0a- 3 ANNI DI ESPERIENZA
= v13advertisement_3 1fdtui1
ink 40 24 440 160 d185
N 40 49 432 36 48 16473c c 36|Cerchiamo personale!!
A 44 97 424 80 14 74ac34 c 29|Cerchiamo studenti che amino l'aria aperta e tutto ci~f2 che ~e8 botanica! Abbracciate un albero!
ink 38 172 200 24 d185
A 41 186 200 22 15 16473c l 22|Requisiti:
ink 38 204 320 118 d185
A 41 217 320 84 13 74ac34 l 26.5|- Fantasiosi~0a- Bravi in botanica~0a- Un po' di esperienza botanica~0a- Aver abbracciato almeno un albero
= v13paper 4pruz6
fill 100 40 320 26 60 50
E 60 53 392 28 27 f01818 c 28|SALDO IN SOSPESO!!
fill 14 74 478 94 20 180
E 17 90 476 92 27 f0ecec l 30|Con la presente si ricorda a RISA BURNETT che ha un debito in sospeso con l'Ospedale della Speranza. Una nota dei nostri medici:
fill 38 200 436 82 36 197
E 41 212 432 82 27 f8f8f8 l 30|Dov'~e8 il manager di Risa?? Ha dimenticato il debito che ha con me? Pagate subito o la sua malattia diventer~e0 pubblica.
fill 188 326 142 24 184 330
E 190 338 138 22 27 f0ecec r 22|Da pagare:
= v13paper_1 14w95o3
fill 64 36 422 60 60 100
E 40 49 432 30 27 f8f8f8 c 32|I LIMITI DEL BURATTINAIO
paint 106 60 300 2 f8f8f8
E 40 81 432 30 27 f8f8f8 c 32|E LE SUE GLORIOSE REGOLE~7e!
paint 106 92 300 2 f8f8f8
fill 24 98 466 234 60 97
fill 24 332 412 26 60 97
E 35 115 454 236 27 f8f8f8 l 30.5|1.) Il Burattinaio non pu~f2 manipolare il mondo reale!~0a2.) ~c8 impossibile distruggere il Burattinaio dal suo mondo!~0a3.) Il Burattinaio dice sempre la verit~e0, anche se ~e8 una bugia.~0a4.) Il Burattinaio non far~e0 mai del male a nulla che non sia un oggetto.
= v13paper_2 eta75q
fill 64 36 422 30 60 70
E 40 52 432 30 27 d8b8c0 c 30|Motore Ligosomnia
paint 160 63 192 2 d8b8c0
fill 20 68 470 262 60 67
fill 20 330 428 28 60 67
E 24 84 466 236 27 d8b8c0 l 29.5|Presentato da Xara e Jean come progetto dell'ultimo anno. Lo scopo era portare avanti le ricerche di Zania di Unima. Il motore proietta i sogni degli umani (non dei Pok~e9mon) in un piano digitale. Cos~ec si potrebbe entrare nel subconscio di qualcuno ed esaminare le possibili cause delle sue ansie.
E 24 342 416 26 27 d8b8c0 c 28|"I sogni cedono il passo al subconscio"
= v13paper_3 m06pax
fill 64 36 422 30 60 70
E 40 52 432 30 27 d8b8c0 c 30|Motore Ligosomnia
paint 160 63 192 2 d8b8c0
fill 18 68 478 230 60 67
E 24 84 460 236 27 d8b8c0 l 29.5|Il Motore Ligosomnia partecip~f2 anche al concorso per la borsa di studio Top-Notch Student, ma alla fine perse contro il Sakitron, creato da Saki Blakeory.~0aDopo la sconfitta, Xara e Jean abbandonarono ogni lavoro sul motore.~0a~0aO almeno, cos~ec credevano tutti.
= v13xenpurgisproposal 1k7oxyw
fill 50 10 414 36 300 6
A 60 30 392 28 19 e8e8e8 c 28|Proposta Xenpurgis
fill 50 58 414 290 300 56
A 54 72 408 240 13 e8e8e8 l 25.8|Lo Xenpurgis ~e8 stato progettato per essere lo Squarcio Dimensionale pi~f9 potente mai creato.~0aGrazie all'enorme quantit~e0 di energia ottenuta dal Laboratorio dei Pok~e9mon Ombra e da altre fonti, abbiamo reso possibile l'impossibile. Liberare lo Xenpurgis a Grand Dream City garantir~e0 il successo del Progetto Renovar~e9.
A 96 310 360 40 13 c02828 l 26|Proposta approvata da~0aMadame X
= v13xenpurgisproposal2 xeiwr1
fill 47 6 421 208 300 4
fill 100 214 360 34 300 4
A 51 21 412 224 13 e8e8e8,d83030 l 25.8|Dopo molte prove, abbiamo trovato un modo per rendere lo Xenpurgis assolutamente ^imbattibile. Perch~e9 sia possibile, dobbiamo collocare quattro punti di energia in determinate aree (indicate nel rapporto precedente). L'importanza dei punti sar~e0 spiegata meglio in un prossimo rapporto.
= v13xenpurgisproposal3 16dr5mo
fill 47 4 418 262 300 2
A 51 20 412 250 13 e8e8e8 l 25.8|Di solito uno Squarcio Dimensionale ~e8 composto da una sola anima. Io sto provando a usarne pi~f9 di una. Il problema ~e8 che, per quanto mi sforzi, non riesco a fondere tutte le anime in un unico essere, come una chimera. Posso per~f2 collegarle come nodi: tutte separate, eppure connesse nello stesso momento.~0aDevo fare altre prove.
= v13warning 1y6mdzq
fill 118 22 276 42 110 10
E 122 44 268 44 60 f83030 c 44|ATTENZIONE!
= v13warning_1 hzjd4a
fill 118 22 276 42 110 10
E 122 44 268 44 60 f83030 c 44|ATTENZIONE!
fill 4 100 504 200 300 340
A 11 112 492 184 12 f83030 l 24|ALLERTA: tornado nella zona di Spotlight City!~0aALLERTA: grandine tra Kugearen e Amberette Town!~0aALLERTA: forti temporali nella zona del Percorso 4!~0aALLERTA: grandine nella zona di Sheridan Village!~0aALLERTA: grandine nella zona di Hiyoshi City!~0aALLERTA: forti temporali nella zona di Hiyoshi City!~0aALLERTA: venti forti nella zona di Hiyoshi City!~0aALLERTA: tornado nella zona di Hiyoshi City!
= xentransmission_2 hmqsb4
rows 126 334 262 30 110
E 60 349 392 26 27 f8e8e8 c 26|Trasmissione in arrivo...
= xentransmission_3,xentransmission_4,xentransmission_5,xentransmission_6,xentransmission_7,xentransmission_8,xentransmission_9,xentransmission_10,xentransmission_11,xentransmission_12,xentransmission_13,xentransmission_14,xentransmission_15,xentransmission_16 10nwjri,8s59tt,1awi1f1,vvmpqg,7non5m,bh4es7,dt1gsq,bonvjq,1muit2c,14x5nmc,5w7qi3,1kyllad,qw0puh,13k6wpv
fill 186 64 136 31
E 156 80 192 30 27 a8d0dc c 30 o=284858|Priorit~e0 alta
fill 186 192 136 31
E 156 208 192 30 27 a8d0dc c 30 o=284858|Priorit~e0 bassa
= 13-5calendar,terajuma_calender 198molt,tw8ow1
fill 8 38 497 24 250 34
A 6 49 60 20 14 d8f0f0 c 20|Lun
A 65 49 60 20 14 d8f0f0 c 20|Mar
A 128 49 62 20 14 d8f0f0 c 20|Mer
A 191 49 62 20 14 d8f0f0 c 20|Gio
A 254 49 62 20 14 d8f0f0 c 20|Ven
A 318 49 62 20 14 d8f0f0 c 20|Sab
A 385 49 62 20 14 d8f0f0 c 20|Dom
A 448 49 54 20 14 d8f0f0 c 20|Sett.
= countdowngo 12tdae8
fill 100 120 330 140
A 100 193 330 100 84 4a78ac c 100 b|VIA!
= blacksteepleflshbck 1evimw8
fill 181 132 78 20 179 142
A 178 142 84 18 10 5a4038 c 18|Eh?
= blacksteepleflshbck_1 1jnx9g
fill 202 184 80 18 206 185
A 200 193 82 18 10 5a4038 c 18|Che c'~e8?
= blacksteepleflshbck_3 n4xozq
fill 173 187 78 18 172 196
A 170 196 84 18 10 5a4038 c 18|A-Aspetta!
= missingposter opspig
ink 110 0 260 50 a0
ink 110 36 270 54 a0 0.06
ink 36 296 434 110 a0 0.053
tilt c 263 31 34 4 250 c01f2d|SCOMPARSA
tilt c 260 69 14 4 250 181414|HAI VISTO QUESTA RAGAZZA?
tilt c 246 317 13 3.8 370 b52838|ET~c0: 18 | SESSO: FEMMINA | ALTEZZA: 170 CM
tilt c 246 340 13 3.8 385 b52838|PESO: 61 KG | OCCHI: BLU | CAPELLI: ROSSI
tilt c 243 359 10 3.8 350 2a2020|VISTA L'ULTIMA VOLTA CON UNA MAGLIETTA BIANCA
tilt c 243 375 10 3.8 350 2a2020|E UNA GIACCA NERA CON LE MANICHE A TRE QUARTI
= meliaaudition 16eljxa
paint 0 152 512 88 000000
E 10 171 492 40 54 e8a828 c 38|PROVINO DI MELIA
E 10 208 492 40 54 e8a828 c 38|(CASSETTA)
= motivationbar5 1w9s99g
fill 20 26 480 40
A 20 47 472 34 24 ea3535 c 34 b|MOTIVAZIONE AL MASSIMO!!!
= obeliskformat_2 1w7w3cu
ink 136 168 240 54 l118
A 100 195 312 60 34 949490 c 60|BENVENUTI
= rorimaction oz8k7l
fill 4 133 90 29 440 120
A 6 146 84 22 16 f8f8f8 l 22 b|SCENA
fill 102 122 380 33 440 118
N 110 140 380 34 36 f8f8f8 l 34|LOTTA N. 1
fill 4 171 182 29 440 164
A 6 185 178 22 16 f8f8f8 l 22 b|PRODUZIONE
fill 4 213 146 29 440 204
A 6 225 142 22 16 f8f8f8 l 22 b|REGISTA
= rorimaction2 1fokwkc
fill 4 133 90 29 440 120
A 6 146 84 22 16 f8f8f8 l 22 b|SCENA
fill 102 122 380 33 440 118
N 110 140 380 34 36 f8f8f8 l 34|LOTTA N. 2
fill 4 171 182 29 440 164
A 6 185 178 22 16 f8f8f8 l 22 b|PRODUZIONE
fill 4 213 146 29 440 204
A 6 225 142 22 16 f8f8f8 l 22 b|REGISTA
= clapboard1,clapboard2,clapboard3 1rsef23,1wmo805,1ucaciz
fill 10 226 120 20 200 236
A 14 236 160 18 12 f8f8f8 l 18|N. PROD.
fill 66 256 90 20 60 262
A 68 266 90 18 12 f8f8f8 c 18|SCENA
fill 218 256 80 20 210 262
A 218 266 80 18 12 f8f8f8 c 18|CIAK
fill 360 256 80 20 350 262
A 360 266 80 18 12 f8f8f8 c 18|RULLO
fill 8 364 56 20 6 362
A 11 374 54 18 12 f8f8f8 l 18|DATA
fill 340 364 92 20 337 362
A 346 374 92 18 12 f8f8f8 l 18|AUDIO
fill 8 402 110 20 6 400
A 9 412 110 18 12 f8f8f8 l 18|PRODUZ.
fill 8 442 110 21 6 440
A 9 453 106 18 12 f8f8f8 l 18|REGISTA
= clapboardaction y5csel
fill 100 276 320 106
A 90 332 330 90 60 ffffff c 90 b o=000000|AZIONE!
= sakistream 10yarbe
fill 36 230 280 18 200 300
A 37 239 280 16 10 f0f0f0 l 16|Esploriamo l'ignoto!! Pazzesco!!!!
fill 63 251 200 17 200 300
A 64 260 240 16 10 f0f0f0 l 16|Categoria: Vita reale
fill 404 118 74 20 470 111
A 405 128 72 16 8 f8f8f8 l 16|Omd Saki!
fill 393 160 85 18 470 111
A 394 168 82 16 8 f8f8f8 l 16|Saki? Puoi
fill 326 178 152 18 470 111
A 327 185 150 16 8 f8f8f8 l 16|rispondermi ai DM?
fill 424 196 54 17 470 111
A 425 204 52 16 8 f8f8f8 l 16|Ritira
fill 326 213 152 49 470 111
A 327 221 150 48 8 f8f8f8 l 16|subito quello che hai detto sui tipi Erba.
= sakistream_1,sakistream_2 1301f08,cktfua
fill 36 230 280 18 200 300
A 37 239 280 16 10 f0f0f0 l 16|Esploriamo l'ignoto!! Pazzesco!!!!
fill 63 251 200 17 200 300
A 64 260 240 16 10 f0f0f0 l 16|Categoria: Vita reale
fill 404 118 74 20 470 111
A 405 128 72 16 8 f8f8f8 l 16|Omd Saki!
fill 393 160 85 18 470 111
A 394 168 82 16 8 f8f8f8 l 16|Saki? Puoi
fill 326 178 152 18 470 111
A 327 185 150 16 8 f8f8f8 l 16|rispondermi ai DM?
fill 424 196 54 17 470 111
A 425 204 52 16 8 f8f8f8 l 16|Ritira
fill 326 213 152 49 470 111
A 327 221 150 48 8 f8f8f8 l 16|subito quello che hai detto sui tipi Erba.
fill 326 279 152 66 470 111
A 327 287 150 66 8 f8f8f8 l 16|Dove sei finita? ~c8 da un sacco che cerco di contattarti!!!
= sakistream_3 1h5msp
fill 36 230 280 18 200 300
A 37 239 280 16 10 f0f0f0 l 16|Esploriamo l'ignoto!! Pazzesco!!!!
fill 63 251 200 17 200 300
A 64 260 240 16 10 f0f0f0 l 16|Categoria: Vita reale
fill 340 115 130 20 470 111
A 326 125 152 16 8 f8f8f8 c 16|Connessione...
= sakistream_4 1skh50u
fill 36 230 280 18 200 300
A 37 239 280 16 10 f0f0f0 l 16|Esploriamo l'ignoto!! Pazzesco!!!!
fill 63 251 200 17 200 300
A 64 260 240 16 10 f0f0f0 l 16|Categoria: Vita reale
fill 326 129 152 36 470 111
A 327 137 150 34 8 f8f8f8 l 16|Cavolo, ~e8 caduta la connessione...
= teraresultsscreen 1no38fg
fill 180 8 150 26
A 100 20 312 22 13 ffffff c 22|S~ec, sono morti!
fill 20 90 240 22 14 84
A 24 101 240 20 12 ffffff l 20|Ricompense
fill 48 114 190 22 14 84
A 51 125 190 20 12 ffffff l 20|Nucleo di Diamante
fill 48 139 190 22 14 84
A 51 149 190 20 12 ffffff l 20|Nucleo di Perla
fill 48 163 190 22 14 84
A 51 173 190 20 12 ffffff l 20|Piumpotenza
fill 48 188 190 22 14 84
A 51 198 190 20 12 ffffff l 20|Caram. Esp. XL
fill 48 216 160 22 14 84
A 51 227 170 20 12 ffffff l 20|Caram. Esp. L
fill 48 245 160 22 14 84
A 51 256 170 20 12 ffffff l 20|Caram. Esp. XL
fill 48 273 150 22 14 84
A 51 284 150 20 12 ffffff l 20|Caram. Esp. L
= v13hueyreward,v13hueyreward_1,v13hueyreward_2 eranr3,cofbe,1nyta2l
fill 28 38 138 24 100 37
A 29 50 134 22 14 555555 l 22|NOME
fill 172 37 60 26 200 37
A 174 50 56 22 13 555555 c 22|MEDIA
fill 270 38 152 24 340 37
A 271 50 150 22 14 555555 l 22|NOME
fill 428 37 60 26 460 37
A 430 50 56 22 13 555555 c 22|MEDIA
= pathways2 1hct5ni
ink 106 26 116 36 w170
ink 288 26 120 36 w170
A 100 43 124 30 20 ffffff c 30 b s=00000090|Via 1
A 288 43 124 30 20 ffffff c 30 b s=00000090|Via 2
= m2party rq12ab
ink 90 292 340 33 g10
A 90 308 332 26 17 3ff0a0 c 26|Central Building, 99~b0 piano!
ink 160 328 190 33 w165
A 130 344 252 26 16 f8d8f0 c 26|QUANDO: 16 DIC
ink 124 70 282 142 b0
cols 154 70 200 140 226
A 100 109 316 74 40 3fa4ff c 74 b|SERATA
A 100 178 316 74 40 ffffff c 74 b|FESTA!
= enemy_phase_s 13ld3c5
melt 46 112 454 52
A 60 138 436 50 34 f0a030 c 50 b o=8c1c20|FASE NEMICA
= player_phase_s 1i6z0gw
melt 36 112 480 52
A 60 138 436 50 34 f0a030 c 50 b o=8c1c20|FASE ALLEATA
= wave_clear_s 19873xx
melt 36 112 480 52
A 60 138 436 50 34 f0a030 c 50 b o=8c1c20|ONDATA VINTA!
= blakeoryatheneumsearch g5waln
ink 78 106 220 29 a0
A 82 121 300 20 14 9090a8 l 20|Cerca...
ink 40 148 200 28 d95
A 42 162 330 24 16 14142a l 24|RISULTATI
= blakeoryatheneumsearch_1 15lqpbd
ink 40 148 200 28 d95
A 42 162 330 24 16 14142a l 24|RISULTATI
= blakeoryatheneumsearch_5 1h12x3i
ink 40 148 200 28 d95
A 42 162 330 24 16 14142a l 24|RISULTATI
ink 78 106 220 29 a0
A 82 121 300 20 14 14141f l 20|Intercettore
= blakeoryatheneumsearch_2 667her
ink 40 148 350 28 d95
A 42 162 370 24 16 14142a l 24|RISULTATI - 24 TROVATI
ink 40 184 420 143 d120
A 42 194 420 118 12 23233c l 19.2|Madame X [Criminale]~0aMadame Ex [Programma TV]~0aMadame Hex [Personaggio TV]~0aMadame Dex [Personaggio di Internet]~0aMadame Blissey [Veterana di guerra]~0aMadame Nurse [Programma TV]~0aMadame Aroma [Comitato esecutivo del carnevale]
ink 40 330 100 20 d100
A 42 340 140 18 11 14142a l 18|[MOSTRA ALTRO]
= blakeoryatheneumsearch_3 6kvdfo
ink 78 106 220 29 a0
A 82 121 300 20 14 14141f l 20|Intercettore
ink 40 148 326 28 d95
A 42 162 322 24 16 14142a l 24|RISULTATI - 1 TROVATO
ink 40 184 420 26 d120
A 42 194 420 18 12 23233c l 19.2|L'Intercettore [INFORMAZIONI RISERVATE]
= blakeoryatheneumwebpage_1 19qajxd
ink 38 92 270 220 d110
A 42 104 262 212 12 23233c l 19.2|Madame X ~e8 a capo dell'organizzazione criminale Team Xen.~0a~0aSi fanno molte ipotesi su dove si trovi e quali siano i suoi obiettivi, ma nulla ~e8 confermato. Altre informazioni sul suo conto scarseggiano.~0a~0aMadame X ~e8 ancora latitante.
= riftflashback_1 u04mtp
fill 60 168 400 40
E 60 190 392 30 27 f8f8f8 c 28|Perch~e9 mi sento cos~ec?
= riftflashback_2 hi70aj
fill 60 168 400 40
E 60 190 392 30 27 f8f8f8 c 28|C'~e8 qualcosa di reale?
= riftflashback_3 1sm9fht
fill 40 168 440 40
E 40 190 432 30 27 f8f8f8 c 28|Mi manchi... Ma so che non ~e8 reale...
= riftflashback_4 1sgpa72
fill 60 168 400 40
E 60 190 392 30 27 f8f8f8 c 28|Che calore...
= prologuesong 4ubp88
fill 0 0 1536 1152
at 0 0
E 0 84 512 90 27 5cc85c c 30 b o=102010|Oh, per colui~0ache canta~0adi tempi migliori...
at 512 0
E 0 114 512 30 27 5cc85c c 30 b o=102010|Scaccia la tua tristezza!
at 1024 0
E 0 114 512 30 27 5cc85c c 30 b o=102010|Immergiti nella luce...
at 0 384
E 0 84 512 60 27 5cc85c c 30 b o=102010|Oh, per colui~0ache cerca la luce che guida...
at 512 384
E 0 112 512 30 27 5cc85c c 30 b o=102010|L'era dell'odio sta svanendo!
at 1024 384
E 0 18 512 60 27 5cc85c c 30 b o=102010|Addio, addio...~0aGli Angeli canteranno...
at 0 768
E 0 36 512 30 27 5cc85c c 30 b o=102010|"Bagnati nella nostra luce!"
at 512 768
E 0 18 512 60 27 5cc85c c 30 b o=102010|Addio, addio...~0aAlle nostre pene e al dolore...
at 1024 768
E 0 30 512 30 27 5cc85c c 30 b o=102010|E tutti ci bagneremo nella luce di Dio!
= v14vitusstorm 1c8rgo9
at 512 384
cols 10 96 492 34 94
A 20 111 472 30 19 f8f8f8 c 30|D E A   D E L L A   L U N A
= records
cols 14 28 286 25 26
A 19 40 280 22 17 0a0a0a l 22 b|OSPEDALE DELLA SPERANZA
cols 14 57 150 20 78
A 19 67 160 18 13 141414 l 18|Cartelle dei pazienti
cols 31 106 137 48 153
cols 174 106 139 48 153
cols 31 158 137 48 204
cols 174 158 139 48 204
cols 31 210 137 47 255
cols 174 210 139 47 255
cols 32 277 200 15 336
A 33 115 134 14 9 e3125f l 14 b|NOME
A 176 115 134 14 9 e3125f l 14 b|COGNOME
A 33 168 134 14 9 e3125f l 14 b|SESSO
A 176 168 134 14 9 e3125f l 14 b|DATA DI NASCITA
A 33 220 134 14 9 e3125f l 14 b|LUOGO DI RESIDENZA
A 176 220 134 14 9 e3125f l 14 b|ET~c0
A 33 284 200 14 9 e3125f l 14 b|STATO ATTUALE:
= nophoto
rows 338 154 138 60 340
A 338 171 138 60 15 1c1c1c c 27 b|FOTO~0aMANCANTE
= v13healthbar,v13healthbar_1,v13healthbar_2,v13healthbar_3 1hvcwz8,12fhmuj,klosf9,1am3dyu
fill 160 8 190 22
E 130 20 248 24 27 f8f8f8 c 26|SPACEA E TIEMPA
= quest#01 5kbqb1
card clock|POK~c9MON RUBATO!|Stavo passeggiando con il mio Starly dalle parti di Oceana Pier quando un tizio me l'ha rubato all'improvviso!~0aPer favore, qualcuno lo recuperi! Non ho altri Pok~e9mon per farlo da me.
= quest#02 ddve90
card clock|MADRE SCOMPARSA|Ciao, sono Sasha del Petal Salon. Mia madre Rosa ~e8 uscita per un appuntamento dal parrucchiere, ma... non ~e8 ancora tornata e sono passati giorni... Vi prego con tutto il cuore! Aiutatemi!
rows 116 330 100 15 114
rows 116 345 100 14 114
A 122 343 86 14 14 ffffff c 14 s=00000078|Taglio
= quest#03 1wop0cv
card clock|LA BIBLIOTECA NASCOSTA|La leggenda narra di una biblioteca segreta nascosta da qualche parte sotto East Gearen City.~0a~0aCerco qualcuno che voglia aiutarmi a trovare questo luogo antico e affascinante!
= quest#04 1imt9ne
card clock|LETTERA D'AMORE|Parto tra poco e ho una faccenda in sospeso per cui potrebbe servirmi una mano.
= quest#05 9h9sj1
card clock|POK~c9MON PERICOLOSI|Aspettavo l'arrivo della mia nave quando uno strano gruppo di Pok~e9mon ~e8 comparso all'improvviso e mi ha attaccato!~0aErano fortissimi! Qualcuno se ne occupi, per favore!
= quest#06 1859md4
card clock|RICHIESTA DI LOTTA!|Ciao! Cerco un Allenatore con cui lottare. Mi serve il tuo aiuto! Solo Allenatori seri.~0a~0aNon andarci piano con me. Sar~f2 sul tetto del Chrisola Hotel.
= quest#07 n0bmv5
card clock|MUSICA MALEDETTA!|Di notte dal seminterrato del nostro hotel arriva una musica strana e fortissima.~0aD~e0 fastidio a clienti e visitatori! Per i dettagli chiedete di me alla reception del Chrisola Hotel.
= quest#08 1gb4i29
card clock|LA BIBLIOTECA NASCOSTA 2|Credo di sapere dove si trova la Biblioteca Nascosta! Mi serve qualcuno che mi aiuti.~0a~0aSiamo quasi alla fine!
= quest#09 5id16p
card no|MERCE RUBATA|Dei teppisti hanno rubato la nostra merce e stanno cercando di scappare!~0a~0aInseguiteli, per favore!
= quest#10 qlkpqp
card no|TAGLIA?|Non alleno Pok~e9mon, ma sul Percorso 2 ce n'~e8 uno carinissimo e lo voglio! Me lo prenderesti?~0a~0aTi aspetto all'Arena di Sheridan!
= quest#11 l8vazk
card clock|RECUPERA UNO STRUMENTO|Sul Percorso 2 vendono uno strumento, ma non posso andarci. Qualcuno pu~f2 andare a prendermelo, per favore?~0a~0aGrazie. :)
= quest#12 12qzwda
card no|RICHIESTA DI LOTTA 2|Cerco un altro Allenatore con cui lottare. ~c8 molto importante per me. Solo Allenatori seri!~0aDi notte mi trovi fuori dal Cherry Blossom Inn.
= quest#13 rqj4k1
card no|IL SEGRETO DEI FRAMMENTI NERI|Stiamo indagando sui Frammenti Neri al Sito di Scavo di Terajuma. Se sei un Allenatore che vuole saperne di pi~f9 sui Frammenti Neri, vieni a trovarci!
= quest#14 14ea7na
card clock|FENOMENO ANOMALO|Lavoro come scienziato all'Istituto Meteorologico sul Monte Terajuma. Da un po' strani fenomeni disturbano i nostri radar!~0aAiutateci a indagare su questi problemi!
cover 336 292 128 54
A 336 305 130 60 14 ffffff c 24 s=00000078|Istituto~0aMeteorologico
= quest#15 111vlkc
card no|COSTRUIRE PONTI|La mia impresa edile ha contribuito a costruire ponti in tutta la Giungla di Terajuma. Da un po' i miei operai (dei Pok~e9mon) si rifiutano di lavorare! Mi aiuti a rimetterli in riga?
= quest#16 1q6zedr
card clock|PERSONA SOSPETTA!|C'~e8 una persona misteriosa che si aggira per Helojak Island ora che il Team Xen se n'~e8 andato.~0a~0aDate un'occhiata per me. :)
= quest#17 9l6giv
card clock|RICHIESTA DI LOTTA 3|Cerco un Allenatore serio di Terajuma con cui lottare. ~c8 davvero importante, quindi, di nuovo: solo Allenatori seri, per favore!
= quest#18 12fam8m
card no|L'ENIGMA DEL FARO|I fari intorno a Terajuma sono spenti da un po' di tempo. Mi serve qualcuno che indaghi.~0a~0aGrazie!
= quest#19 1b9r2qi
card clock|~c8 L'ORA DEL QUIZ!|Ho preparato un quiz per chiunque voglia provarlo!~0aSe tu o qualcuno che conosci volete fare il mio quiz, venite a trovarmi a casa mia a Kristiline Town.
= questneo1 1sew527
card no|L'ENIGMA DELLA POK~c9 BALL|Pare che i gestori dell'Emporio Pok~e9 Ball abbiano strani problemi di scorte. Cerco un Allenatore onesto che vada a vedere se pu~f2 dare loro una mano.
= questneo2 a7nnr1
card no|RIPRISTINO DELLA FORESTA|La Foresta di Goldenwood ~e8 in rovina dall'attacco del Team Xen. Colgo l'occasione per riportarla com'era, o magari anche meglio. Sar~e0 un lavoraccio, ma ne varr~e0 la pena.
= questneo3 1ddk5fm
card no|OPPORTUNIT~c0 AL CENTRO COMMERCIALE|Nel nuovo Everglade Mall ci sono due spazi liberi in affitto. Pare che uno sia gi~e0 stato prenotato da Witch, una dipendente del Laboratorio di Gearen. Puoi metterti d'accordo con lei? Ok ciao.
= questneo4 1twx716
card no|RECUPERO DEL NAUFRAGIO|Il relitto della S.S. Oceana ~e8 ancora sul fondale e temiamo che danneggi l'ecosistema marino. Ci serve l'aiuto di un Allenatore che sappia usare Sub!
= questsashila1 kved4w
card no|LEGGENDA DEL VUOTO|Studio le origini e i misteri del Voidal Chasm. Mi serve solo qualcuno disposto a fare indagini, sopralluoghi e ricerche con me!
= questsashila2 1uuoaey
card no|DELINQUENTI DELLE TERRE DESOLATE|Un gruppo di ladri si ~e8 rintanato a Fort Rystrine. Pensateci voi.
= questsashila3 kfgwdd
card no|MIA SORELLA ~c8 CADUTA!|Io e mia sorella giocavamo nel deserto anche se la mamma non voleva. Ci siamo allontanati troppo, ~e8 arrivata una tempesta di sabbia... E cercando riparo mia sorella ~e8 caduta in una grossa buca e ora non c'~e8 pi~f9!
= questsashila4 147lwjj
card no|DEVO DIVENTARE PI~d9 FORTE!|Ho viaggiato in lungo e in largo, ma non ho mai trovato un Allenatore alla mia altezza. O almeno, non da... allora.~0aHo un disperato bisogno di diventare pi~f9 forte. Qualcuno lotti con me, per favore.
= questwg1 y3p6ny
card no|PROBLEMI AL GENERATORE|Ho urgente bisogno di un Allenatore capace per risolvere un fenomeno recente che potrebbe segnare la fine di West Gearen. Non posso dire altro. Accetta e ti dar~f2 i dettagli!
= questwg2 1x3x00f
card no|CASA IN CUSTODIA|Devo andare fuori citt~e0 per qualche ora e mi serve qualcuno che badi alla casa di Saki Blakeory. Semplice, no? Ho molti soldi, quindi la paga sar~e0 buona.
= questwg3 1x4bdd8
card clock|LA BIBLIOTECA NASCOSTA 3|File audio allegato.
= questlegend qhsqzn
rows 28 36 452 32 27
A 37 50 440 24 19 ffbf5e l 24 b|LEGENDA DELLE MISSIONI
rows 28 124 456 62 27
A 36 140 446 54 15 ffffff,ffbf5e l 27|^A ^TEMPO: la missione pu~f2 scadere dopo un po'. Falla in fretta!
rows 28 234 456 84 27
A 36 248 446 82 15 ffffff,ffbf5e l 27|^PI~d9 ^STRADE: la missione pu~f2 cambiare in base alle tue scelte. Anche le ricompense possono variare.
= questbuildingbridges sbfvsm
fill 100 160 312 40
E 60 180 392 30 27 f8f8f8 c 27|La mia diagnosi ~e8...
= questbuildingbridges_1 1ajzy30
fill 60 110 392 130
N 60 180 392 60 64 f8f8f8 c 60|Tristezza
= completed! zpzq5h
ink 84 142 370 54 w225
A 90 173 350 46 32 ffffff c 46 b|COMPLETATA!
= tutorial_ruthless 1p8h600
fill 160 52 200 50 256 108
A 100 80 312 36 24 8c8a72 c 36 b|Rapporto 2
fill 20 116 374 60 60 110
E 25 132 372 56 27 8c8a72 l 26|I Pok~e9mon Prisma sono Pok~e9mon aggressivi che si trovano allo stato brado.
fill 18 188 474 76 60 110
E 22 202 470 76 27 8c8a72 l 26|Si riconoscono dalla loro aura colorata.~0aSe ne trovi uno, NON AVVICINARTI senza essere pronto! Sono tipi tosti!
= tutorial_ruthless1 zr1r6b
fill 160 52 200 50 256 108
A 100 80 312 36 24 8c8a72 c 36 b|Rapporto 2
fill 40 106 444 202 256 104
E 45 121 436 200 27 8c8a72 l 26|In lotta questi Pok~e9mon attivano l'aura che li circonda e le loro statistiche aumentano.~0a~0aStranamente, quando vengono catturati, possono avere con s~e9 un oggetto chiamato "Prisma Nero".~0a~0aC'~e8 forse un legame?
= tutorial_ruthless2 xns4m
fill 160 52 200 50 256 108
A 100 80 312 36 24 8c8a72 c 36 b|Rapporto 1
fill 14 116 476 140 256 110
E 17 131 472 134 27 8c8a72 l 26.5|I Pok~e9mon Spietati sono tali di nome e di fatto! Sono aggressivi e pi~f9 forti dei Pok~e9mon normali!~0aCi sono un paio di cose da tenere a mente quando ne incontri uno...
= tutorial_ruthless3 163tnyk
fill 160 52 184 50 256 102
A 100 73 280 36 24 8c8a72 c 36 b|Rapporto 1
fill 8 118 352 120 340 90
fill 344 97 107 19 340 90
E 317 107 160 20 27 8c8a72 c 20|Scudo attivo
fill 450 118 55 38 340 90
A 452 127 54 40 9 8c8a72 l 19|Non~0aattivo
fill 405 207 52 22 340 90
E 407 217 90 20 27 8c8a72 l 20|Tipi
E 13 126 356 100 27 8c8a72 l 31|Scudi: quando i PS scendono a 0, uno scudo si rompe. Rotti tutti gli scudi, puoi mandarlo KO per sempre!
fill 8 238 480 36 340 90
fill 28 274 451 24 340 90
E 24 251 470 62 27 8c8a72 l 30|Ma attenzione! Quando uno scudo si rompe possono esserci strani effetti! Come un cambio di tipo!
= tutorial_ruthless4 kj79i6
fill 160 52 200 50 256 108
A 100 73 312 36 24 8c8a72 c 36 b|Rapporto 1
fill 14 104 476 154 256 100
E 25 121 460 150 27 8c8a72 l 30|Fenomeni segnalati alla rottura dello scudo:~0aalterazioni del Campo,~0aalterazioni di Abilit~e0 e mosse,~0arichieste di aiuto dei Pok~e9mon Spietati,~0aa volte cambiamenti del meteo e altro!
= tutorial_fields 1y2ihzn
fill 180 62 160 26 256 58
E 100 74 312 26 27 a8a690 c 26|Gli effetti dei Campi!
fill 30 92 446 176 256 58
E 36 106 444 160 27 a8a690 l 30|Gli Allenatori di Aevium sono abituati a sfruttare l'ambiente a loro vantaggio! I Campi possono potenziare (o indebolire) certe mosse e abilit~e0.~0aI Campi si annunciano con un messaggio all'inizio della lotta.
ink 40 294 250 32 d125
E 50 309 420 26 27 50505c l 26|Le strade sono affollate...
at 512 0
fill 44 76 440 148 256 58
fill 484 138 14 26 256 58
E 44 88 442 130 27 a8a690 l 30|Ti sei perso il messaggio? Niente paura!~0aPremendo {L} o {R} puoi controllare su quale Campo ti trovi.~0aPuoi anche aprire il registro della lotta con {Y}.
ink 30 234 360 24 l110
E 37 247 450 26 27 f8f8f8 l 26|Delle macchine ronzano sullo sfondo.
fill 28 304 456 28 256 58
E 30 316 452 26 27 a8a690 c 26|Sfruttare i Campi ~e8 la chiave del successo!
at 1024 0
fill 60 64 380 26 256 58
E 50 76 412 26 27 a8a690 c 26|Vuoi sapere cosa fa un Campo?
fill 44 96 430 118 256 58
fill 44 212 266 28 256 58
E 48 108 426 92 27 a8a690 l 30|Trovando in giro per il mondo i dati sui Campi puoi ottenere una guida completa e dettagliata! Tieni d'occhio i digipad dorati.
E 48 226 258 26 27 a8a690 r 26|Sono fatti cos~ec!
at 0 384
fill 150 62 200 26 256 58
E 100 74 312 26 27 a8a690 c 26|Cambiare il Campo!
fill 24 94 456 178 256 58
E 26 108 452 154 27 a8a690 l 30|I Campi non restano sempre uguali! A seconda del Campo e della mossa usata, il Campo pu~f2 cambiare!~0aPu~f2 cambiare perfino il mondo intorno a te: te ne accorgi da un messaggio quando entri nel luogo.
fill 94 292 300 30 94 290
E 100 306 300 26 27 f8f8f8 l 26|Il pavimento ~e8 elettrico!
at 512 384
fill 120 62 260 28 256 58
E 60 76 392 26 27 a8a690 c 26|Attenzione ai pericoli!
fill 28 104 456 246 256 58
E 35 118 446 224 27 a8a690,d83838 l 30|In alcuni luoghi ci sono dei pericoli: se li tocchi, subisci ^danni. Qui, per esempio, ci sono pannelli elettrificati che ti feriscono se li lasci accesi.~0aI pannelli si possono disattivare! Per farlo, basta cambiare il Campo di questa stanza... Come? Forse qui vicino c'~e8 qualche informazione su questo Campo...
= tutorial_zygarde m4mz1v
at 0 0
fill 28 84 272 84 256 62
fill 28 188 302 78 256 62
fill 330 210 8 26 256 62
E 32 96 272 64 27 a8a690 l 26|Zygarde si ~e8 risvegliato in una nuova forma che solo tu puoi usare!
E 32 200 286 64 27 a8a690 l 26|L'Opportunit~e0 raccolta si ~e8 unita in qualcosa che pu~f2 cambiare il destino.
at 512 0
fill 64 74 400 84 256 62
fill 40 214 440 54 256 62
E 66 86 396 64 27 a8a690 l 26|Con gli Z-Splicer puoi trasformare qualsiasi tuo Pok~e9mon nella nuova forma Fenice di Zygarde.
E 40 228 432 54 27 a8a690 c 26|"La vera morte dell'Opportunit~e0 ~e8 rifiutarne l'invito."
at 1024 0
fill 8 16 218 214 256 62
fill 8 270 268 82 256 62
fill 288 270 200 82 256 62
E 12 28 214 86 27 a8a690 l 26|Statistiche e abilit~e0 di Zygarde dipendono dalle capacit~e0 di chi lo ospita.
E 12 142 214 80 27 a8a690 l 26|Ha un Nucleo in pi~f9 nella statistica base pi~f9 alta di chi lo ospita.
E 12 284 262 60 27 a8a690 l 26|Puoi aumentare una statistica inserendovi altri Nuclei di Zygarde.
E 292 284 196 60 27 a8a690 l 26|L'aumento per~f2 dipende dall'abilit~e0!
fill 240 54 93 26 238 67
E 243 67 90 26 27 f8f8f8 l 26 s=707070|PS
fill 240 86 93 26 238 99
E 243 99 90 26 27 f8f8f8 l 26 s=707070|Attacco
fill 240 118 93 26 238 131
E 243 131 90 26 27 f8f8f8 l 26 s=707070|Difesa
fill 240 151 93 26 238 164
E 243 164 90 26 27 f8f8f8 l 26 s=707070|Att. Sp.
fill 240 183 93 26 238 196
E 243 196 90 26 27 f8f8f8 l 26 s=707070|Dif. Sp.
fill 240 215 93 26 238 228
E 243 228 90 26 27 f8f8f8 l 26 s=707070|Velocit~e0
at 1536 0
fill 40 62 254 104 256 62
fill 40 180 434 78 256 62
fill 40 258 268 28 256 62
E 45 75 262 90 27 a8a690 l 26|I tipi di Zygarde possono essere qualsiasi combinazione tra quelli dei due ospiti, uno per ciascuno.
E 45 193 428 78 27 a8a690 l 26|Di base ha l'abilit~e0 Frangiaura, ma si pu~f2 cambiare. Ricorda: l'aumento totale delle sue statistiche dipende dall'abilit~e0!
at 0 384
fill 48 82 240 52 256 62
fill 48 160 230 130 256 62
E 53 94 250 52 27 a0a0b0 l 26|Zygarde si ~e8 piegato alla tua volont~e0.
E 53 172 250 130 27 a0a0b0 l 26|Divora Maria.~0a~0aDivora M2.~0a~0aDivora l'eccesso.
at 512 384
fill 64 70 400 84 256 62
fill 80 204 360 52 256 62
E 66 82 396 64 27 a0a0b0 l 26|Con gli Z-Splicer puoi trasformare qualsiasi tuo Pok~e9mon nella nuova forma Segugio Infernale di Zygarde.
E 40 216 432 54 27 a0a0b0 c 26|"Lasciati divorare.~0aLa tua Opportunit~e0 diventer~e0 la loro."
at 1024 384
fill 8 16 218 214 256 62
fill 8 270 268 82 256 62
fill 288 270 200 82 256 62
E 12 28 214 86 27 a0a0b0 l 26|Statistiche e abilit~e0 di Zygarde dipendono dalle capacit~e0 di chi lo ospita.
E 12 142 214 80 27 a0a0b0 l 26|Ha un Nucleo in pi~f9 nella statistica base pi~f9 alta di chi lo ospita.
E 12 284 262 60 27 a0a0b0 l 26|Puoi aumentare una statistica inserendovi altri Nuclei di Zygarde.
E 292 284 196 60 27 a0a0b0 l 26|L'aumento per~f2 dipende dall'abilit~e0!
fill 240 51 93 26 238 64
E 243 64 90 26 27 f8f8f8 l 26 s=707070|PS
fill 240 83 93 26 238 96
E 243 96 90 26 27 f8f8f8 l 26 s=707070|Attacco
fill 240 115 93 26 238 128
E 243 128 90 26 27 f8f8f8 l 26 s=707070|Difesa
fill 240 148 93 26 238 161
E 243 161 90 26 27 f8f8f8 l 26 s=707070|Att. Sp.
fill 240 180 93 26 238 193
E 243 193 90 26 27 f8f8f8 l 26 s=707070|Dif. Sp.
fill 240 212 93 26 238 225
E 243 225 90 26 27 f8f8f8 l 26 s=707070|Velocit~e0
at 1536 384
fill 40 62 254 104 256 62
fill 40 180 434 78 256 62
fill 40 258 268 28 256 62
E 45 75 262 90 27 a0a0b0 l 26|I tipi di Zygarde possono essere qualsiasi combinazione tra quelli dei due ospiti, uno per ciascuno.
E 45 193 428 78 27 a0a0b0 l 26|Di base ha l'abilit~e0 Frangiaura, ma si pu~f2 cambiare. Ricorda: l'aumento totale delle sue statistiche dipende dall'abilit~e0!
= nymvitfight 1xqklp0
fill 71 332 41 20
E 72 342 60 20 27 d1d5dc l 20|PAUSA
= nymvitfight_1 1hu3d49
fill 22 288 48 20
E 22 298 60 20 27 d1d5dc l 20|Attacco
fill 103 288 41 20
E 104 298 60 20 27 d1d5dc l 20|PAUSA
fill 22 310 50 20
E 22 320 60 20 27 d1d5dc l 20|Difesa
fill 22 332 63 20
E 22 342 62 20 27 d1d5dc l 20|Finale
= nymvitfight_2 1f3a8lt
fill 22 288 105 20
E 22 298 146 20 27 d1d5dc l 20|Distruggi-Unown
fill 22 310 113 20
E 22 320 146 20 27 d1d5dc l 20|Fiamme Infernali
fill 22 332 119 20
E 22 342 146 20 27 d1d5dc l 20|Spaccadominio
fill 22 354 105 20
E 22 364 146 20 27 d1d5dc l 20|Allievo Modello
fill 193 288 62 20
E 194 298 62 20 27 d8b8f0 l 20|Finale
TEXT
end
# <<< retrodex-rejuv

# >>> retrodex-gsvitro
# Pokemon GS Vitro (Essentials BES-T for RPG Maker XP on a Ruby 1.8 mkxp-z,
# scripts in Data/Scripts.rxdata). Phone buttons like the other games: X/START
# open the menu (was B), B runs when held (was Z / Shift), Y is the battle
# turbo (was Alt), SELECT and L use the registered items (were F5 and F4), L
# held skips texts and R opens the text log as before. The controls page, the
# title, the letter grid, the Bag marks and the texts that name PC keys show
# the phone buttons. Options for the PC keyboard and window are hidden. Game files
# untouched.
module RetrodexGSVitro
	ROWS = {
		'it' => [
			[:dpad, 'Muoviti e scorri gli elenchi'],
			['A', 'Interagisci e conferma (anche i testi)'],
			['B', 'Indietro. Tienilo premuto per correre'],
			['X', 'Apri il menu (anche START)'],
			['Y', 'Turbo nelle lotte'],
			['L', "Tieni premuto: salta i testi. Mappa: 2\u00ba oggetto"],
			['R', 'Registro dei testi. In lotta: Poke Ball rapida'],
			['SELECT', 'Oggetto registrato. Nella Borsa: ordina'],
		],
		'en' => [
			[:dpad, 'Move and scroll through lists'],
			['A', 'Interact and confirm (typed text too)'],
			['B', 'Back. Hold it to run'],
			['X', 'Open the menu (START too)'],
			['Y', 'Turbo in battles'],
			['L', 'Hold: skip texts. Map: 2nd registered item'],
			['R', 'Text log. In battle: quick Poke Ball'],
			['SELECT', 'Registered item. In the Bag: sort'],
		],
		'es' => [
			[:dpad, "Mu\u00e9vete y recorre las listas"],
			['A', "Interact\u00faa y confirma (textos tambi\u00e9n)"],
			['B', "Atr\u00e1s. Mantenlo pulsado para correr"],
			['X', "Abre el men\u00fa (tambi\u00e9n START)"],
			['Y', 'Turbo en los combates'],
			['L', "Mant\u00e9n: salta textos. Mapa: 2.\u00ba objeto"],
			['R', "Registro de textos. En combate: Pok\u00e9 Ball r\u00e1pida"],
			['SELECT', 'Objeto registrado. En la Mochila: ordenar'],
		],
		'fr' => [
			[:dpad, "D\u00e9place-toi et parcours les listes"],
			['A', 'Interagis et confirme (textes aussi)'],
			['B', 'Retour. Maintiens-le pour courir'],
			['X', 'Ouvre le menu (START aussi)'],
			['Y', 'Turbo en combat'],
			['L', 'Maintiens : passe les textes. Carte : 2e objet'],
			['R', "Journal des textes. En combat : Pok\u00e9 Ball rapide"],
			['SELECT', "Objet enregistr\u00e9. Dans le Sac : trier"],
		],
	}
	ITEM_BUTTONS = %w[SELECT L].freeze

	# Texts of the game in its own language ($PokemonSystem.language:
	# 0 Spanish, 1 English, 2 French, 5 Portuguese; the others use Spanish).
	SAY = {
		choose: ["Escoge un bot\u00f3n.", 'Choose a button.', 'Choisis un bouton.', nil, nil, "Escolha um bot\u00e3o."],
		empty_slot: [
			"Un Objeto Clave de la Mochila puede ser registrado a este bot\u00f3n para su uso r\u00e1pido.",
			'A Key Item from the Bag can be registered to this button for quick use.',
			"Un Objet Rare du Sac peut \u00eatre enregistr\u00e9 sur ce bouton pour l'utiliser rapidement.",
			nil, nil,
			"Um Item Chave da Mochila pode ser registrado neste bot\u00e3o para uso r\u00e1pido.",
		],
	}

	# Dialogue texts that name PC keys (any language of the game): the Q key
	# skips texts (phone L), the evolution tip names X (Input::B, phone B).
	TEXTS = [
		[/pulses la tecla Q\b/, "pulses el bot\u00f3n {L}"],
		[/pulses la Q\b/, 'pulses el {L}'],
		[/press the Q key\b/, 'press the {L} button'],
		[/press Q\b/, 'press {L}'],
		[/sur la touche Q\b/, 'sur le bouton {L}'],
		[/sur Q\b/, 'sur {L}'],
		[/aperte a tecla Q\b/, "aperte o bot\u00e3o {L}"],
		[/aperte o Q\b/, 'aperte o {L}'],
		[/bot\u00f3n X(?= para detener)/, "bot\u00f3n {B}"],
		[/bouton X(?= pour interrompre)/, 'bouton {B}'],
		[/bot\u00e3o X(?= para interromper)/, "bot\u00e3o {B}"],
	]

	# "PRESS ENTER" (10 px tall, centred by the title screen) and the black
	# strip of the intro (512 px wide): drawn again, a little taller.
	TITLE_PICTURE = %r{(\A|[/\\])Graphics[/\\]Titles[/\\]pokestart(_fr)?(\.png)?\z}i
	STRIP_PICTURE = %r{(\A|[/\\])Graphics[/\\]Titles[/\\]start(_fr)?(\.png)?\z}i
	NAMING_PICTURE = %r{(\A|[/\\])Graphics[/\\]Pictures[/\\]Naming[/\\]namingControls(_en)?(\.png)?\z}i
	BAG_MARK0 = %r{(\A|[/\\])Graphics[/\\]Pictures[/\\]Bag[/\\]bagReg0?(\.png)?\z}i
	BAG_MARK1 = %r{(\A|[/\\])Graphics[/\\]Pictures[/\\]Bag[/\\]bagReg1(\.png)?\z}i
	# Letter grid: the labels over the tabs and the DELETE and END buttons
	# named keyboard keys (F5, X, Z): they become the phone buttons.
	NAMING_LABELS = [[28, 4, 196, 14, 'SELECT'], [294, 4, 80, 14, 'B'], [376, 4, 80, 14, 'X']]

	SCENE_MAP = [
		# Pause menu on X/START (Input::A) instead of B.
		["    if Input.trigger?(Input::B)\n      unless pbMapInterpreterRunning? or $game_system.menu_disabled or $game_player.moving?\n        $game_temp.menu_calling = true",
		 "    if Input.trigger?(Input::A)\n      unless pbMapInterpreterRunning? or $game_system.menu_disabled or $game_player.moving?\n        $game_temp.menu_calling = true"],
		# Input::A switched running on and off (run style 1): B runs now.
		["    if Input.trigger?(Input::A)\n      if !pbMapInterpreterRunning? && $PokemonGlobal && $PokemonSystem && $PokemonSystem.runstyle==1",
		 "    if false\n      if !pbMapInterpreterRunning? && $PokemonGlobal && $PokemonSystem && $PokemonSystem.runstyle==1"],
	]
	WALK_RUN = [
		["input=($PokemonSystem.runstyle==1) ? ($PokemonGlobal && $PokemonGlobal.runtoggle) : Input.press?(Input::A)",
		 "input=Input.press?(Input::B)"],
	]
	MIXED_RUN = [
		["input = ($PokemonGlobal && $PokemonGlobal.runtoggle) || Input.press?(Input::A)",
		 "input = Input.press?(Input::B)"],
		["      if Input.press?(Input::A)\n        @besmix_aframes += 1",
		 "      if false\n        @besmix_aframes += 1"],
	]
	# Registered items: two buttons on the phone (SELECT and L).
	CONTROLS = [
		['ITEMKEYS      = [Input::F5,Input::F4,Input::F3]', 'ITEMKEYS      = [Input::F5,Input::F4]'],
		['ITEMKEYSNAMES = [_INTL("F5"),_INTL("F4"),_INTL("F3")]', 'ITEMKEYSNAMES = RetrodexGSVitro::ITEM_BUTTONS.map { |b| RetrodexControls.label(b) }'],
	]
	HOTKEYS = [
		# "Keyboard shortcuts" option (named F1): no keyboard on the phone.
		["  \"name\"        => _INTL(\"Atajos del Teclado\"),\n  \"order\"       => 90,",
		 "  \"name\"        => _INTL(\"Atajos del Teclado\"),\n  \"order\"       => 90,\n  \"condition\"   => proc { next false },"],
	]
	OPTIONS = [
		# Run style: B is held to run on the phone.
		["  \"parameters\"  => [_INTL(\"Mantener\"), _INTL(\"Alternar\"), _INTL(\"Mixto\")],",
		 "  \"parameters\"  => [_INTL(\"Mantener\"), _INTL(\"Alternar\"), _INTL(\"Mixto\")],\n  \"condition\"   => proc { next false },"],
		# PC keyboard or letter grid: always the grid.
		['  "condition"   => proc { next !$joiplay && !$kirin},', '  "condition"   => proc { next false },'],
		# Size of the PC window: the phone screen is fixed.
		['  "condition"   => proc { next $MKXP },', '  "condition"   => proc { next false },'],
	]
	TEXT_ENTRY = [
		['  if $PokemonSystem.keyboardEntry == 0 #USEKEYBOARDTEXTENTRY', '  if RetrodexControls.keyboard? && $PokemonSystem.keyboardEntry == 0'],
	]
	CONTROLS_PAGE = [
		['  PAGES = 2', '  PAGES = 1'],
		["  def drawPage(id=0)\n    @overlay.clear", "  def drawPage(id=0)\n    @overlay.clear\n    return RetrodexGSVitro.draw_controls(@overlay)"],
	]
	# The page says A closes it too; the game only knows B. On its own, so that
	# a script that differs here still gets the page.
	CONTROLS_CLOSE = [
		["      if Input.trigger?(Input::B)\n        break\n", "      if Input.trigger?(Input::B) || Input.trigger?(Input::C)\n        break\n"],
	]
	BAG = [
		['_INTL("Escoge una tecla.",itemname)', 'RetrodexGSVitro.say(:choose)'],
		# Sorting keys under the pockets: Z (auto) is phone X, A is SELECT.
		['_INTL("[Z] Organizar Auto")', '_INTL("[Z] Organizar Auto").sub("[Z]", RetrodexControls.keys("[{X}]"))'],
		['_INTL("[A] Organizar")', '_INTL("[A] Organizar").sub("[A]", RetrodexControls.keys("[{SELECT}]"))'],
	]
	FIELD = [
		["def pbUseKeyItem(itemKeyNumber)\n",
		 "def pbUseKeyItem(itemKeyNumber)\n  return Kernel.pbMessage(RetrodexGSVitro.say(:empty_slot)) if $PokemonBag.registeredItem[itemKeyNumber]==nil\n"],
	]

	# Unown pad: a letter is deleted with Backspace or Delete, which no phone
	# button sends; L too.
	UNOWN = [["      elsif Input.repeatex?(8) || Input.repeatex?(0x2E)\n        backspace\n",
		"      elsif Input.repeatex?(8) || Input.repeatex?(0x2E) || Input.trigger?(Input::L)\n        backspace\n"]]

	def self.game?
		RetrodexControls.game_title =~ /\APok[e\u00e9]mon GS Vitro\z/i ? true : false
	end

	def self.say(key)
		lang = ($PokemonSystem.language rescue 0).to_i
		SAY[key][lang] || SAY[key][0]
	end

	# What the game asks for -> phone button: F5 (first registered item, skip
	# scene, letter grid mode) on SELECT, F4 (second item) on L, Alt (turbo)
	# on Y. The game aliases Input's methods to its own (symbols are keyboard
	# keys), so buttons go straight to the engine's methods, taken here.
	RAW = %i[trigger? press? repeat?].map { |m| [m, Input.method(m)] }.to_h

	def self.phone_button(b)
		if b == :F5 || (defined?(Input::F5) && b == Input::F5)
			Input::X
		elsif b == :F4 || (defined?(Input::F4) && b == Input::F4)
			Input::L
		elsif defined?(Input::ALT) && b == Input::ALT
			Input::Z
		end
	end

	module Buttons
		%i[trigger? press? repeat?].each do |m|
			define_method(m) do |b, *rest|
				alt = RetrodexGSVitro.phone_button(b)
				own = b.is_a?(Symbol) ? super(b, *rest) : RetrodexGSVitro::RAW[m].call(b, *rest)
				own || (alt ? RetrodexGSVitro::RAW[m].call(alt) : false)
			end
		end
	end

	# Texts naming PC keys. A source patch at the top of pbMessageDisplay, not
	# a prepend: the game's French Patch aliases Kernel.pbMessageDisplay, and an
	# alias taken over a prepended module calls itself forever.
	def self.fix_text(message)
		return message unless message.is_a?(String)
		TEXTS.each { |re, to| message = message.gsub(re, RetrodexControls.keys(to)) if message =~ re }
		message
	rescue StandardError
		message
	end

	MESSAGES = [
		["def Kernel.pbMessageDisplay(msgwindow,message,letterbyletter=true,commandProc=nil)\n",
		 "def Kernel.pbMessageDisplay(msgwindow,message,letterbyletter=true,commandProc=nil)\n  message = RetrodexGSVitro.fix_text(message)\n"],
	]

	def self.draw_controls(b)
		RetrodexControls.draw_page(b, RetrodexControls.pick(ROWS), :back)
	end

	# "PRESS ENTER": the same strip, with the phone button.
	def self.draw_title(b, strip = false)
		b.clear
		b.fill_rect(0, 0, b.width, b.height, Color.new(0, 0, 0)) if strip
		b.font.bold = true rescue nil
		b.font.size = [b.height, 12].max
		text = RetrodexControls.press
		y = RetrodexControls.ink_offset(b, b.height)
		[[-1, 0], [1, 0], [0, -1], [0, 1], [1, 1]].each do |dx, dy|
			b.font.color = Color.new(40, 40, 48)
			b.draw_text(dx, y + dy, b.width, b.height, text, 1)
		end
		b.font.color = Color.new(248, 248, 248)
		b.draw_text(0, y, b.width, b.height, text, 1)
	end

	def self.draw_naming(b)
		return unless b.width == 480 && b.height == 206
		NAMING_LABELS.each do |x, y, w, h, label|
			b.fill_rect(x, y, w, h, b.get_pixel(x + 1, y + 1))
			b.font.bold = true rescue nil
			b.font.size = 14
			b.font.color = Color.new(248, 248, 240)
			b.draw_text(x, y + RetrodexControls.ink_offset(b, h), w, h, RetrodexControls.label(label), 1)
		end
	end

	# Bag mark of a registered item: a dot and "F5"/"F4" -> the phone button.
	def self.draw_mark(b, label)
		return unless b.width == 44 && b.height == 24
		x = 18
		fill = b.get_pixel(x - 1, 4)
		ink = b.get_pixel(1, 12)
		b.fill_rect(x, 3, b.width - x - 3, b.height - 6, fill)
		b.font.bold = true rescue nil
		b.font.size = label.length > 1 ? 11 : 16
		b.font.color = Color.new(248, 248, 248)
		b.draw_text(x, 3 + RetrodexControls.ink_offset(b, b.height - 6), b.width - x - 3, b.height - 6, label, 1)
	rescue Exception
	end

	def self.run
		return unless game?
		Input.singleton_class.prepend(Buttons)
		RetrodexSource.patch_script('Messages', 'GS Vitro: phone buttons in texts', MESSAGES)
		RetrodexSource.patch_script('Scene_Map', 'GS Vitro: X/START menu', SCENE_MAP)
		RetrodexSource.patch_script('Walk_Run', 'GS Vitro: hold B to run', WALK_RUN)
		RetrodexSource.patch_script('Mixed runtoogle', 'GS Vitro: hold B to run (mixed style)', MIXED_RUN)
		RetrodexSource.patch_script('PSystem_Controls', 'GS Vitro: registered items on SELECT and L', CONTROLS)
		RetrodexSource.patch_script('Atajos Teclado', 'GS Vitro: no keyboard shortcuts option', HOTKEYS)
		RetrodexSource.patch_script('PScreen_Options', 'GS Vitro: no PC keyboard options', OPTIONS)
		RetrodexSource.patch_script('TextEntry', 'GS Vitro: names with the letter grid', TEXT_ENTRY)
		RetrodexSource.patch_script('PScreen_Controls', 'GS Vitro: phone controls page', CONTROLS_PAGE)
		RetrodexSource.patch_script('PScreen_Controls', 'GS Vitro: A closes the controls page', CONTROLS_CLOSE)
		RetrodexSource.patch_script('PScreen_Bag', 'GS Vitro: register to a button', BAG)
		RetrodexSource.patch_script('PField_Field', 'GS Vitro: registered item button text', FIELD)
		RetrodexSource.patch_script('UnownMode', 'GS Vitro: L deletes a letter of the Unown pad', UNOWN)
		RetrodexControls.replace_picture(TITLE_PICTURE, 174, 18) { |b| draw_title(b) }
		RetrodexControls.replace_picture(STRIP_PICTURE, 512, 18) { |b| draw_title(b, true) }
		RetrodexControls.modify_picture(NAMING_PICTURE) { |b| draw_naming(b) }
		RetrodexControls.modify_picture(BAG_MARK0) { |b| draw_mark(b, RetrodexControls.keyboard? ? RetrodexControls.label('SELECT') : 'SEL') }
		RetrodexControls.modify_picture(BAG_MARK1) { |b| draw_mark(b, RetrodexControls.label('L')) }
		RetrodexSource.log('GS Vitro: phone buttons ready, Y = turbo')
	rescue Exception => e
		RetrodexSource.log("GS Vitro controls not set: #{e.class}: #{e.message}")
	end
end
# <<< retrodex-gsvitro

# >>> retrodex-tgom
# Pokemon This Gym of Mine 4.2.3 (Essentials 18 for RPG Maker XP, Ruby 1.8,
# Data/Scripts.rxdata). Phone buttons like the other games: X/START open the
# menu (was B), B runs when held (was Z / Shift), SELECT opens the Ready menu
# of registered items (was F5) and changes the letters when typing a name, L
# and R scroll lists by pages. The keyboard table of Essentials (PSystem_
# Controls) gets the keys the phone sends; the controls page, the title and
# the letter grid show the phone buttons; PC-only options are hidden.
module RetrodexTGOM
	ROWS = {
		'it' => [
			[:dpad, 'Muoviti e scorri gli elenchi'],
			['A', 'Interagisci e conferma (anche i testi)'],
			['B', 'Indietro. Tienilo premuto per correre'],
			['X', 'Apri il menu (anche START)'],
			['L', 'Pagina precedente negli elenchi'],
			['R', 'Pagina successiva negli elenchi'],
			['SELECT', 'Oggetti registrati. Nei nomi: cambia lettere'],
		],
		'en' => [
			[:dpad, 'Move and scroll through lists'],
			['A', 'Interact and confirm (typed text too)'],
			['B', 'Back. Hold it to run'],
			['X', 'Open the menu (START too)'],
			['L', 'Previous page of lists'],
			['R', 'Next page of lists'],
			['SELECT', 'Registered items. In names: change letters'],
		],
		'es' => [
			[:dpad, "Mu\u00e9vete y recorre las listas"],
			['A', "Interact\u00faa y confirma (textos tambi\u00e9n)"],
			['B', "Atr\u00e1s. Mantenlo pulsado para correr"],
			['X', "Abre el men\u00fa (tambi\u00e9n START)"],
			['L', "P\u00e1gina anterior de las listas"],
			['R', "P\u00e1gina siguiente de las listas"],
			['SELECT', 'Objetos registrados. En nombres: cambia letras'],
		],
		'fr' => [
			[:dpad, "D\u00e9place-toi et parcours les listes"],
			['A', 'Interagis et confirme (textes aussi)'],
			['B', 'Retour. Maintiens-le pour courir'],
			['X', 'Ouvre le menu (START aussi)'],
			['L', "Page pr\u00e9c\u00e9dente des listes"],
			['R', 'Page suivante des listes'],
			['SELECT', "Objets enregistr\u00e9s. Noms : change les lettres"],
		],
	}
	EMPTY_READY = {
		'it' => "Un oggetto della Borsa pu\u00f2 essere registrato per usarlo subito con {SELECT}.",
		'en' => 'An item in the Bag can be registered to {SELECT} for instant use.',
		'es' => "Un objeto de la Mochila puede registrarse en {SELECT} para usarlo al instante.",
		'fr' => "Un objet du Sac peut \u00eatre enregistr\u00e9 sur {SELECT} pour l'utiliser tout de suite.",
	}
	HELP_PICTURE = %r{(\A|[/\\])Graphics[/\\]Pictures[/\\]helpbg(\.png)?\z}i
	STRIP_PICTURE = %r{(\A|[/\\])Graphics[/\\]Titles[/\\]start(\.png)?\z}i
	NAMING_PICTURE = %r{(\A|[/\\])Graphics[/\\]Pictures[/\\]Naming[/\\]overlay_controls(\.png)?\z}i

	# Keys the phone sends (gamepad): A = C, B = X, X and START = Z, Y = D,
	# L = Q, R = W, SELECT = A. Essentials' table read Z, W, Y and Shift as
	# Input::A, the A key as Input::L and F, F5 and Tab as Input::F5.
	KEYS = [
		['when Input::A;         return [0x5A,0x57,0x59,0x10] # Z, W, Y, Shift', 'when Input::A;         return [0x5A]'],
		['when Input::L;         return [0x41,0x51,0x21]      # A, Q, Page Up', 'when Input::L;         return [0x51]'],
		['when Input::R;         return [0x53,0x22]           # S, Page Down', 'when Input::R;         return [0x57]'],
		['when Input::F5;        return [0x46,0x74,0x09]      # F, F5, Tab', 'when Input::F5;        return [0x41]'],
	]
	SCENE_MAP = [
		# Pause menu on X/START (Input::A) instead of B; Input::A switched
		# running on and off (run style 1): B is held to run now.
		["      elsif Input.trigger?(Input::B)\n        unless $game_system.menu_disabled or $game_player.moving?\n          $game_temp.menu_calling = true",
		 "      elsif Input.trigger?(Input::A)\n        unless $game_system.menu_disabled or $game_player.moving?\n          $game_temp.menu_calling = true"],
		["      elsif Input.trigger?(Input::A)\n        if $PokemonSystem.runstyle==1",
		 "      elsif false\n        if $PokemonSystem.runstyle==1"],
	]
	RUN = [
		['input = ($PokemonSystem.runstyle==1) ? $PokemonGlobal.runtoggle : Input.press?(Input::A)', 'input = Input.press?(Input::B)'],
	]
	OPTIONS = [
		# Running key (B is held on the phone), keyboard text entry, window
		# size and border of the PC window.
		["       EnumOption.new(_INTL(\"Running Key\"),", "       RetrodexTGOM::Hidden.new(_INTL(\"Running Key\"),"],
		["       EnumOption.new(_INTL(\"Text Entry\"),", "       RetrodexTGOM::Hidden.new(_INTL(\"Text Entry\"),"],
		["       EnumOption.new(_INTL(\"Screen Size\"),", "       RetrodexTGOM::Hidden.new(_INTL(\"Screen Size\"),"],
		["       EnumOption.new(_INTL(\"Screen Border\"),", "       RetrodexTGOM::Hidden.new(_INTL(\"Screen Border\"),"],
		["    @PokemonOptions = pbAddOnOptions(@PokemonOptions)\n",
		 "    @PokemonOptions = pbAddOnOptions(@PokemonOptions)\n    @PokemonOptions = @PokemonOptions.reject { |o| o.nil? }\n"],
	]
	TEXT_ENTRY = [
		['  if ($PokemonSystem.textinput==1 rescue false)   # Keyboard', '  if RetrodexControls.keyboard? && ($PokemonSystem.textinput==1 rescue false)   # Keyboard'],
	]
	READY = [
		['pbMessage(_INTL("An item in the Bag can be registered to this key for instant use."))',
		 'pbMessage(RetrodexControls.pick(RetrodexTGOM::EMPTY_READY))'],
	]
	PAUSE_MENU = [
		# X/START close the pause menu they opened, like B.
		["      pbUpdateSceneMap\n      if Input.trigger?(Input::B)\n        pbPlayCloseMenuSE",
		 "      pbUpdateSceneMap\n      if Input.trigger?(Input::B) || Input.trigger?(Input::A)\n        pbPlayCloseMenuSE"],
	]
	CONTROLS = <<~'RUBY'
		# Retrodex: one page with the phone buttons (Graphics/Pictures/helpbg,
		# drawn by Retrodex) instead of the keyboard keys.
		class ButtonEventScene < EventScene
			def initialize(viewport = nil)
				super
				Graphics.freeze
				addImage(0, 0, "Graphics/Pictures/helpbg")
				Graphics.transition(20)
				onCTrigger.set(method(:pbOnScreen1))
			end

			def pbOnScreen1(scene, *args, **more)
				Graphics.freeze
				scene.dispose
				Graphics.transition(20)
			end
		end
	RUBY

	# An option the phone does not use: Hidden.new returns nil, and the list
	# of options drops it.
	module Hidden
		def self.new(*args, &block)
			nil
		end
	end

	def self.game?
		RetrodexControls.game_title =~ /\APok[e\u00e9]mon This Gym of Mine\z/i ? true : false
	end

	# The title's "PRESS ENTER" strip: a black band 512x10 at y 322.
	def self.draw_strip(b)
		b.fill_rect(0, 0, b.width, b.height, Color.new(0, 0, 0))
		b.font.bold = true rescue nil
		b.font.size = 12
		b.font.color = Color.new(248, 248, 248)
		b.draw_text(0, RetrodexControls.ink_offset(b, b.height), b.width, b.height, RetrodexControls.press, 1)
	end

	# [x, y, w, h, bar colour, label] over "F KEY", "X KEY" and "Z KEY" of the
	# 480x206 letter grid picture.
	NAMING_LABELS = [
		[92, 5, 68, 12, [80, 176, 200], 'SELECT'],
		[300, 5, 68, 12, [208, 136, 192], 'B'],
		[380, 5, 72, 12, [184, 144, 224], 'X'],
	]

	def self.draw_naming(b)
		return unless b.width == 480 && b.height == 206
		NAMING_LABELS.each do |x, y, w, h, bar, label|
			b.fill_rect(x, y, w, h, Color.new(*bar))
			b.font.bold = true rescue nil
			b.font.size = 14
			b.font.color = Color.new(248, 240, 208)
			b.draw_text(x, y + RetrodexControls.ink_offset(b, h), w, h, RetrodexControls.label(label), 1)
		end
	end

	def self.run
		return unless game?
		RetrodexSource.patch_script('PSystem_Controls', 'This Gym of Mine: keys of the phone buttons', KEYS)
		RetrodexSource.patch_script('Scene_Map', 'This Gym of Mine: X/START menu', SCENE_MAP)
		RetrodexSource.patch_script('Game_Player_Visuals', 'This Gym of Mine: hold B to run', RUN)
		RetrodexSource.patch_script('PScreen_Options', 'This Gym of Mine: no PC options', OPTIONS)
		RetrodexSource.patch_script('TextEntry', 'This Gym of Mine: names with the letter grid', TEXT_ENTRY)
		RetrodexSource.patch_script('PScreen_ReadyMenu', 'This Gym of Mine: Ready menu on SELECT', READY)
		RetrodexSource.patch_script('PScreen_PauseMenu', 'This Gym of Mine: X/START close the menu', PAUSE_MENU)
		if RetrodexSource.patch_script('Scene_Controls', 'This Gym of Mine: phone controls page', replace: CONTROLS)
			RetrodexControls.replace_picture(HELP_PICTURE, 512, 384) do |b|
				RetrodexControls.draw_page(b, RetrodexControls.pick(ROWS), :continue)
			end
		end
		RetrodexControls.replace_picture(STRIP_PICTURE, 512, 10) { |b| draw_strip(b) }
		RetrodexControls.modify_picture(NAMING_PICTURE) { |b| draw_naming(b) }
		RetrodexSource.log('This Gym of Mine: phone buttons ready')
	rescue Exception => e
		RetrodexSource.log("This Gym of Mine controls not set: #{e.class}: #{e.message}")
	end
end
# Pokemon This Gym of Mine RankUp (Essentials 20.1 on mkxp-z, Data/Scripts.rxdata
# and Data/PluginScripts.rxdata). Essentials 20 already opens the menu with X
# (ACTION), runs with B held (BACK) and has the Ready menu on Y (SPECIAL);
# L/SELECT and R move a page up and down in lists (were S and A, not on the
# phone). One controls page, PRESS A on the title, phone buttons on the letter
# grid and on the skip button of animations; PC-only options hidden.
module RetrodexTGOMRankUp
	ROWS = {
		'it' => [
			[:dpad, 'Muoviti e scorri gli elenchi'],
			['A', 'Interagisci e conferma (anche i testi)'],
			['B', 'Indietro. Tienilo premuto per correre'],
			['X', 'Menu (anche START). Salta le animazioni'],
			['Y', 'Menu rapido degli oggetti registrati'],
			['L', 'Pagina precedente negli elenchi (anche {SELECT})'],
			['R', 'Pagina successiva negli elenchi'],
		],
		'en' => [
			[:dpad, 'Move and scroll through lists'],
			['A', 'Interact and confirm (typed text too)'],
			['B', 'Back. Hold it to run'],
			['X', 'Menu (START too). Skip animations'],
			['Y', 'Ready menu of registered items'],
			['L', 'Previous page of lists ({SELECT} too)'],
			['R', 'Next page of lists'],
		],
		'es' => [
			[:dpad, "Mu\u00e9vete y recorre las listas"],
			['A', "Interact\u00faa y confirma (textos tambi\u00e9n)"],
			['B', "Atr\u00e1s. Mantenlo pulsado para correr"],
			['X', "Men\u00fa (tambi\u00e9n START). Salta animaciones"],
			['Y', "Men\u00fa r\u00e1pido de objetos registrados"],
			['L', "P\u00e1gina anterior de las listas (tambi\u00e9n {SELECT})"],
			['R', "P\u00e1gina siguiente de las listas"],
		],
		'fr' => [
			[:dpad, "D\u00e9place-toi et parcours les listes"],
			['A', 'Interagis et confirme (textes aussi)'],
			['B', 'Retour. Maintiens-le pour courir'],
			['X', "Menu (START aussi). Passe les animations"],
			['Y', "Menu rapide des objets enregistr\u00e9s"],
			['L', "Page pr\u00e9c\u00e9dente des listes ({SELECT} aussi)"],
			['R', 'Page suivante des listes'],
		],
	}
	EMPTY_READY = {
		'it' => "Un oggetto della Borsa pu\u00f2 essere registrato per usarlo subito con {Y}.",
		'en' => 'An item in the Bag can be registered to {Y} for instant use.',
		'es' => "Un objeto de la Mochila puede registrarse en {Y} para usarlo al instante.",
		'fr' => "Un objet du Sac peut \u00eatre enregistr\u00e9 sur {Y} pour l'utiliser tout de suite.",
	}
	HELP_PICTURE = %r{(\A|[/\\])Controls help[/\\]help_bg(\.png)?\z}i
	STRIP_PICTURE = RetrodexTGOM::STRIP_PICTURE
	NAMING_PICTURE = RetrodexTGOM::NAMING_PICTURE
	SKIP_PICTURE = %r{(\A|[/\\])Essentials Deluxe[/\\]Animations[/\\]skip_button(\.png)?\z}i
	NAMING_LABELS = [
		[92, 5, 68, 12, [80, 176, 200], 'Y'],
		[300, 5, 68, 12, [208, 136, 192], 'B'],
		[380, 5, 72, 12, [184, 144, 224], 'X'],
	]

	OPTIONS = [
		["  \"name\"        => _INTL(\"Text Entry\"),\n", "  \"name\"        => _INTL(\"Text Entry\"),\n  \"condition\"   => proc { next false },\n"],
		["  \"name\"        => _INTL(\"Screen Size\"),\n", "  \"name\"        => _INTL(\"Screen Size\"),\n  \"condition\"   => proc { next false },\n"],
	]
	TEXT_ENTRY = [
		['  if ($PokemonSystem.textinput == 1 rescue false)   # Keyboard', '  if RetrodexControls.keyboard? && ($PokemonSystem.textinput == 1 rescue false)   # Keyboard'],
	]
	READY = [
		['pbMessage(_INTL("An item in the Bag can be registered to this key for instant use."))',
		 'pbMessage(RetrodexControls.pick(RetrodexTGOMRankUp::EMPTY_READY))'],
	]
	CONTROLS = <<~'RUBY'
		# Retrodex: the four PC pages become one page with the phone buttons
		# (Graphics/Pictures/Controls help/help_bg, drawn by Retrodex).
		class ButtonEventScene < EventScene
			def initialize(viewport = nil)
				super
				Graphics.freeze
				addImage(0, 0, "Graphics/Pictures/Controls help/help_bg")
				Graphics.transition(20)
				onCTrigger.set(method(:pbOnScreenEnd))
			end

			def pbOnScreenEnd(scene, *args, **more)
				# as the game's own last page: its "fadetoblack" needs the black viewport
				$game_temp.background_bitmap = Graphics.snap_to_bitmap
				Graphics.freeze
				@viewport.color = Color.new(0, 0, 0, 255)
				Graphics.transition(8, "fadetoblack")
				$game_temp.background_bitmap.dispose
				scene.dispose
			end
		end
	RUBY

	# Input::X (JUMPUP) answers to L too, Input::Y (JUMPDOWN, the S key) to R.
	module Buttons
		%i[trigger? press? repeat? release?].each do |m|
			define_method(m) do |b, *rest|
				return super(b, *rest) || super(Input::L, *rest) if b == Input::X
				return super(Input::R, *rest) if b == Input::Y
				super(b, *rest)
			end
		end
	end

	def self.game?
		RetrodexControls.game_title =~ /\APok[e\u00e9]mon This Gym of Mine v20/i ? true : false
	end

	def self.draw_naming(b)
		return unless b.width == 480 && b.height == 206
		NAMING_LABELS.each do |x, y, w, h, bar, label|
			b.fill_rect(x, y, w, h, Color.new(*bar))
			b.font.bold = true rescue nil
			b.font.size = 14
			b.font.color = Color.new(248, 240, 208)
			b.draw_text(x, y + RetrodexControls.ink_offset(b, h), w, h, RetrodexControls.label(label), 1)
		end
	end

	# "ACTION" on the grey key of the 150x38 skip button: phone X.
	def self.draw_skip(b)
		return unless b.width == 150 && b.height == 38
		b.fill_rect(84, 15, 44, 14, Color.new(232, 232, 232))
		b.font.bold = true rescue nil
		b.font.size = 14
		b.font.color = Color.new(144, 144, 144)
		b.draw_text(84, 15 + RetrodexControls.ink_offset(b, 14), 44, 14, RetrodexControls.label('X'), 1)
	end

	def self.run
		return unless game?
		Input.singleton_class.prepend(Buttons)
		RetrodexSource.patch_script('UI_Options', 'This Gym of Mine RankUp: no PC options', OPTIONS)
		RetrodexSource.patch_script('UI_TextEntry', 'This Gym of Mine RankUp: names with the letter grid', TEXT_ENTRY)
		RetrodexSource.patch_script('UI_ReadyMenu', 'This Gym of Mine RankUp: Ready menu on Y', READY)
		if RetrodexSource.patch_script('UI_Controls', 'This Gym of Mine RankUp: phone controls page', replace: CONTROLS)
			RetrodexControls.replace_picture(HELP_PICTURE, 512, 384) do |b|
				RetrodexControls.draw_page(b, RetrodexControls.pick(ROWS), :continue)
			end
		end
		RetrodexControls.replace_picture(STRIP_PICTURE, 512, 10) { |b| RetrodexTGOM.draw_strip(b) }
		RetrodexControls.modify_picture(NAMING_PICTURE) { |b| draw_naming(b) }
		RetrodexControls.modify_picture(SKIP_PICTURE) { |b| draw_skip(b) }
		RetrodexSource.log('This Gym of Mine RankUp: phone buttons ready')
	rescue Exception => e
		RetrodexSource.log("This Gym of Mine RankUp controls not set: #{e.class}: #{e.message}")
	end
end
# <<< retrodex-tgom

# >>> retrodex-reunion (tested by modules/retrodex-engine/test/retrodex_games_test.rb)
# Pokemon Re:Union (Game.ini title "Projet Reunion", Essentials v21). Its
# keys are Essentials' own, so the phone buttons work as they are, except
# the page down of lists and Boxes (JUMPDOWN, key S): no phone button sends
# it, so phone R does it too outside battles (R opens the type chart in
# battle). The game has no controls page the player can reach (only the
# example intro of Essentials): a "Controls" entry in the title menu (Auto
# Multi Save plugin) shows ours. Not in the pause menu: Voltseon's menu
# draws a fixed portal picture for each of at most 8 entries.
module RetrodexReunion
	ROWS = {
		'it' => [
			[:dpad, 'Muoviti e scorri gli elenchi'],
			['A', 'Interagisci e conferma (anche i testi)'],
			['B', 'Indietro. Tienilo premuto per correre'],
			['X', 'Apri il menu (anche START). Borsa e squadra: sposta'],
			['Y', 'Menu rapido: oggetti registrati e mosse'],
			['L', "Velocit\u00e0 del gioco (1x, 1,5x, 2x)"],
			['R', "Pagina gi\u00f9 negli elenchi. In lotta: tipi"],
			['SELECT', 'Pagina su negli elenchi'],
		],
		'en' => [
			[:dpad, 'Move and scroll through lists'],
			['A', 'Interact and confirm (typed text too)'],
			['B', 'Back. Hold it to run'],
			['X', 'Open the menu (START too). Bag and party: move'],
			['Y', 'Ready menu: registered items and moves'],
			['L', 'Game speed (1x, 1.5x, 2x)'],
			['R', 'Page down in lists. In battle: types'],
			['SELECT', 'Page up in lists'],
		],
		'es' => [
			[:dpad, "Mu\u00e9vete y recorre las listas"],
			['A', "Interact\u00faa y confirma (textos tambi\u00e9n)"],
			['B', "Atr\u00e1s. Mantenlo pulsado para correr"],
			['X', "Abre el men\u00fa (tambi\u00e9n START). Mochila y equipo: mover"],
			['Y', "Men\u00fa r\u00e1pido: objetos registrados y movimientos"],
			['L', 'Velocidad del juego (1x, 1,5x, 2x)'],
			['R', "P\u00e1gina abajo en las listas. En combate: tipos"],
			['SELECT', "P\u00e1gina arriba en las listas"],
		],
		'fr' => [
			[:dpad, "D\u00e9place-toi et parcours les listes"],
			['A', 'Interagis et confirme (textes aussi)'],
			['B', 'Retour. Maintiens-le pour courir'],
			['X', "Ouvre le menu (START aussi). Sac et \u00e9quipe : d\u00e9placer"],
			['Y', "Menu rapide : objets enregistr\u00e9s et capacit\u00e9s"],
			['L', 'Vitesse du jeu (1x, 1,5x, 2x)'],
			['R', "Page suivante des listes. En combat : types"],
			['SELECT', "Page pr\u00e9c\u00e9dente des listes"],
		],
	}
	MENU = { 'it' => 'Comandi', 'en' => 'Controls', 'es' => 'Controles', 'fr' => 'Commandes' }

	TITLE_MENU = [
		["      commands[cmd_quit = commands.length]      = _INTL('Quit Game')\n",
		 "      cmd_retrodex_controls = commands.length\n" \
		 "      commands[cmd_retrodex_controls] = RetrodexControls.pick(RetrodexReunion::MENU)\n" \
		 "      commands[cmd_quit = commands.length]      = _INTL('Quit Game')\n"],
		["        when cmd_debug\n",
		 "        when cmd_retrodex_controls\n          pbFadeOutIn { RetrodexReunion.show_controls }\n        when cmd_debug\n"],
	]

	module Buttons
		%i[trigger? press? repeat? release?].each do |m|
			define_method(m) do |b, *rest|
				hit = super(b, *rest)
				hit || (b == Input::Y && !RetrodexReunion.in_battle? ? super(Input::R, *rest) : hit)
			end
		end
	end

	def self.in_battle?
		$game_temp && $game_temp.respond_to?(:in_battle) && $game_temp.in_battle ? true : false
	end

	def self.game?
		RetrodexControls.game_title =~ /\AProjet Reunion\z/i ? true : false
	end

	def self.show_controls
		viewport = Viewport.new(0, 0, Graphics.width, Graphics.height)
		viewport.z = 99999
		sprite = Sprite.new(viewport)
		sprite.bitmap = Bitmap.new(512, 384)
		RetrodexControls.draw_page(sprite.bitmap, RetrodexControls.pick(ROWS), :back)
		sprite.x = (Graphics.width - 512) / 2
		sprite.y = (Graphics.height - 384) / 2
		loop do
			Graphics.update
			Input.update
			break if Input.trigger?(Input::B) || Input.trigger?(Input::C)
		end
		Input.update
	ensure
		sprite.bitmap.dispose if sprite && sprite.bitmap
		sprite.dispose if sprite
		viewport.dispose if viewport
	end

	def self.run
		return unless game?
		Input.singleton_class.prepend(Buttons)
		RetrodexSource.on_load_data(/PluginScripts\.rxdata\z/i) do |data|
			RetrodexSource.patch_plugins(data, [['Re:Union: Controls in the title menu', TITLE_MENU]])
		end
	end
end
# <<< retrodex-reunion

# >>> retrodex-uranium (tested by modules/retrodex-engine/test/retrodex_games_test.rb)
# Pokemon Uranium 1.4.1 (Essentials 16 with parts of 17, for RPG Maker XP and
# Ruby 1.8, in an encrypted archive). What it gets from Windows libraries comes
# from the engine: music and sounds (FMOD through "RGSS Linker"), the moving
# pattern of the stat changes (KleinBitmap.dll). Its texts are cut into words
# by regexps on bytes, an error in today's Ruby. Phone buttons like the other
# games: X/START menu (was B), B runs when held (was Z), SELECT key items (was
# F5), L/R pages, Y automatic running (was Z in the pause menu). Its own page
# to choose the keys gives way to Retrodex's page. Game files untouched.
module RetrodexUranium
	ROWS = {
		'it' => [
			[:dpad, 'Muoviti e scorri gli elenchi'],
			['A', 'Interagisci e conferma (anche i testi)'],
			['B', 'Indietro. Tienilo premuto per correre'],
			['X', 'Apri il menu (anche START). In lotta: Mega'],
			['Y', 'Corsa automatica: attiva o disattiva'],
			['L', 'Pagina su negli elenchi'],
			['R', "Pagina gi\u00f9 negli elenchi"],
			['SELECT', "Strumenti base. Pok\u00e9dex: cerca"],
		],
		'en' => [
			[:dpad, 'Move and scroll through lists'],
			['A', 'Interact and confirm (typed text too)'],
			['B', 'Back. Hold it to run'],
			['X', 'Open the menu (START too). In battle: Mega'],
			['Y', 'Automatic running: on or off'],
			['L', 'Page up in lists'],
			['R', 'Page down in lists'],
			['SELECT', "Key Items. Pok\u00e9dex: search"],
		],
		'es' => [
			[:dpad, "Mu\u00e9vete y recorre las listas"],
			['A', "Interact\u00faa y confirma (textos tambi\u00e9n)"],
			['B', "Atr\u00e1s. Mantenlo pulsado para correr"],
			['X', "Abre el men\u00fa (tambi\u00e9n START). Combate: Mega"],
			['Y', "Correr autom\u00e1tico: activar o desactivar"],
			['L', "P\u00e1gina arriba en las listas"],
			['R', "P\u00e1gina abajo en las listas"],
			['SELECT', "Objetos clave. Pok\u00e9dex: buscar"],
		],
		'fr' => [
			[:dpad, "D\u00e9place-toi et parcours les listes"],
			['A', "Interagis et confirme (textes aussi)"],
			['B', "Retour. Maintiens-le pour courir"],
			['X', "Ouvre le menu (START aussi). Combat : M\u00e9ga"],
			['Y', "Course automatique : active ou d\u00e9sactive"],
			['L', "Page pr\u00e9c\u00e9dente dans les listes"],
			['R', 'Page suivante dans les listes'],
			['SELECT', "Objets rares. Pok\u00e9dex : chercher"],
		],
	}

	# Every picture is looked for with five endings, and each missing one was an
	# error raised and caught (20 thousandths of a second a picture on a phone).
	FILES = [
		["def pbGetFileChar(file)\n  file=canonicalize(file)\n",
		 "def pbGetFileChar(file)\n  file=canonicalize(file)\n  return File.open(file, 'rb') { |f| f.read(1) } if File.file?(file)\n  return nil if !System.file_exist?(file)\n"],
	]

	# What the game asks for -> keys, as the phone's buttons send them. Fixed: a
	# save from a computer can hold other keys, that a phone has no button for.
	KEYS = {
		2 => [0x28], 4 => [0x25], 6 => [0x27], 8 => [0x26],
		13 => [0x43, 0x0D, 0x20], # C: phone A
		12 => [0x58, 0x1B],       # B
		11 => [0x5A],             # A: phone X and START
		17 => [0x51, 0x21],       # L
		18 => [0x57, 0x22],       # R
		25 => [0x41, 0x74],       # F5: phone SELECT
	}
	Y_KEY = 0x44

	def self.keys(button)
		KEYS[button]
	end

	BINDINGS = [
		['return $PokemonSystem.keyboardBindings[button] || buttonToKeyOld(button)',
		 'return RetrodexUranium.keys(button) || buttonToKeyOld(button)'],
	]

	# One letter of a language written without spaces.
	CJK = <<~'RUBY'
		module CJKUtils
			module WordRegexp
				HanZi = /[\u4E00-\u9FA5]/
				Kana = /[\u3041-\u3093\u30A1-\u30F6\u30FC]/
				HangulSyllables = /[\uAC00-\uD7AF]/
				HangulJamo = /[\u1100-\u11FF]/
				HangulJamoExtendedA = /[\uA960-\uA97F]/
				HangulJamoExtendedB = /[\uD7B0-\uD7FF]/
				HangulCompatibilityJamo = /[\u3130-\u318F]/
				Hangul = /[\uAC00-\uD7FF\u1100-\u11FF\uA960-\uA97F\u3130-\u318F]/
				CJK = /(#{HanZi}|#{Kana}|#{Hangul})/
				LatinCharSet = /[a-zA-Z\u00C0-\u00FF\u0100-\u017E]/
				FullWidthLatin = /[\uFF21-\uFF3A\uFF41-\uFF5A]/
				FullWidthNumber = /[\uFF10-\uFF19]/
				GreekCharSet = /[\u0386-\u03CE]/
				WesternLatinWord = /(?:#{LatinCharSet}|#{GreekCharSet}|#{FullWidthLatin}|[0-9]|#{FullWidthNumber})+\-?/
				NotAllowedAtStartSet = /[\)\]\}>\.,\!?;:\-~"\'%]/
				NotAllowedAtStartFullWidth = /[\u2019\u201D\u2026\u203A\u3001\u3002\u3009\u300B\u300D\u300F\u3011\u3015\u3017\uFE5E\uFF01\uFF09\uFF0C\uFF0D\uFF1A\uFF1B\uFF1E\uFF1F\uFF3D\uFF5E]/
				NotAllowedAtStart = /(?:#{NotAllowedAtStartSet}|#{NotAllowedAtStartFullWidth})/
				NotAllowedAtEndSet = /[\(\[\{<\$@]/
				NotAllowedAtEndFullWidth = /[\uFE64\uFE5D\uFF08\uFF1C\u3010\u300A\u3016\u3008\u3014\u300C\u300E\u201C\u2018\u2039]/
				NotAllowedAtEnd = /(?:#{NotAllowedAtEndSet}|#{NotAllowedAtEndFullWidth})/
				WordRegexp = /#{NotAllowedAtEnd}*(#{HanZi}|#{Kana}|#{Hangul}|#{WesternLatinWord}|\S)#{NotAllowedAtStart}*/
			end
		end
	RUBY
	CJK_OLD = /^  module WordRegexp\n.*?^  end\n/m

	DRAW_TEXT = [
		['#{CJKUtils::WordRegexp::WordRegexp}[ \r\t\f]*)/n)', '#{CJKUtils::WordRegexp::WordRegexp}[ \r\t\f]*)/)'],
	]
	# The Italian translation goes to a new line after an apostrophe too, also
	# before an accented letter, written as the first of its two bytes: with a
	# regexp on letters that is a syntax error, and the game ended at once.
	ACCENT_BYTE = '[a-zA-Z0-9\xC3]'
	ACCENTS = '[a-zA-Z0-9\u00C0-\u00FF]'

	def self.fix_draw_text(src)
		src.include?(ACCENT_BYTE) ? src.gsub(ACCENT_BYTE) { ACCENTS } : nil
	end

	# "RGSS Linker.dll" and "RGSS FmodEx.dll": the game's Audio already knows how
	# to play with the engine when FMOD is not its library.
	LINKER = "module Kernel\n  def self.load_module(*args); end\nend\n"
	AUDIO = [
		["  ::FmodEx.init(64)\n", ''],
		["  @library = ::FmodEx\n", "  @library = nil\n  module ::FmodEx; end\n"],
		# The place where the music stopped for a battle: the engine knows it.
		["  def bgm_play(file_name, volume = 100, pitch = 100)\n", "  def bgm_position\n    bgm_pos\n  end\n  def bgm_play(file_name, volume = 100, pitch = 100, position = nil)\n"],
		['return @bgm_play.call(file_name, volume, pitch) if', 'return @bgm_play.call(file_name, volume, pitch, *position) if'],
	]

	# KleinBitmap.dll: only what the game uses (the arrows of a stat going up or
	# down that run over the battler), with the engine's own sprite pattern.
	KLEIN = <<~'RUBY'
		KLEIN_BFUNCS_WORKING = true

		class Bitmap
			def retrodex_scroll(dy)
				dy %= height
				return if dy == 0
				copy = clone
				clear
				blt(0, dy, copy, Rect.new(0, 0, width, height - dy))
				blt(0, 0, copy, Rect.new(0, height - dy, width, dy))
				copy.dispose
			end

			def scroll_up(speed = 1); retrodex_scroll(-speed); end
			def scroll_down(speed = 1); retrodex_scroll(speed); end
		end

		class Sprite
			# alpha: how much of the sprite itself is left.
			def set_pattern(pattern, alpha, everyframe = false)
				self.pattern = pattern
				self.pattern_tile = true
				self.pattern_blend_type = 0
				self.pattern_opacity = [[255 - alpha, 0].max, 255].min
			end

			def delete_pattern
				self.pattern = nil
			end
		end

		def klein_bitmap_version; 1; end
	RUBY

	SCENE_MAP = [
		["    if Input.trigger?(Input::B) || $mouse.rightClick?\n",
		 "    RetrodexUranium.toggle_run if Input.triggerex?(RetrodexUranium::Y_KEY)\n    if Input.trigger?(Input::A) || $mouse.rightClick?\n"],
	]
	RUN = [['return Input.press?(Input::A) && ', 'return Input.press?(Input::B) && ']]
	RUN_TOGGLE = [
		['toggle=(!$PokemonGlobal.runToggle && Input.press?(Input::A)) || (!Input.press?(Input::A) && $PokemonGlobal.runToggle)',
		 'toggle=($PokemonGlobal.runToggle ? !Input.press?(Input::B) : Input.press?(Input::B))'],
	]
	PAUSE_MENU = [
		["      if Input.trigger?(Input::B) || $mouse.rightClick?\n",
		 "      if Input.trigger?(Input::B) || Input.trigger?(Input::A) || $mouse.rightClick?\n"],
		['if @sprites["iconRun"] && (Input.trigger?(Input::A) ||', 'if @sprites["iconRun"] && (Input.triggerex?(RetrodexUranium::Y_KEY) ||'],
	]

	def self.toggle_run
		return if pbMapInterpreterRunning? || !$PokemonGlobal || !$PokemonGlobal.runningShoes
		$PokemonGlobal.runToggle = !$PokemonGlobal.runToggle
		pbSEPlay('BW2MenuChoose')
	end

	# The size of the window: here the screen is what it is, and "full screen"
	# (from a computer's settings) gave a picture of no size at all.
	SCREEN = [["  factor=[0.5,1.0,2.0,-1][factor] if !norecalc\n", "  factor=1.0 if !norecalc\n"]]
	OPTIONS = [
		["    @sprites[\"option\"]=Window_PokemonOption.new(@PokemonOptions,0,\n",
		 "    RetrodexUranium.options(@PokemonOptions, @HELPTEXT)\n    @sprites[\"option\"]=Window_PokemonOption.new(@PokemonOptions,0,\n"],
	]
	CONTROLS_HELP = {
		'it' => 'Mostra i comandi del gioco.', 'en' => 'Shows the controls of the game.',
		'es' => 'Muestra los controles del juego.', 'fr' => 'Affiche les commandes du jeu.',
	}

	# No window size and no vibration of a Windows controller; "Set Controls"
	# shows Retrodex's page.
	def self.options(list, help)
		gone = [_INTL('Screen Size'), _INTL('Vibration'), _INTL('Test Vibration')]
		(list.length - 1).downto(0) do |i|
			if gone.include?(list[i].name)
				list.delete_at(i)
				help.delete_at(i)
			elsif list[i].name == _INTL('Set Controls')
				list[i] = ButtonOption.new(_INTL('CONTROLS'), proc { RetrodexKeysPage.show })
				help[i] = RetrodexControls.pick(CONTROLS_HELP)
			end
		end
	end

	# The help of the first dialogue ("Controls").
	HELP_PICTURE = %r{(\A|[/\\])Graphics[/\\]Pictures[/\\]helpbg(\.png)?\z}i
	HELP = <<~'RUBY'
		class ButtonEventScene < EventScene
			def initialize(viewport = nil)
				super
				Graphics.freeze
				addImage(0, 0, "Graphics/Pictures/helpbg")
				pictureWait
				Graphics.transition(20)
				onCTrigger.set(method(:pbOnScreen1))
			end

			def pbOnScreen1(scene, args)
				Graphics.freeze
				scene.dispose
				Graphics.transition(20)
			end
		end
	RUBY
	NAMING_PICTURE = %r{(\A|[/\\])Graphics[/\\]Pictures[/\\]namingControls(\.png)?\z}i
	MEGA_PICTURE = %r{(\A|[/\\])Graphics[/\\]Pictures[/\\]BATTLE[/\\]megaEvoButton(\.png)?\z}i

	# Events read Z (held with C to flag a tile, to jump): it opens the menu now,
	# so they read B. Their texts are changed when they are shown, after the
	# game has looked for their translation (RetrodexKeyTexts::MOVED).
	def self.fix_list(list)
		list.each do |c|
			if c.code == 111 && c.parameters == [11, 11]
				c.parameters = [11, 12]
			end
		end
	end

	# First dialogue: "Reconfigure Controls" is left out of the choices.
	def self.fix_intro(list)
		i = list.index { |c| c.code == 102 && c.parameters[0].is_a?(Array) && c.parameters[0][2] == 'Reconfigure Controls' }
		return unless i
		from = (i...list.length).find { |n| list[n].code == 402 && list[n].parameters[0] == 2 }
		to = (i...list.length).find { |n| list[n].code == 402 && list[n].parameters[0] == 3 }
		return unless from && to && list[i].parameters[1] == 4
		list[to].parameters[0] = 2
		list.slice!(from...to)
		list[i].parameters[0].delete_at(2)
		list[i].parameters[1] = 3
		RetrodexSource.log('Uranium: no choice of the keys in the first dialogue')
	end

	# When its music ends the title starts again. It used RPG Maker's reset,
	# after which this game opens itself anew and closes.
	TITLE = [
		["    # Creates/updates the main title screen loop\n    self.update\n",
		 "    # Creates/updates the main title screen loop\n    if catch(:retrodex_title) { self.update; nil }\n      $scene=Scene_Intro.new(@pics)\n      return\n    end\n"],
		["    self.dispose(false)\n    raise Reset.new\n", "    self.dispose(false)\n    throw :retrodex_title, true\n"],
	]

	# The game's server closed years ago. Online features ran whatever program
	# that address answered with, over an open connection: now they say, with the
	# game's own words, that the server cannot be reached.
	ONLINE = [
		["def initializeOnline\n", "def initializeOnline\n  Kernel.pbMessage(_INTL(\"Failed to connect, the servers may be experiencing problems. Please try again later.\"))\n  return false\n"],
	]
	# Opening the pause menu just after a touch stopped the game ("disposed
	# sprite", reports 320 and 321): the mouse asks the icons for their width,
	# which RPG Maker XP's Sprite does not have and the engine's does. The icons
	# only wrap a Sprite and never start the one they are. So, as on the PC, only
	# a width made by the game itself counts.
	MOUSE = [
		["      w = (object.width) if object.respond_to?(:width)\n      h = (object.height) if object.respond_to?(:height)\n    elsif object.is_a?(Viewport)\n",
		 "      w = (object.width) if RetrodexUranium.own_size?(object, :width)\n      h = (object.height) if RetrodexUranium.own_size?(object, :height)\n    elsif object.is_a?(Viewport)\n"],
	]

	def self.own_size?(object, name)
		object.respond_to?(name) && object.method(name).owner != Sprite
	rescue NameError
		false
	end

	LOAD_MENU = [
		["    commands[cmdVersionCheck=commands.length]=_INTL(\"Check for Updates\") #JV\n", ''],
	]

	# A line left from the tests of the game: Ctrl near a berry tree printed it.
	BERRIES = [["p berryData if Input.trigger?(Input::CTRL)\n", "\n"]]

	# Every language has its own, all of the same size (Translations/Italian/Start_it).
	TITLE_PICTURE = %r{(\A|[/\\])(Graphics[/\\]Titles[/\\]Start|Translations[/\\][^/\\]+[/\\]Start_[a-z]+)(\.png)?\z}i

	# The translated pictures that name keys: the discs at the top of phone and
	# jukebox are where each language left room for them, and only a disc that
	# is there is drawn again. Slot machine and Voltorb Flip: the Italian ones
	# have everything at the place of the original.
	PHONE_DISCS = [[290, 2, 'A'], [272, 2, 'A'], [241, 2, 'A'], [227, 2, 'A'], [248, 2, 'A'], [310, 2, 'A'],
		[410, 2, 'B'], [408, 2, 'B'], [384, 2, 'B'], [396, 2, 'B']]
	JUKEBOX_DISCS = [[410, 2, 'B'], [408, 2, 'B'], [383, 2, 'B'], [396, 2, 'B']]
	TRANSLATED = {
		'phonebg_[a-z]+' => ->(b) { RetrodexSlotKeys.draw_top(b, PHONE_DISCS) },
		'jukeboxbg_[a-z]+' => ->(b) { RetrodexSlotKeys.draw_top(b, JUKEBOX_DISCS) },
		'slot_bg_it' => ->(b) { RetrodexSlotKeys.draw(b) },
		'boardbg_it' => ->(b) { PICTURES['Voltorb Flip/boardbg'].call(b) },
	}

	# "Press Space to Continue".
	def self.draw_title(b)
		b.clear
		b.font.name = 'Power Red and Green' rescue nil
		b.font.size = 32
		text = RetrodexControls.press
		y = RetrodexControls.ink_offset(b, b.height)
		b.font.color = Color.new(40, 40, 48)
		b.draw_text(2, y + 2, b.width, b.height, text, 1)
		b.font.color = Color.new(248, 248, 248)
		b.draw_text(0, y, b.width, b.height, text, 1)
	end

	# The Mega Evolution button of the battle: two states, with the key's letter.
	def self.draw_mega(b)
		return unless b.width == 116 && b.height == 96
		[0, 48].each do |y|
			(66..90).each { |x| b.blt(x, y + 4, b, Rect.new(60, y + 4, 1, 34)) }
			RetrodexControls.symbol(b, 62, y + 7, 34, 28, 'X')
		end
	end

	# In battle every picture made again, row by row (over 600 copies), the
	# leaning shadows of both Pokemon: on many phones the battle crawled (the
	# game itself has an option to turn them off for this). Now a shadow is made
	# only when the Pokemon's picture or the angle changes, by strips.
	SHADOWS = [
		["    @bitmap.update\n    @sprite.bitmap=@bitmap.bitmap.clone\n    @shadow.bitmap=@bitmap.bitmap.clone\n    @shadow.skew(angle)\n",
		 "    @bitmap.update\n" \
		 "    index=(@bitmap.currentIndex rescue nil)\n" \
		 "    now=[@bitmap.bitmap.object_id,index,angle.round]\n" \
		 "    @retrodex_n=@retrodex_n.to_i+1\n" \
		 "    if index.nil? || now!=@retrodex_now || @retrodex_n>=12\n" \
		 "      @retrodex_now=now\n      @retrodex_n=0\n" \
		 "      @sprite.bitmap=@bitmap.bitmap.clone\n      @shadow.bitmap=@bitmap.bitmap.clone\n      @shadow.skew(now[2])\n    end\n"],
		["    @sprite.bitmap.clear\n    @sprite.bitmap.blt(0,0,@bitmap,Rect.new(@index*@width",
		 "    return if @retrodex_index==@index\n    @retrodex_index=@index\n    @sprite.bitmap.clear\n    @sprite.bitmap.blt(0,0,@bitmap,Rect.new(@index*@width"],
		["    for i in 0...rect.height\n      y=rect.height-i\n      x=i/Math.tan(angle)\n      self.bitmap.blt(x+rect.x,y+rect.y,bitmap,Rect.new(0,y,rect.width,1))\n    end\n",
		 "    lean=1/Math.tan(angle)\n    0.step(rect.height-1,4) do |y|\n      self.bitmap.blt((rect.height-y-2)*lean,y,bitmap,Rect.new(0,y,rect.width,4))\n    end\n"],
		["    for i in 0...rect.height\n      y=rect.height-i\n      x=i/Math.tan(angle)\n      self.bitmap.blt(-x+rect.x,y+rect.y,bitmap,Rect.new(-120,y,rect.width+120,1))\n    end\n",
		 "    lean=1/Math.tan(angle)\n    0.step(rect.height-1,4) do |y|\n      self.bitmap.blt(120-(rect.height-y-2)*lean,y,bitmap,Rect.new(0,y,rect.width,4))\n    end\n"],
	]

	# A letter of a picture: the column at the left of it is drawn over it, then
	# the button's name.
	def self.letter(b, x, y, w, h, button, size, ink, edge = nil)
		(x...x + w).each { |i| b.blt(i, y, b, Rect.new(x - 2, y, 1, h)) }
		b.font.name = 'Power Red and Green' rescue nil
		b.font.bold = true rescue nil
		b.font.size = size
		text = RetrodexControls.label(button)
		ty = y + RetrodexControls.ink_offset(b, h)
		if edge
			b.font.color = edge
			[[-1, 0], [1, 0], [0, -1], [0, 1], [-1, -1], [1, 1], [1, -1], [-1, 1]].each { |dx, dy| b.draw_text(x - 4 + dx * 2, ty + dy * 2, w + 8, h, text, 1) }
		end
		b.font.color = ink
		b.draw_text(x - 4, ty, w + 8, h, text, 1)
	end

	WHITE = Color.new(248, 248, 248)
	INK = Color.new(60, 60, 60)
	PICTURES = {
		# Automatic running in the pause menu: off and on.
		'MENU/icon_run' => lambda do |b|
			letter(b, 19, 25, 32, 34, 'Y', 30, Color.new(184, 184, 184), Color.new(88, 88, 88))
			letter(b, 19, 109, 32, 34, 'Y', 30, WHITE, Color.new(192, 104, 16))
		end,
		'Mining/miningbg' => ->(b) { letter(b, 459, 223, 14, 18, 'X', 20, INK) },
		'Voltorb Flip/boardbg' => lambda do |b|
			b.fill_rect(45, 216, 38, 15, INK)
			RetrodexControls.fit_text(b, 47, 216, 34, 15, RetrodexControls.label('X'), WHITE, 16, 1)
			letter(b, 27, 334, 16, 34, 'B', 24, WHITE, INK)
		end,
	}

	def self.game?
		RetrodexControls.game_title =~ /\APok[e\u00e9]mon Uranium\z/i ? true : false
	end

	def self.fix_words(src)
		text = src.gsub("\r\n", "\n")
		return nil unless text =~ CJK_OLD
		"#{CJK}\n#{text.sub(CJK_OLD, '')}"
	end

	# Errors of the game itself: each of these stopped the game (or the battle's
	# turn) with an error message, on the PC too.
	BUGS = [
		['***PokeBattle_Battler', [
			['sbattler.effect[PBEffects::Toxic]', 'sbattler.effects[PBEffects::Toxic]'],
			['sbattler.effectss[PBEffects::Toxic]', 'sbattler.effects[PBEffects::Toxic]'],
			['pbCanIncreaseStatStage?(PBStats::DEF)', 'pbCanIncreaseStatStage?(PBStats::DEFENSE)'],
			['self.species==PBSpecies::AEGISLASH', 'isConst?(self.species,PBSpecies,:AEGISLASH)'],
		]],
		# Immunity, Water Veil and Limber against a status; Own Tempo and a move
		# that confuses its own user.
		['* PokeBattle_BattlerEffects', [
			['hasWorkingAbility(:OWNTEMPO) && !attacker.hasBypassingAbility', 'hasWorkingAbility(:OWNTEMPO)'],
			["class PokeBattle_Battler\n", "class PokeBattle_Battler\n  def showMessages; true; end\n"],
		]],
		['***PokeBattle_MoveEffects', [
			['attacker.effects[PBEffects::Attract]=user.index', 'attacker.effects[PBEffects::Attract]=opponent.index'],
			['opponent.pbParnter.', 'opponent.pbPartner.'],
			['@battle.isOpposing?(', '@battle.pbIsOpposing?('],
			['hit the opposing {2}!",opponent', 'hit the opposing {2}!",nil,opponent'],
			['flame hit {2}!",opponent', 'flame hit {2}!",nil,opponent'],
			["            attacker.pbPartner.effects[PBEffects::MoveNext]=true\n", ''],
			['!attacker.hasBypassAbility', '!attacker.hasBypassingAbility'],
			['!attacker.hasBypassAbility', '!attacker.hasBypassingAbility'],
			['!attacker.hasBypassAbility', '!attacker.hasBypassingAbility'],
		]],
		# Symbiosis: only the items that can be given.
		['* PokeBattle_Battle', [
			['(pbIsUnlosableItem(poke.pbPartner,poke.pbPartner.item) || pbIsUnlosableItem(poke,poke.item))', '!pbIsUnlosableItem(poke.pbPartner,poke.pbPartner.item) && !pbIsUnlosableItem(poke,poke.item)'],
			['pbEffectMessage(poke.pbPartner)', 'pbDisplayEffect(poke.pbPartner)'],
		]],
		['* PItem_ItemEffects', [['scene.pbIsOpposing?(attacker.index)', 'battler.battle.pbIsOpposing?(battler.index)']]],
		['PScreen_Storage', [['getCurrentStorage.pbDelete(pkmn)', 'getCurrentStorage.pbDelete(box,index)']]],
		# Choosing a berry to plant.
		['BW_Bag', [
			["    if pbIsBerry?(item)\n    @bag.lastpocket=BERRYPOCKET\n    elsif pbIsMulch?(item)\n    @bag.lastpocket=MULCHPOCKET\n    end\n", "    @bag.lastpocket=BERRYPOCKET\n"],
			["      if (!pbIsBerry?(item) && !@bag.lastpocket==BERRYPOCKET) || (!pbIsMulch?\n        (item) && @bag.lastpocket==MULCHPOCKET)\n", "      if !pbIsBerry?(item)\n"],
		]],
	]

	def self.run
		return unless game?
		patch = RetrodexSource.method(:patch_script)
		$RGSS_SCRIPTS.each do |s|
			next unless s.is_a?(Array) && s[1].to_s == 'CJK Utilities' && (out = fix_words(s[3]))
			s[3] = out
			RetrodexSource.log('Uranium: words cut by letters')
		end
		patch.call('FileTests v17', 'Uranium: quicker search of the pictures', FILES)
		patch.call('DrawText', 'Uranium: words cut by letters', DRAW_TEXT)
		$RGSS_SCRIPTS.each do |s|
			next unless s.is_a?(Array) && s[1].to_s == 'DrawText' && (out = fix_draw_text(s[3]))
			s[3] = out
			RetrodexSource.log('Uranium: accented letters after an apostrophe')
		end
		patch.call('RGSS Linker', 'Uranium: no Windows libraries', replace: LINKER)
		patch.call('F-mod main script', 'Uranium: sounds played by the engine', AUDIO)
		patch.call('Klein BitmapFunctions', 'Uranium: stat arrows drawn by the engine', replace: KLEIN)
		patch.call('Control Binding', 'Uranium: phone buttons', BINDINGS)
		patch.call('* Scene_Map', 'Uranium: X/START menu', SCENE_MAP)
		patch.call('Game_Player_Visuals', 'Uranium: hold B to run', RUN)
		patch.call('Scene_Controls v17', 'Uranium: phone controls page', replace: HELP)
		patch.call('Extra Scripts', 'Uranium: hold B to run (automatic running)', RUN_TOGGLE)
		patch.call('Uranium Pause Menu', 'Uranium: X/START close the menu', PAUSE_MENU)
		patch.call('Mouse Input', 'Uranium: mouse checks of the menus', MOUSE)
		patch.call('* Sprite_Resizer', 'Uranium: one screen size', SCREEN)
		patch.call('BW_Options', 'Uranium: no window and vibration options', OPTIONS)
		patch.call('Title Screen', 'Uranium: the title starts again', TITLE)
		patch.call('Online Main', 'Uranium: closed online service', ONLINE)
		patch.call('* PScreen_Load', 'Uranium: no search for updates', LOAD_MENU)
		BUGS.each { |name, changes| patch.call(name, "Uranium: errors of #{name}", changes) }
		patch.call('EliteBattle_Sprites', 'Uranium: lighter shadows in battle', SHADOWS)
		patch.call('PField_BerryPlants', 'Uranium: test line', BERRIES)
		RetrodexSource.on_load_data(/Map\d+\.rxdata\z/i) { |map| RetrodexSource.each_list(map) { |list| fix_list(list) } }
		RetrodexSource.on_load_data(/Map051\.rxdata\z/i) { |map| RetrodexSource.each_list(map) { |list| fix_intro(list) } }
		RetrodexSource.on_load_data(/CommonEvents\.rxdata\z/i) { |all| all.compact.each { |c| fix_list(c.list) } }
		RetrodexControls.replace_picture(HELP_PICTURE, 512, 384) { |b| RetrodexControls.draw_page(b, RetrodexControls.pick(ROWS), :continue) }
		RetrodexControls.modify_picture(NAMING_PICTURE) { |b| RetrodexGSVitro.draw_naming(b) }
		PICTURES.each do |name, draw|
			RetrodexControls.modify_picture(%r{(\A|[/\\])Graphics[/\\]Pictures[/\\]#{name.split('/').join('[/\\\\]')}(\.png)?\z}i, &draw)
		end
		RetrodexControls.modify_picture(MEGA_PICTURE) { |b| draw_mega(b) }
		TRANSLATED.each do |name, draw|
			RetrodexControls.modify_picture(%r{[/\\]Translations[/\\][^/\\]+[/\\]#{name}(\.png)?\z}i, &draw)
		end
		RetrodexControls.replace_picture(TITLE_PICTURE, 512, 38) { |b| draw_title(b) }
		RetrodexSource.log('Uranium: phone buttons ready')
	rescue Exception => e
		RetrodexSource.log("Uranium changes not set: #{e.class}: #{e.message}")
	end
end
# <<< retrodex-uranium

# >>> retrodex-anil (tested by modules/retrodex-engine/test/retrodex_games_test.rb)
# Pokemon Anil / Indigo 4 (Game.ini title "Pokemon Anil", Essentials 21.1 made
# with the "Base de Sky"). Its own keys were the other way round: X (phone B)
# opened the menu and Z (phone X, START) held ran. Here B runs and X/START open
# the menu, as in the other games. Page down of lists, Boxes and battle (S) had
# no phone button: R does it. The pause menu's own shortcuts keep R for the
# repel, and flying gets the left arrow.
module RetrodexAnil
	ROWS = {
		'it' => [
			[:dpad, 'Muoviti e scorri gli elenchi'],
			['A', 'Interagisci e conferma'],
			['B', 'Indietro. Tienilo premuto per correre'],
			['X', "Apri il menu (anche START). Borsa: ordina. In lotta: Mega"],
			['Y', 'Oggetti registrati. Squadra: Box del PC'],
			['L', "Velocit\u00e0 del gioco (1x, 2x, 2,5x)"],
			['R', "Pagina gi\u00f9 negli elenchi. In lotta: Ball o info mossa"],
			['SELECT', "Pagina su. Mappa: chi ti segue. In lotta: info"],
		],
		'en' => [
			[:dpad, 'Move and scroll through lists'],
			['A', 'Interact and confirm'],
			['B', 'Back. Hold it to run'],
			['X', 'Open the menu (START too). Bag: sort. In battle: Mega'],
			['Y', 'Registered items. Party: PC Boxes'],
			['L', 'Game speed (1x, 2x, 2.5x)'],
			['R', 'Page down in lists. In battle: Balls or move info'],
			['SELECT', 'Page up. On the map: your follower. In battle: info'],
		],
		'es' => [
			[:dpad, "Mu\u00e9vete y recorre las listas"],
			['A', "Interact\u00faa y confirma"],
			['B', "Atr\u00e1s. Mantenlo pulsado para correr"],
			['X', "Abre el men\u00fa (tambi\u00e9n START). Mochila: ordenar. En combate: Mega"],
			['Y', 'Objetos registrados. Equipo: Cajas del PC'],
			['L', 'Velocidad del juego (1x, 2x, 2,5x)'],
			['R', "P\u00e1gina abajo en las listas. En combate: Balls o info del ataque"],
			['SELECT', "P\u00e1gina arriba. Mapa: qui\u00e9n te sigue. En combate: info"],
		],
		'fr' => [
			[:dpad, "D\u00e9place-toi et parcours les listes"],
			['A', 'Interagis et confirme'],
			['B', 'Retour. Maintiens-le pour courir'],
			['X', "Ouvre le menu (START aussi). Sac : trier. En combat : M\u00e9ga"],
			['Y', "Objets enregistr\u00e9s. \u00c9quipe : Bo\u00eetes du PC"],
			['L', 'Vitesse du jeu (1x, 2x, 2,5x)'],
			['R', "Page suivante des listes. En combat : Balls ou infos capacit\u00e9"],
			['SELECT', "Page pr\u00e9c\u00e9dente. Carte : qui te suit. En combat : infos"],
		],
	}

	SCENE_MAP = [["      elsif Input.trigger?(Input::BACK)\n        if !$game_system.menu_disabled", "      elsif Input.trigger?(Input::ACTION)\n        if !$game_system.menu_disabled"]]
	RUN = [["^ Input.press?(Input::ACTION)", "^ Input.press?(Input::BACK)"]]

	# Every update made the turbo's picture again, 150 times each time it
	# changed, and the old ones stayed in memory.
	TURBO = [
		["          @boton_turbo = Sprite.new\n", "          @boton_turbo = Sprite.new\n          @retrodex_speed = $GameSpeed\n"],
		["        elsif @boton_turbo\n", "        elsif @boton_turbo && @retrodex_speed != $GameSpeed\n          @retrodex_speed = $GameSpeed\n          @boton_turbo.bitmap&.dispose\n"],
	]

	# VSync rewrote mkxp.json and closed the game; the window's size is the app's.
	NO = "  \"condition\"   => proc { next false },\n"
	OPTIONS = [
		["  \"name\"        => _INTL(\"Entrada de Texto\"),\n", "  \"name\"        => _INTL(\"Entrada de Texto\"),\n  \"condition\"   => proc { next RetrodexControls.keyboard? },\n"],
		["  \"order\"       => 120,\n  \"type\"        => EnumOption,\n  \"condition\"   => proc { next !$joiplay },\n", "  \"order\"       => 120,\n  \"type\"        => EnumOption,\n#{NO}"],
		["  \"parameters\"  => [_INTL(\"S\u00ed\"), _INTL(\"No\")],\n  \"condition\"   => proc { next !$joiplay },\n", "  \"parameters\"  => [_INTL(\"S\u00ed\"), _INTL(\"No\")],\n#{NO}"],
	]
	SUMMARY = [["282, 2, \"[D]: Descripci\u00f3n\"", "282, 2, \"[\#{RetrodexAnil.key('Y', 'D')}]: Descripci\u00f3n\""]]
	TEXT_ENTRY = [["  if ($PokemonSystem.textinput == 0 rescue false)   # Keyboard\n", "  if RetrodexControls.keyboard? && ($PokemonSystem.textinput == 0 rescue false)   # Keyboard\n"]]

	PLUGINS = [
		# The Italian version opens some screens through a method of its own that
		# lost their named arguments: the museum's fossils stopped the event.
		['Anil: the choice of the fossil in the Italian version', [
			["Object.send(:define_method, m) do |*args, &block|\n", "Object.send(:define_method, m) do |*args, **named, &block|\n"],
			["AnilWide.narrow_while { send(:\"anil_wide_\#{m}\", *args, &block) }", "AnilWide.narrow_while { send(:\"anil_wide_\#{m}\", *args, **named, &block) }"],
		]],
		# It looked for the network at four addresses before the title's menu, for
		# an update that the app cannot do.
		['Anil: no search for updates', [["\tdef check_for_updates(from_update_button=false)\n", "\tdef check_for_updates(from_update_button=false)\n\t\treturn\n"]]],
		['Anil: pause menu buttons', [
			["      if Input.trigger?(Input::JUMPDOWN) && $bag.has?(:POKERIDER)", "      RetrodexAnil.controls if Input.trigger?(Input::RIGHT)\n      if RetrodexAnil.fly? && $bag.has?(:POKERIDER)"],
			["      elsif Input.trigger?(Input::BACK)\n        pbPlayCancelSE\n        break\n", "      elsif Input.trigger?(Input::BACK) || Input.trigger?(Input::ACTION)\n        pbPlayCancelSE\n        break\n"],
		]],
		['Anil: phone buttons in the pause menu', [
			["['[S] ", "['[' + RetrodexAnil.key('<', 'S') + '] "],
			["[\"[A] ", "[\"[\#{RetrodexAnil.key('SEL', 'A')}] "],
			["['[D] ", "['[' + RetrodexControls.label('Y') + '] "],
			["[\"[W] ", "[\"[\#{RetrodexControls.label('R')}] "],
			["[_INTL('[F1] ", "[RetrodexAnil.controls_label('[F1] "],
		]],
		['Anil: phone buttons in the photos', [
			["[\"C: ", "[RetrodexAnil.key('A', 'C') + \": "],
			["[\"X: ", "[RetrodexAnil.key('B', 'X') + \": "],
			["[\"C: ", "[RetrodexAnil.key('A', 'C') + \": "],
			["[\"X: ", "[RetrodexAnil.key('B', 'X') + \": "],
		]],
		# Pictures of the party for who streams the game: a folder nobody sees.
		['Anil: no streamer options', [
			["  \"name\"        => _INTL(\"Modo Streamer\"),\n", "  \"name\"        => _INTL(\"Modo Streamer\"),\n#{NO}"],
			["  \"name\"        => _INTL(\"Graficos streamer\"),\n", "  \"name\"        => _INTL(\"Graficos streamer\"),\n#{NO}"],
		]],
	]

	# The new game's screen that sends to the VSync option, no longer there: from
	# its picture to when the picture goes away.
	def self.no_vsync_notice(map)
		map.events.each_value do |e|
			e.pages.each do |page|
				list = page.list
				text = list.index { |c| c.code == 401 && c.parameters[0].to_s.b.include?('VSYNC') } or next
				from = (0...text).select { |i| list[i].code == 231 }.last
				to = (text...list.length).find { |i| list[i].code == 235 }
				next unless from && to
				list.slice!(from..to)
				RetrodexSource.log('Anil: no notice of the VSync option')
			end
		end
	end

	def self.key(phone, pc)
		RetrodexControls.keyboard? ? pc : phone
	end

	# Page down is on R too, except in the pause menu (repel).
	module Buttons
		%i[trigger? press? repeat? release?].each do |m|
			define_method(m) do |b, *rest|
				hit = super(b, *rest)
				hit || (b == Input::Y ? super(Input::R, *rest) : hit)
			end
		end
	end

	def self.fly?
		Input.trigger?(Input::LEFT) || (Input.trigger?(Input::Y) && !Input.trigger?(Input::R))
	end

	def self.controls_label(text)
		_INTL(text).sub('F1', key('>', 'F1'))
	end

	def self.controls
		RetrodexKeysPage.show unless RetrodexControls.keyboard?
	end

	WHITE = Color.new(248, 248, 248)
	BLACK = Color.new(0, 0, 0)

	# The background at x is drawn again over a key's letter.
	def self.cover(b, x, y, w, h, from)
		column = Bitmap.new(1, h)
		column.blt(0, 0, b, Rect.new(from, y, 1, h))
		b.fill_rect(x, y, w, h, Color.new(0, 0, 0, 0))
		(x...x + w).each { |i| b.blt(i, y, column, column.rect) }
		column.dispose
	end

	# The pictures with a key's name, with the phone's (on a PC they are right).
	PICTURES = {
		'Plugins/Deluxe Battle Kit/skip_button' => ->(b) { RetrodexUranium.letter(b, 94, 11, 20, 22, 'X', 24, Color.new(248, 176, 48), BLACK) },
		'Plugins/Enhanced Battle UI/menu_prompts' => lambda do |b|
			[[3, 'SELECT'], [28, 'R'], [55, 'SELECT'], [80, 'R']].each do |y, name|
				cover(b, 72, y, 20, 22, 70)
				RetrodexControls.pill(b, 72, y + 1, name == 'R' ? 26 : 62, 19, name)
			end
		end,
		'UI/Battle/cursor_mega' => lambda do |b|
			cover(b, 84, 16, 16, 24, 80)
			RetrodexControls.symbol(b, 80, 15, 26, 26, 'X')
		end,
		'UI/Battle/cursor_shift' => ->(b) { RetrodexUranium.letter(b, 19, 12, 13, 22, 'Y', 22, Color.new(240, 112, 72)) },
		'UI/BetterMoveSummary/help_actionkey' => lambda do |b|
			b.fill_rect(14, 2, 32, 18, Color.new(232, 232, 232))
			RetrodexControls.symbol(b, 20, 1, 20, 20, 'X')
		end,
		'UI/Pokedex/bg_list' => ->(b) { draw_dex(b) },
		'UI/Pokedex/bg_listsearch' => ->(b) { draw_dex(b) },
		'UI/Summary/button_desc' => lambda do |b|
			%w[A Y B].each_with_index do |name, i|
				cover(b, 3, i * 28 + 2, 23, 23, 27)
				RetrodexControls.symbol(b, 4, i * 28 + 3, 22, 22, name)
			end
		end,
		'Titles/start' => ->(b) { draw_start(b) },
		'UI/Naming/overlay_controls' => ->(b) { draw_naming(b) },
		'Translations/English/overlay_controls' => ->(b) { draw_naming(b) },
	}

	# "PRESS ENTER" becomes "PRESS A", in the middle, with an A made like the
	# other letters.
	def self.draw_start(b)
		word = Bitmap.new(82, 14)
		word.blt(0, 0, b, Rect.new(17, 0, 82, 14))
		b.fill_rect(0, 0, b.width, b.height, Color.new(0, 0, 0, 0))
		b.blt(46, 0, word, word.rect)
		word.dispose
		edge = Color.new(27, 27, 27)
		b.fill_rect(137, 0, 18, 14, edge)
		[[2, 248], [4, 248], [6, 216], [8, 192], [10, 192]].each do |y, v|
			ink = Color.new(v, v, v)
			if y == 2 || y == 6
				b.fill_rect(139, y, 14, 2, ink)
			else
				b.fill_rect(139, y, 4, 2, ink)
				b.fill_rect(149, y, 4, 2, ink)
			end
		end
	end

	def self.draw_dex(b)
		[[11, 'X'], [445, 'Y']].each do |x, name|
			cover(b, x, 6, 28, 28, x - 4)
			RetrodexControls.symbol(b, x, 7, 26, 26, name)
		end
	end

	def self.draw_naming(b)
		[[24, 254, 'Y'], [294, 80, 'B'], [376, 80, 'X']].each do |x, w, name|
			b.fill_rect(x + 2, 4, w - 4, 14, b.get_pixel(x + 4, 8))
			RetrodexControls.fit_text(b, x, 2, w, 18, name, WHITE, 20, 1)
		end
	end

	HELP_PICTURE = %r{(\A|[/\\])Graphics[/\\]UI[/\\]Controls help[/\\]bg_controles(\.png)?\z}i

	# Voltorb Flip: the notes open with X (on a PC with Z: Ctrl was wrong there
	# too) and B leaves.
	FLIP = 'UI/Voltorb Flip/Voltorb Flip bg'
	def self.draw_flip(b)
		b.fill_rect(47, 216, 34, 14, RetrodexUranium::INK)
		RetrodexControls.fit_text(b, 47, 216, 34, 14, key('X', 'Z'), RetrodexUranium::WHITE, 20, 1)
		return if RetrodexControls.keyboard?
		cover(b, 26, 340, 16, 26, 20)
		RetrodexUranium.letter(b, 26, 336, 16, 32, 'B', 24, RetrodexUranium::WHITE, RetrodexUranium::INK)
	end

	def self.game?
		return @game unless @game.nil?
		title = RetrodexControls.game_title.b
		@game = title.match?(/\APok(?:e|\xC3\xA9|\xE9)mon A(?:n|\xC3\xB1|\xF1)il\b/in) &&
			($RGSS_SCRIPTS || []).any? { |s| s.is_a?(Array) && s[3].is_a?(String) && s[3].b.include?('module LBDSKY') }
	end

	def self.run
		return unless game?
		Input.singleton_class.prepend(Buttons)
		patch = RetrodexSource.method(:patch_script)
		patch.call('Scene_Map', 'Anil: X/START menu', SCENE_MAP)
		patch.call('Game_Player', 'Anil: hold B to run', RUN)
		patch.call('Turbo', 'Anil: one picture of the turbo', TURBO)
		patch.call('UI_Options', 'Anil: no window options', OPTIONS)
		patch.call('UI_Summary', 'Anil: phone buttons in the summary', SUMMARY)
		patch.call('UI_TextEntry', 'Anil: names with the letters on screen', TEXT_ENTRY)
		RetrodexSource.on_load_data(/PluginScripts\.rxdata\z/i) { |data| RetrodexSource.patch_plugins(data, PLUGINS) }
		RetrodexSource.on_load_data(/Map217\.rxdata\z/i) { |map| no_vsync_notice(map) }
		RetrodexControls.replace_picture(HELP_PICTURE, 512, 384) { |b| RetrodexControls.draw_page(b, RetrodexControls.pick(ROWS), :continue) }
		PICTURES.each do |name, draw|
			re = %r{(\A|[/\\])Graphics[/\\]#{name.split('/').map { |n| Regexp.escape(n) }.join('[/\\\\]')}(\.png)?\z}i
			RetrodexControls.modify_picture(re) { |b| draw.call(b) unless RetrodexControls.keyboard? }
		end
		RetrodexControls.modify_picture(%r{(\A|[/\\])Graphics[/\\]#{FLIP.gsub('/', '[/\\\\\\\\]')}(\.png)?\z}i) { |b| draw_flip(b) }
		RetrodexSource.log('Anil: phone buttons ready')
	rescue Exception => e
		RetrodexSource.log("Anil changes not set: #{e.class}: #{e.message}")
	end
end
# <<< retrodex-anil

# >>> retrodex-insurgence (tested by modules/retrodex-engine/test/retrodex_games_test.rb)
# Pokemon Insurgence 2.0.3 (the authors' own version for mkxp-z). Its maps seen
# from above in perspective (the flight over Torren and Holon, the prologue)
# are drawn by a library made only for computers (hmode7.dll): without it the
# game closed at "New Game". RetrodexHM7 draws them with the engine: the ground
# in strips of sprites, one zoom for each line, with the game's own angles and
# positions. Flat ground: the relief of the mountains is only in the library.
module RetrodexHM7
	CHUNK = 640
	EXTRA = 64
	STRIP = 2
	KEEP = 24
	TILES = CHUNK / 32
	LINES = (CHUNK + EXTRA) / 32

	# What the game asks to the library, for the few answers it needs.
	module Library
		def available?; true; end
		def last_error; ''; end
		def func(*); raise HM7::Error, 'no library here'; end
		def images; @retrodex_images ||= {}; end

		def image_create(bitmap)
			@retrodex_last = @retrodex_last.to_i + 1
			images[@retrodex_last] = [bitmap, 255]
			@retrodex_last
		end

		def image_update(id, bitmap, opacity)
			images[id] = [bitmap, opacity.to_i]
			0
		end

		def image_free(id)
			images.delete(id)
			0
		end

		%i[ctx_destroy set_option map_set_tileset map_set_autotile map_set_tiletable map_set_combos map_set_animated
		   map_add_texture map_set_texture_auto map_build map_animate compute heightmap_get stats].each do |name|
			define_method(name) { |*| 0 }
		end
		def ctx_create(*); 1; end
		def row_zoom(_ctx, y); (4096 * RetrodexHM7.zoom_at(y.to_i)).to_i; end
	end

	# Zoom of a line of the screen (1 at the pivot), as the game computes it.
	def self.zoom_at(y)
		($game_temp.slope_value * y + $game_temp.corrective_value) * $game_temp.zoom_sprites
	end

	# Line of the screen -> pixels of the ground from the pivot's line.
	def self.ground(line, cos, sin, distance, zoom)
		below = distance * cos + line * sin
		return nil if below <= 0
		line * distance / below / zoom
	end

	# [y on the screen, ground line, lines of ground, zoom] from the top down.
	def self.strips(height, pivot, cos, sin, distance, zoom)
		out = []
		0.step(height - 1, STRIP) do |y|
			top = ground(y - pivot, cos, sin, distance, zoom)
			low = ground(y + STRIP - pivot, cos, sin, distance, zoom)
			next unless top && low
			rows = [[(low - top).round, 1].max, EXTRA].min
			middle = y + STRIP / 2.0 - pivot
			out << [y, top.round, rows, (1 + middle * sin / (distance * cos)) * zoom]
		end
		out
	end

	# Part of the ground: its bitmap, its place and, for each line of tiles, the
	# ones already drawn (a bit each).
	Square = Struct.new(:bitmap, :cx, :cy, :done)

	# The map's ground in squares. A tile is drawn when it comes into view: a
	# whole square at once was up to 2323 copies in a frame of a walk.
	class Ground
		attr_reader :width, :height

		def initialize(map, loop_x, loop_y)
			@map = map
			@width = map.width * 32
			@height = map.height * 32
			@loop_x = loop_x
			@loop_y = loop_y
			@columns = (@width + CHUNK - 1) / CHUNK
			@lines = (@height + CHUNK - 1) / CHUNK
			@squares = {}
			set = RPG::Tileset.new
			set.tileset_name = map.tileset_name
			set.autotile_names = map.autotile_names
			@tiles = TileDrawingHelper.fromTileset(set)
			@places = {}
		end

		def line(y)
			@loop_y ? y % @height : y
		end

		# The square of a column and line of squares, or nil outside the map.
		def square(cx, cy)
			cx %= @columns if @loop_x
			return nil if cx < 0 || cy < 0 || cx >= @columns || cy >= @lines
			key = [cx, cy]
			found = @squares.delete(key) || Square.new(Bitmap.new(CHUNK, CHUNK + EXTRA), cx, cy, Array.new(LINES, 0))
			@squares[key] = found
		end

		# The least used squares go, never one of those on the screen.
		def trim(seen)
			keep = [KEEP, seen].max
			@squares.shift[1].bitmap.dispose while @squares.length > keep
		end

		# The tiles of a square from pixel x1 to x2 and y1 to y2, if not there yet.
		def show(square, x1, y1, x2, y2)
			i1, i2 = x1.div(32).clamp(0, TILES - 1), x2.div(32).clamp(0, TILES - 1)
			wanted = (1 << (i2 + 1)) - (1 << i1)
			y1.div(32).clamp(0, LINES - 1).upto(y2.div(32).clamp(0, LINES - 1)) do |j|
				missing = wanted & ~square.done[j]
				next if missing == 0
				square.done[j] |= missing
				i1.upto(i2) { |i| tile(square, i, j) if missing[i] == 1 }
			end
		end

		def tile(square, i, j)
			x = square.cx * TILES + i
			y = square.cy * TILES + j
			y %= @map.height if @loop_y
			return if x >= @map.width || y >= @map.height
			3.times do |k|
				id = @map.data[x, y, k]
				next if !id || id <= 0
				id < 384 ? water(square.bitmap, i * 32, j * 32, id) : @tiles.bltTile(square.bitmap, i * 32, j * 32, id)
			end
		end

		# Autotiles are made of four pieces: each is put together once.
		def water(bitmap, x, y, id)
			@sheet ||= Bitmap.new(16 * 32, 24 * 32)
			place = @places[id]
			unless place
				place = @places[id] = Rect.new(id % 16 * 32, id / 16 * 32, 32, 32)
				@tiles.bltTile(@sheet, place.x, place.y, id)
			end
			bitmap.blt(x, y, @sheet, place)
		end

		def dispose
			@squares.each_value { |square| square.bitmap.dispose }
			@squares.clear
			@sheet.dispose if @sheet
			@tiles.dispose
		end
	end

	# Everything drawn for one Tilemap of the game.
	class View
		def initialize(viewport)
			@viewport = viewport
			@ground = Ground.new($game_map, $game_system.hm7_loop_x, $game_system.hm7_loop_y)
			@strips = []
			@people = []
			@fade = nil
		end

		def sprite(list, i)
			list[i] ||= Sprite.new(@viewport)
		end

		def shape
			t = $game_temp
			key = [t.cos_alpha, t.sin_alpha, t.zoom_sprites, t.pivot, t.distance_h]
			return if key == @key
			@key = key
			@rows = RetrodexHM7.strips(Graphics.height, t.pivot, t.cos_alpha / 2048.0, t.sin_alpha / 2048.0, t.distance_h.to_f, t.zoom_sprites)
			@rows.each { |row| row << 320 / row[3] << (Graphics.width - 320) / row[3] }
			fade(t.sin_alpha / 2048.0)
		end

		# The game's blue of the distance.
		def fade(sin)
			@fade.dispose if @fade
			@fade = nil
			return if sin < 0.3
			@fade = Sprite.new(@viewport)
			@fade.bitmap = Bitmap.new(1, 128)
			128.times { |i| @fade.bitmap.set_pixel(0, i, Color.new(40, 70, 255, (128 - i) * 0.7)) }
			@fade.zoom_x = Graphics.width
			@fade.blend_type = 1
			@fade.z = -99_997
		end

		def draw(surfaces)
			shape
			middle = $game_map.display_x.to_i / 4 + 320
			top = $game_map.display_y.to_i / 4 + $game_temp.pivot
			seen = {}
			n = 0
			from_x = to_x = from_y = to_y = in_y = across = nil
			@rows.each do |y, line, rows, zoom, before, after|
				gy = @ground.line(top + line)
				cy = gy.div(CHUNK)
				left = (middle - before).floor
				right = (middle + after).ceil
				# Lines of the same tiles follow one another: only the first asks for
				# them. A pixel more on each side, for a picture that is smoothed.
				x1, x2, y1, y2 = (left - 1) >> 5, (right + 1) >> 5, (gy - 1) >> 5, (gy + rows) >> 5
				fresh = cy != in_y || y1 != from_y || y2 != to_y || x1 < from_x || x2 > to_x
				across = {} if cy != in_y
				from_x, to_x, from_y, to_y, in_y = x1, x2, y1, y2, cy if fresh
				first = left.div(CHUNK)
				last = right.div(CHUNK)
				(first..last).each do |cx|
					square = across.key?(cx) ? across[cx] : across[cx] = @ground.square(cx, cy)
					next unless square
					from = gy - cy * CHUNK
					if fresh
						seen[square.object_id] = true
						@ground.show(square, left - cx * CHUNK - 1, from - 1, right - cx * CHUNK + 1, from + rows)
					end
					bitmap = square.bitmap
					s = sprite(@strips, n)
					n += 1
					s.bitmap = bitmap unless s.bitmap.equal?(bitmap)
					s.src_rect.set(0, from, CHUNK, rows)
					s.x = 320
					s.y = y
					# From the middle of the view: whole numbers, so squares touch exactly.
					s.ox = middle - cx * CHUNK
					s.zoom_x = zoom
					s.zoom_y = STRIP / rows.to_f
					s.z = -99_998
					s.visible = true
				end
			end
			@strips[n..-1].each { |s| s.visible = false }
			people(surfaces)
			@ground.trim(seen.size)
		end

		def people(surfaces)
			n = 0
			up = $game_temp.sin_alpha / 2048.0
			surfaces.each do |_type, x, y, id, altitude, blend|
				bitmap, opacity = HM7.images[id]
				next if !bitmap || bitmap.disposed?
				zoom = RetrodexHM7.zoom_at(y)
				s = sprite(@people, n)
				s.bitmap = bitmap
				s.src_rect.set(0, 0, bitmap.width, bitmap.height)
				s.ox = bitmap.width / 2
				s.oy = bitmap.height
				s.x = x
				s.y = y - (altitude.to_i / 8.0 * up * zoom).round
				s.zoom_x = s.zoom_y = zoom
				s.opacity = opacity
				s.blend_type = blend.to_i
				s.z = 1 + n
				s.visible = true
				n += 1
			end
			@people[n..-1].each do |s|
				s.visible = false
				s.bitmap = nil
			end
		end

		def dispose
			(@strips + @people).each do |s|
				s.bitmap = nil
				s.dispose
			end
			if @fade
				@fade.bitmap.dispose
				@fade.dispose
			end
			@ground.dispose
		end
	end

	# The game's HM7::Tilemap keeps its angles, movements and people.
	module Map
		def self.included(klass)
			klass.class_eval do
				def initialize_map_data
					@autotiles = []
					@tiles_count = @basic_tiles_count = 0
					$game_system.hm7_animated = false
				end

				def render_hm7
					@retrodex_view ||= View.new(@viewport)
					@retrodex_view.draw(@render_surfaces)
					@target_y = 0
				end

				# Always seen from the south: strips cannot turn on themselves.
				def theta=(_value)
					@theta = 0
				end

				def to_theta(*); end

				alias_method :retrodex_dispose, :dispose unless method_defined?(:retrodex_dispose)
				def dispose
					@retrodex_view.dispose if @retrodex_view
					@retrodex_view = nil
					retrodex_dispose
				end
			end
		end
	end

	def self.install
		return if !defined?(HM7::Tilemap) || HM7.available?
		HM7.extend(Library)
		# extend goes behind the module's own methods.
		Library.instance_methods(false).each do |name|
			body = Library.instance_method(name)
			HM7.define_singleton_method(name) { |*args| body.bind(self).call(*args) }
		end
		HM7::Tilemap.send(:include, Map)
		RetrodexSource.log('Insurgence: maps in perspective drawn by the engine')
	end
end

module RetrodexInsurgence
	def self.game?
		RetrodexControls.game_title =~ /\APok[e\u00e9]mon Insurgence\z/i ? true : false
	end

	ROWS = {
		'it' => [
			[:dpad, 'Muoviti e scorri gli elenchi'],
			['A', 'Interagisci e conferma'],
			['B', 'Indietro. Tienilo premuto per correre'],
			['X', 'Apri il menu (anche START). In lotta: Mega'],
			['Y', "Velocit\u00e0 del gioco (4 livelli)"],
			['L', 'Oggetto registrato 1. Pagina su. In volo: allarga'],
			['R', "Oggetto registrato 2. Pagina gi\u00f9. In volo: avvicina"],
			['SELECT', "Corsa automatica. Borsa: ordina. Pok\u00e9dex: cerca"],
		],
		'en' => [
			[:dpad, 'Move and scroll through lists'],
			['A', 'Interact and confirm'],
			['B', 'Back. Hold it to run'],
			['X', 'Open the menu (START too). In battle: Mega'],
			['Y', 'Game speed (4 levels)'],
			['L', 'Registered item 1. Page up. Flying: zoom out'],
			['R', 'Registered item 2. Page down. Flying: zoom in'],
			['SELECT', "Automatic running. Bag: sort. Pok\u00e9dex: search"],
		],
		'es' => [
			[:dpad, "Mu\u00e9vete y recorre las listas"],
			['A', "Interact\u00faa y confirma"],
			['B', "Atr\u00e1s. Mantenlo pulsado para correr"],
			['X', "Abre el men\u00fa (tambi\u00e9n START). Combate: Mega"],
			['Y', 'Velocidad del juego (4 niveles)'],
			['L', "Objeto registrado 1. P\u00e1gina arriba. En vuelo: alejar"],
			['R', "Objeto registrado 2. P\u00e1gina abajo. En vuelo: acercar"],
			['SELECT', "Correr autom\u00e1tico. Mochila: ordenar. Pok\u00e9dex: buscar"],
		],
		'fr' => [
			[:dpad, "D\u00e9place-toi et parcours les listes"],
			['A', 'Interagis et confirme'],
			['B', 'Retour. Maintiens-le pour courir'],
			['X', "Ouvre le menu (START aussi). Combat : M\u00e9ga"],
			['Y', 'Vitesse du jeu (4 niveaux)'],
			['L', "Objet enregistr\u00e9 1. Page pr\u00e9c. En vol : \u00e9loigner"],
			['R', "Objet enregistr\u00e9 2. Page suiv. En vol : rapprocher"],
			['SELECT', "Course automatique. Sac : trier. Pok\u00e9dex : chercher"],
		],
	}

	# What the game asks for -> keys, as the phone's buttons send them. Fixed: a
	# save from a computer can hold other keys, that a phone has no button for.
	KEYS = {
		2 => [0x28], 4 => [0x25], 6 => [0x27], 8 => [0x26],
		13 => [0x43, 0x0D, 0x20], # C: phone A
		12 => [0x58, 0x1B],       # B
		11 => [0x5A, 0x10],       # A: phone X and START
		17 => [0x51, 0x21],       # L
		18 => [0x57, 0x22],       # R
		35 => [0x51],             # Q, registered item 1: L
		36 => [0x57],             # W, registered item 2: R
		34 => [0x45], 40 => [0x54], 41 => [0x59], # registered items 3, 4, 5
		39 => [0x44, 0x4D],       # I, speed: Y
		25 => [0x41, 0x74],       # F5, sort: SELECT
		15 => [0x41, 0x53],       # Y, automatic running: SELECT
		30 => [0x56],             # V, quick save
		43 => [],                 # D, DexNav: it is in the menu
	}

	# Letters typed on a keyboard changed the game's speed.
	def self.keys(button)
		button == 39 && @typing ? [] : KEYS[button]
	end

	def self.typing
		@typing = true
		yield
	ensure
		@typing = false
	end

	def self.run_key?
		Input.press?(Input::B) || Input.pressex?(0x10)
	end

	def self.menu_key?
		Input.triggerex?(0x5A) || Input.triggerex?(0x1B)
	end

	# The game's texts that name a computer's keys, wherever they come from.
	TEXTS = [
		[/You can also press V to quicksave, F to toggle autosave, and S to toggle autorun\./,
		 'You can also press {SELECT} to turn autorun on and off.', 'You can also press V to quicksave, and S to toggle autorun.'],
		[/\(Note: Use Shift or Z to rotate tiles by default\)/, '(Note: use {X} to rotate the tiles.)', nil],
		[/You can press Q and W to turn the view, and T and Y to zoom in and out!/,
		 'You can press {L} and {R} to zoom out and in!', 'You can press Q and W to zoom out and in!'],
		[/\(Q and W to skip through list\)/, '({L} and {R} to skip through the list)', nil],
		[/Press C on a square/, 'Press {A} on a square', nil],
		[/\(Press C\)/, '(Press {A})', nil],
		[/ Don't forget, you can press V to Quicksave!/, '', nil],
	]

	def self.text(message)
		return message unless message.is_a?(String)
		TEXTS.each do |re, phone, pc|
			to = RetrodexControls.keyboard? ? pc : phone
			message = message.sub(re) { RetrodexControls.keys(to) } if to && message.match?(re)
		end
		message
	rescue Exception
		message
	end

	READY = <<~'RUBY'
		# A controller already sends the phone's keys.
		Input::Pad::MAP.clear
		module Input
			class << self
				alias_method :retrodex_button_keys, :buttonToKey
				def buttonToKey(button)
					RetrodexInsurgence.keys(button) || retrodex_button_keys(button)
				end
			end
		end

		def pbUseKeyboardTextEntry?
			RetrodexControls.keyboard?
		end
		class PokemonEntryScene
			alias_method :retrodex_entry, :pbEntry1
			def pbEntry1
				RetrodexInsurgence.typing { retrodex_entry }
			end
		end

		class PokemonControls
			def pbStartScreen
				RetrodexKeysPage.show
			end
		end
		alias retrodex_event_screen pbEventScreen
		def pbEventScreen(scene)
			scene == ButtonEventScene ? RetrodexKeysPage.show : retrodex_event_screen(scene)
		end

		module Kernel
			class << self
				alias_method :retrodex_message_display, :pbMessageDisplay
				def pbMessageDisplay(window, message, *rest, **more, &block)
					retrodex_message_display(window, RetrodexInsurgence.text(message), *rest, **more, &block)
				end
			end
		end
	RUBY

	SCENE_MAP = [
		["  if Input.trigger?(Input::B) && !$game_switches[136]\n", "  if RetrodexInsurgence.menu_key? && !$game_switches[136]\n"],
		["  if Input.trigger?(Input::Y) && $PokemonGlobal.runningShoes\n", "  if Input.trigger?(Input::Y) && $PokemonGlobal.runningShoes && !pbMapInterpreterRunning? && !$game_system.hm7\n"],
	]
	RUN = [
		["return ($game_switches[86] && !Input.press?(Input::A) ||\n       (!$game_switches[86] && Input.press?(Input::A))) &&\n",
		 "return ($game_switches[86] ? !RetrodexInsurgence.run_key? : RetrodexInsurgence.run_key?) &&\n"],
	]
	RUN_PICTURE = [
		["              if ($game_switches[86] && !Input.press?(Input::A)) ||\n                 (!$game_switches[86] && Input.press?(Input::A))\n",
		 "              if $game_switches[86] ? !RetrodexInsurgence.run_key? : RetrodexInsurgence.run_key?\n"],
	]
	PAUSE_MENU = [
		["      if Input.trigger?(Input::B)\n", "      if Input.trigger?(Input::B) || RetrodexInsurgence.menu_key?\n"],
		['_INTL("Dexnav (d)")', '_INTL("DexNav")'],
	]
	# The flight: L and R (T and Y on a keyboard too) for the distance.
	CAMERA = [
		["      if Input.press?(Input::F5)\n        increase_alpha(1)\n      elsif Input.press?(Input::F6)\n        increase_alpha(-1)\n      elsif Input.press?(Input::L)\n        increase_theta(2)\n      elsif Input.press?(Input::R)\n        increase_theta(-2)\n      elsif Input.press?(Input::T) #f7\n        increase_zoom(-5)\n      elsif Input.press?(Input::U) #f8\n",
		 "      if Input.press?(Input::L) || Input.press?(Input::T)\n        increase_zoom(-5) if $game_temp.zoom_sprites > 0.7\n      elsif Input.press?(Input::R) || Input.press?(Input::U)\n"],
	]

	# The DexNav listened to the mouse only. Left and right choose one of its
	# four buttons, A presses it; a mouse or a finger that moves takes it back.
	DEXNAV = [
		["    mousepos=Mouse::getMousePos\n    prefix=", "    mousepos=RetrodexInsurgence.dexnav(@sprites[\"button0\"], Mouse::getMousePos)\n    prefix="],
	] + [["        if Input.releaseex?(Input::LeftMouseKey)\n", "        if RetrodexInsurgence.dexnav_press?\n"]] * 4
	DEXNAV_PLACES = [[231, 290], [378, 290], [430, 290], [482, 290]]

	def self.dexnav(scan, mouse)
		first = @dexnav_mouse.nil?
		moved = mouse && @dexnav_mouse && mouse != @dexnav_mouse
		@dexnav_mouse = mouse
		@dexnav = nil if moved || Input.pressex?(Input::LeftMouseKey)
		step = Input.trigger?(Input::RIGHT) ? 1 : Input.trigger?(Input::LEFT) ? -1 : 0
		if step != 0
			@dexnav = ((@dexnav || 0) + step) % DEXNAV_PLACES.length
		elsif !moved && (mouse.nil? || first || Input.trigger?(Input::C))
			@dexnav ||= 0
		end
		scan.tone = Tone.new(*(@dexnav == 0 ? [50, 50, 50] : [0, 0, 0])) if scan
		@dexnav ? DEXNAV_PLACES[@dexnav] : mouse
	end

	def self.dexnav_press?
		Input.releaseex?(Input::LeftMouseKey) || (@dexnav && Input.trigger?(Input::C))
	end

	def self.back(b)
		RetrodexControls.symbol(b, 430, 2, 28, 28, 'B') if b.width == 512
	end

	PICTURES = {
		'battleMegaEvo' => ->(b) { RetrodexUranium.letter(b, 52, 8, 28, 34, 'X', 32, RetrodexUranium::WHITE) if b.width == 96 },
		'pokedexbg' => lambda do |b|
			RetrodexControls.symbol(b, 146, 346, 28, 28, 'B')
			RetrodexControls.pill(b, 243, 346, 49, 28, 'SELECT', RetrodexControls.keyboard? ? nil : 'SEL')
		end,
		'pokedexSearchbg' => ->(b) { back(b) },
		'pokedexEntry' => ->(b) { back(b) },
		'pokedexNest' => ->(b) { back(b) },
		'pokedexForm' => lambda do |b|
			back(b)
			RetrodexControls.symbol(b, 440, 316, 28, 28, 'A')
		end,
		'dexnav_map' => ->(b) { RetrodexControls.symbol(b, 184, 12, 28, 28, 'A') },
		'namingControls' => ->(b) { RetrodexGSVitro.draw_naming(b) },
		'Voltorb Flip/boardbg' => RetrodexUranium::PICTURES['Voltorb Flip/boardbg'],
	}
	TITLE_PICTURE = %r{(\A|[/\\])Graphics[/\\]Titles[/\\]start(\.png)?\z}i

	# The game looks for its eight "reached" files (the title's pictures) at every
	# frame of every map: looked for once here, and again only when it writes one.
	MARKERS = <<~'RUBY'
		$retrodex_markers = {}
		alias retrodex_marker_exists pbReachedMarkerExists?
		def pbReachedMarkerExists?(n)
			$retrodex_markers.fetch(n) { $retrodex_markers[n] = retrodex_marker_exists(n) }
		end
		alias retrodex_marker_path pbReachedMarker
		def pbReachedMarker(n)
			path = retrodex_marker_path(n)
			$retrodex_markers.delete(n)
			path
		end
	RUBY

	# Mistakes of the game itself: names written wrong, which stopped the action
	# with an error. In battle...
	MOVES = [
		["      if opponent.canConfuse?(false)\n", "      if opponent.pbCanConfuse?(attacker,false)\n"],
		["      attacker.effects[PBEffects::Attract]=user.index\n      pbDisplay(", "      attacker.effects[PBEffects::Attract]=opponent.index\n      @battle.pbDisplay("],
		["    return super(id,attacker,opponent,showanimation) # Environment-specific anim\n", "    return super(id,attacker,opponent) # Environment-specific anim\n"],
		["      return super(getConst(PBMoves,:GRASSPLEDGE),attacker,opponent,hitnum,alltargets,showanimation)\n", "      return super(getConst(PBMoves,:GRASSPLEDGE),attacker,opponent)\n"],
		# Angel Wings: the type it gives does not exist in the game's data.
		["    attacker.type1=PBTypes::WEAK\n    attacker.type2=PBTypes::WEAK\n", "    attacker.type1=attacker.type2=PBTypes::WEAK if PBTypes.const_defined?(:WEAK)\n"],
	]
	CALL = [["      @battle.pbCommonAnimation(\"StatUp\",attacker,nil)\n      pbDisplay(_INTL(\"Its accuracy rose!\"))", "      pbCommonAnimation(\"StatUp\",@battlers[index],nil)\n      pbDisplay(_INTL(\"Its accuracy rose!\"))"]]
	AI = [["      case atype\n", "      case movetype\n"]]
	EGG = [["(\"{1} hatched from the Egg!\",speciesname)", "(\"{1} hatched from the Egg!\",PBSpecies.getName(pokemon.species))"]]

	# ... and in the commands of the maps: the shop of map 601, the scroll that
	# Meloetta's puzzle takes back, the legendary Pokemon of the clouds.
	EVENTS = [
		[':SNOREBALL:,', ':SNOREBALL,'],
		[/:\s+(?=[A-Z])/, ':'],
		[/\n(?=\s*,)/, ''],
		[/\A(pbPokemonMart\(\[[^\]]*),\s*\z/m, '\\1])'],
		['PBItems::MYSTERIOUSCROLL', 'PBItems::MYSTERIOUSSCROLL'],
		['PBSpecies::YVETAL', 'PBSpecies::YVELTAL'],
	]

	# Conditions written as a script ("s:tsOn?("A")"): the game read them again
	# from the text for each of the 338 events of the flight, at every frame.
	CONDITION = [["      return eval($~.post_match)\n", "      return RetrodexInsurgence.condition(self, $~.post_match)\n"]]

	def self.condition(owner, code)
		read = ((@conditions ||= {})[owner.class] ||= {})
		owner.instance_exec(&(read[code] ||= eval("proc { #{code}\n}", TOPLEVEL_BINDING)))
	end

	# In the flight an event asks at every frame to look at all the others again:
	# every 10 frames is enough, what really changes asks for it by itself.
	FLIGHT = /move_speed=\$game_player\.move_speed\s+\$game_map\.need_refresh=true/

	def self.again?
		@again = @again.to_i + 1
		@again % 10 == 1
	end

	def self.event(script)
		return script unless script.is_a?(String)
		return script.sub('need_refresh=true', 'need_refresh=true if RetrodexInsurgence.again?') if script =~ FLIGHT
		return script unless script =~ /SNOREBALL:|MYSTERIOUSCROLL|YVETAL/
		EVENTS.inject(script) { |s, (from, to)| s.gsub(from, to) }
	end

	EVENT_SCRIPTS = <<~'RUBY'
		class Interpreter
			unless method_defined?(:retrodex_insurgence_script)
				alias retrodex_insurgence_script pbExecuteScript
				def pbExecuteScript(script)
					retrodex_insurgence_script(RetrodexInsurgence.event(script))
				end
			end
		end
	RUBY

	# When all the game's scripts are read, just before its start.
	def self.ready
		{ 'files looked for once' => MARKERS, 'commands of the maps' => EVENT_SCRIPTS, 'phone buttons' => READY }.each do |what, code|
			eval(code, TOPLEVEL_BINDING)
			RetrodexSource.log("Insurgence: #{what}: ready")
		rescue Exception => e
			RetrodexSource.log("Insurgence: #{what} not set: #{e.class}: #{e.message}")
		end
		RetrodexHM7.install
	rescue Exception => e
		RetrodexSource.log("Insurgence: maps in perspective not set: #{e.class}: #{e.message}")
	end

	def self.run
		return unless game?
		# The name of the place under the player, read from the disk at every frame
		# of the flight (80 thousandths of a second each time on a fast computer).
		RetrodexSource.patch_script('Scene_Map', 'Insurgence: names of the places kept', [
			["        map = pbLoadRxData(\"Data/MapInfos\")\n        return \"\" if !map\n        $tempMap=", "        map = (@retrodex_places ||= pbLoadRxData(\"Data/MapInfos\"))\n        return \"\" if !map\n        $tempMap="],
			["  if File::exists?(\".boob.txt\")\n    File.delete(\".boob.txt\")\n  end\n", ''],
			["  if File::exists?(\"Graphics/Icons/icon10b.txt\")\n", "  if (@retrodex_mark ||= [File::exists?(\"Graphics/Icons/icon10b.txt\")])[0]\n"],
		])
		RetrodexSource.patch_script('Scene_Map', 'Insurgence: X/START menu', SCENE_MAP)
		RetrodexSource.patch_script('Walk_Run', 'Insurgence: hold B to run', RUN)
		RetrodexSource.patch_script('Sprite_Character', 'Insurgence: hold B to run (picture)', RUN_PICTURE)
		RetrodexSource.patch_script('PokemonPauseMenu', 'Insurgence: X/START close the menu', PAUSE_MENU)
		RetrodexSource.patch_script('DEMO : TEST CAMERA MOVES', 'Insurgence: L and R in the flight', CAMERA)
		RetrodexSource.patch_script('DexNav', 'Insurgence: DexNav without a mouse', DEXNAV)
		RetrodexSource.patch_script('PokeBattle_MoveEffects', 'Insurgence: moves that stopped with an error', MOVES)
		RetrodexSource.patch_script('PokeBattle_Battle', 'Insurgence: calling the Pokemon', CALL)
		RetrodexSource.patch_script('PokeBattle_AI', 'Insurgence: Ring Target', AI)
		RetrodexSource.patch_script('PokemonDayCare', 'Insurgence: egg', EGG)
		RetrodexSource.patch_script('Game_Event_', 'Insurgence: conditions of the events read once', CONDITION)
		RetrodexSource.patch_script('Game_CommonEvent', 'Insurgence: conditions of the common events read once', CONDITION)
		PICTURES.each do |name, draw|
			RetrodexControls.modify_picture(%r{(\A|[/\\])Graphics[/\\]Pictures[/\\]#{name.split('/').join('[/\\\\]')}(\.png)?\z}i, &draw)
		end
		RetrodexControls.replace_picture(TITLE_PICTURE, 512, 20) { |b| RetrodexGSVitro.draw_title(b, true) }
		RetrodexSource.patch_script('Main', 'Insurgence: start', [["def pbCallTitle #:nodoc:\n", "RetrodexInsurgence.ready\ndef pbCallTitle #:nodoc:\n"]])
	rescue Exception => e
		RetrodexSource.log("Insurgence changes not set: #{e.class}: #{e.message}")
	end
end
# <<< retrodex-insurgence

# >>> retrodex-solar (tested by modules/retrodex-engine/test/retrodex_games_test.rb)
# Pokemon Solar Light & Lunar Dark 1.0.1 (Essentials 17.2, scripts in
# Game.rgssad). Its Input reads the keyboard itself, and three of the phone's
# buttons sent keys it does not know or uses for something else (R was the menu
# key again, Y did nothing, so registered items could not be used). Phone
# buttons like the other games: X/START open the menu, B runs when held, Y and
# SELECT use the registered items, L and R turn pages. The controls page, the
# title, the letter grid, the pictures and the texts that name PC keys show the
# phone buttons. Then the errors of the game itself. Game files untouched.
module RetrodexSolar
	ROWS = {
		'it' => [
			[:dpad, 'Muoviti e scorri gli elenchi'],
			['A', 'Interagisci e conferma'],
			['B', 'Indietro. Tienilo premuto per correre'],
			['X', 'Apri il menu (anche START). In lotta: Megaevoluzione'],
			['Y', 'Usa gli oggetti registrati'],
			['L', 'Pagina su negli elenchi. PC: Box precedente'],
			['R', "Pagina gi\u00f9 negli elenchi. PC: Box successivo"],
			['SELECT', 'Usa gli oggetti registrati'],
		],
		'en' => [
			[:dpad, 'Move and scroll through lists'],
			['A', 'Interact and confirm'],
			['B', 'Back. Hold it to run'],
			['X', 'Open the menu (START too). In battle: Mega Evolution'],
			['Y', 'Use the registered items'],
			['L', 'Page up in lists. PC: previous Box'],
			['R', 'Page down in lists. PC: next Box'],
			['SELECT', 'Use the registered items'],
		],
		'es' => [
			[:dpad, "Mu\u00e9vete y recorre las listas"],
			['A', "Interact\u00faa y confirma"],
			['B', "Atr\u00e1s. Mantenlo pulsado para correr"],
			['X', "Abre el men\u00fa (tambi\u00e9n START). En combate: Megaevoluci\u00f3n"],
			['Y', 'Usa los objetos registrados'],
			['L', "P\u00e1gina arriba en las listas. PC: Caja anterior"],
			['R', "P\u00e1gina abajo en las listas. PC: Caja siguiente"],
			['SELECT', 'Usa los objetos registrados'],
		],
		'fr' => [
			[:dpad, "D\u00e9place-toi et parcours les listes"],
			['A', 'Interagis et confirme'],
			['B', 'Retour. Maintiens-le pour courir'],
			['X', "Ouvre le menu (START aussi). En combat : M\u00e9ga-\u00e9volution"],
			['Y', "Utilise les objets enregistr\u00e9s"],
			['L', "Page pr\u00e9c\u00e9dente. PC : Bo\u00eete pr\u00e9c\u00e9dente"],
			['R', "Page suivante. PC : Bo\u00eete suivante"],
			['SELECT', "Utilise les objets enregistr\u00e9s"],
		],
	}
	TITLE_PICTURE = %r{(\A|[/\\])Graphics[/\\]Titles[/\\]pokestart(\.png)?\z}i
	NAMING_PICTURE = %r{(\A|[/\\])Graphics[/\\]Pictures[/\\]Naming[/\\]overlay_controls(\.png)?\z}i
	FLIP_PICTURE = %r{(\A|[/\\])Graphics[/\\]Pictures[/\\]Voltorb Flip[/\\]boardbg(\.png)?\z}i
	# Letter grid: "F KEY" over the tabs, "X KEY" and "Z KEY" over BACK and OK.
	NAMING_LABELS = [[28, 4, 196, 14, 'Y'], [294, 4, 80, 14, 'B'], [376, 4, 80, 14, 'X']]

	# The keys the phone's buttons send: X is Z, Y is D, L is Q, R is W, SELECT is A.
	KEYS = [
		['when Input::A;     return [0x5A,0x57,0x59,0x10]', 'when Input::A;     return [0x5A,0x59,0x10]'],
		['when Input::L;     return [0x41,0x51,0x21]', 'when Input::L;     return [0x51,0x21]'],
		['when Input::R;     return [0x53,0x22]', 'when Input::R;     return [0x57,0x53,0x22]'],
		['when Input::F5;    return [0x46,0x74,0x09]', 'when Input::F5;    return [0x46,0x74,0x09,0x44,0x41]'],
	]
	SCENE_MAP = [
		["    if Input.trigger?(Input::B)\n      unless pbMapInterpreterRunning? or $game_system.menu_disabled or $game_player.moving?\n        $game_temp.menu_calling = true",
		 "    if Input.trigger?(Input::A)\n      unless pbMapInterpreterRunning? or $game_system.menu_disabled or $game_player.moving?\n        $game_temp.menu_calling = true"],
		["    if Input.trigger?(Input::A)\n      if !pbMapInterpreterRunning? && $PokemonGlobal && $PokemonSystem && $PokemonSystem.runstyle==1",
		 "    if false\n      if !pbMapInterpreterRunning? && $PokemonGlobal && $PokemonSystem && $PokemonSystem.runstyle==1"],
	]
	RUN = [
		['input = ($PokemonSystem.runstyle==1) ? ($PokemonGlobal && $PokemonGlobal.runtoggle) : Input.press?(Input::A)',
		 'input = Input.press?(Input::B)'],
	]
	HELP = <<~'RUBY'
		class ButtonEventScene < EventScene
		  def initialize(viewport=nil)
		    super
		    Graphics.freeze
		    addImage(0,0,"Graphics/Pictures/helpbg")
		    pictureWait
		    Graphics.transition(20)
		    onCTrigger.set(method(:pbOnScreen1))
		    onBTrigger.set(method(:pbOnScreen1))
		  end

		  def pbOnScreen1(scene,args)
		    Graphics.freeze
		    scene.dispose
		    Graphics.transition(20)
		  end
		end
	RUBY

	# Errors of the game itself, on the PC too: each of these stopped the game
	# or the battle's turn with an error message.
	BUGS = [
		# Guard Spec. used in battle.
		['PItem_ItemEffects', [['if !scene.pbIsOpposing?(attacker.index)', 'if !battler.battle.pbIsOpposing?(battler.index)']]],
		# Its own error window expects RPG Maker's names in the trace and failed
		# here, hiding what went wrong: the engine's window shows it.
		['Marin Scripting Utilities', [["  trace = ex.backtrace || caller\n  script_id =", "  raise ex\n  trace = ex.backtrace || caller\n  script_id ="],
			# It looks at every new $scene. "break" ended this proc in Ruby 1.8;
			# now it is an error, which stopped the game when $scene became nil.
			["trace_var(:$scene, proc do |object|\n  break unless object\n", "trace_var(:$scene, proc do |object|\n  next unless object\n"]]],
		# Deleting a Pokemon from the storage by box and place.
		['Pokemon_Storage', [['getCurrentStorage.pbDelete(pkmn)', 'getCurrentStorage.pbDelete(box,index)']]],
		# Summary of a Pokemon met in a place without a name.
		['PScreen_Summary', [['mapname = INTL(', 'mapname = _INTL('], ['mapname = INTL(', 'mapname = _INTL(']]],
	]
	BERRY = [/\bWACCANBERRY\b/, 'WACANBERRY']

	def self.game?
		RetrodexControls.game_title =~ /\APok[e\u00e9]mon Solar Light & Lunar Dark\b/i ? true : false
	end

	# The berry written with one C too many: picking it up stopped the event.
	def self.fix_list(list)
		list.each do |c|
			c.parameters.each_with_index do |v, i|
				c.parameters[i] = v.gsub(*BERRY) if v.is_a?(String) && v.b.include?('WACCANBERRY')
			end
		end
	end

	def self.draw_naming(b)
		return unless b.width == 480 && b.height == 206
		NAMING_LABELS.each do |x, y, w, h, label|
			b.fill_rect(x, y, w, h, b.get_pixel(x + 1, y + 1))
			b.font.bold = true rescue nil
			b.font.size = 14
			b.font.color = Color.new(248, 248, 240)
			b.draw_text(x, y + RetrodexControls.ink_offset(b, h), w, h, RetrodexControls.label(label), 1)
		end
	end

	def self.run
		return unless game?
		patch = RetrodexSource.method(:patch_script)
		patch.call('PSystem_Controls', 'Solar Light: phone buttons', KEYS)
		patch.call('Scene_Map', 'Solar Light: X/START menu', SCENE_MAP)
		patch.call('Game_Player_Visuals', 'Solar Light: hold B to run', RUN)
		patch.call('Scene_Controls', 'Solar Light: phone controls page', replace: HELP)
		BUGS.each { |name, changes| patch.call(name, "Solar Light: errors of #{name}", changes) }
		RetrodexSource.on_load_data(/Map239\.rxdata\z/i) { |map| RetrodexSource.each_list(map) { |list| fix_list(list) } }
		RetrodexControls.replace_picture(RetrodexPokeZ::HELP_PICTURE, 512, 384) { |b| RetrodexControls.draw_page(b, RetrodexControls.pick(ROWS), :continue) }
		RetrodexControls.replace_picture(TITLE_PICTURE, 178, 18) { |b| RetrodexGSVitro.draw_title(b) }
		RetrodexControls.modify_picture(NAMING_PICTURE) { |b| draw_naming(b) }
		RetrodexControls.modify_picture(FLIP_PICTURE) { |b| RetrodexUranium::PICTURES['Voltorb Flip/boardbg'].call(b) }
		RetrodexSource.log('Solar Light: phone buttons ready')
	rescue Exception => e
		RetrodexSource.log("Solar Light changes not set: #{e.class}: #{e.message}")
	end
end
# <<< retrodex-solar

# >>> retrodex-africanvs (tested by modules/retrodex-engine/test/retrodex_games_test.rb)
# Pokemon Africanvs Definitive Edition (Essentials 16 BES-T, Spanish and English).
# Phone buttons like the other games: X/START menu (was B), B runs when held
# (was Z), SELECT registered item (was F5), Y turbo (was Alt), R who follows you
# (was Ctrl). The lighthouse's arm wrestling asks for five keys, one of them (S)
# with no phone button: its pictures show the phone's. Then the game's own
# errors, each of which stopped it with a message on the PC too. Game files
# untouched.
module RetrodexAfricanvs
	ROWS = {
		'it' => [
			[:dpad, 'Muoviti e scorri gli elenchi'],
			['A', 'Interagisci e conferma (anche i testi)'],
			['B', 'Indietro. Tienilo premuto per correre'],
			['X', 'Apri il menu (anche START). In lotta: Mega'],
			['Y', 'Turbo: accelera il gioco'],
			['L', 'Pagina su negli elenchi'],
			['R', "Pagina gi\u00f9. Sulla mappa: chi ti segue"],
			['SELECT', "Strumento registrato. Pok\u00e9dex: cerca"],
		],
		'en' => [
			[:dpad, 'Move and scroll through lists'],
			['A', 'Interact and confirm (typed text too)'],
			['B', 'Back. Hold it to run'],
			['X', 'Open the menu (START too). In battle: Mega'],
			['Y', 'Turbo: speed up the game'],
			['L', 'Page up in lists'],
			['R', 'Page down. On the map: who follows you'],
			['SELECT', "Registered item. Pok\u00e9dex: search"],
		],
		'es' => [
			[:dpad, "Mu\u00e9vete y recorre las listas"],
			['A', "Interact\u00faa y confirma (textos tambi\u00e9n)"],
			['B', "Atr\u00e1s. Mantenlo pulsado para correr"],
			['X', "Abre el men\u00fa (tambi\u00e9n START). Combate: Mega"],
			['Y', 'Turbo: acelera el juego'],
			['L', "P\u00e1gina arriba en las listas"],
			['R', "P\u00e1gina abajo. En el mapa: qui\u00e9n te sigue"],
			['SELECT', "Objeto registrado. Pok\u00e9dex: buscar"],
		],
		'fr' => [
			[:dpad, "D\u00e9place-toi et parcours les listes"],
			['A', 'Interagis et confirme (textes aussi)'],
			['B', 'Retour. Maintiens-le pour courir'],
			['X', "Ouvre le menu (START aussi). Combat : M\u00e9ga"],
			['Y', "Turbo : acc\u00e9l\u00e8re le jeu"],
			['L', "Page pr\u00e9c\u00e9dente dans les listes"],
			['R', 'Page suivante. Sur la carte : qui te suit'],
			['SELECT', "Objet enregistr\u00e9. Pok\u00e9dex : chercher"],
		],
	}

	WRESTLING_MAP = 59
	WRESTLING = [289, 290]
	# Its puzzle reads A (phone SELECT) to go back to the entrance.
	RETURN_MAP = 258

	def self.wrestling?
		return false unless $game_map && $game_map.map_id == WRESTLING_MAP && $game_switches
		WRESTLING.any? { |n| $game_switches[n] }
	rescue StandardError
		false
	end

	# F5: SELECT too, unless the map itself asks for it.
	def self.item_keys
		return [0x74] if wrestling? || ($game_map && $game_map.map_id == RETURN_MAP)
		[0x74, 0x41]
	rescue StandardError
		[0x74, 0x41]
	end

	CONTROLS = [
		["      return [0x74] # F5\n", "      return RetrodexAfricanvs.item_keys # F5\n"],
		["      return [0x53] # S\n", "      return [0x53,0x44] # S, phone Y\n"],
	]
	TURBO_KEY = [["    if trigger?(Input::ALT)\n", "    if trigger?(Input::ALT) && !RetrodexAfricanvs.wrestling?\n"]]
	SCENE_MAP = [
		["    if Input.trigger?(Input::B)\n      unless pbMapInterpreterRunning? or $game_system.menu_disabled",
		 "    if Input.trigger?(Input::A)\n      unless pbMapInterpreterRunning? or $game_system.menu_disabled"],
		["    if Input.trigger?(Input::A)\n      if !pbMapInterpreterRunning? && $PokemonGlobal && $PokemonSystem",
		 "    if Input.trigger?(Input::B)\n      if !pbMapInterpreterRunning? && $PokemonGlobal && $PokemonSystem"],
	]
	RUN = [['$PokemonGlobal.runtoggle) : Input.press?(Input::A)', '$PokemonGlobal.runtoggle) : Input.press?(Input::B)']]
	FOLLOWER = [['if Input.trigger?(CAMBIAR_POKE) &&', 'if (Input.trigger?(CAMBIAR_POKE) || Input.trigger?(Input::R)) &&']]
	MENU = [["    elsif Input.trigger?(Input::B)\n      pbEndScene\n", "    elsif Input.trigger?(Input::B) || Input.trigger?(Input::A)\n      pbEndScene\n"]]
	# The turbo's picture was loaded again at every frame.
	TURBO = [
		["      @button.bitmap = Bitmap.new(bitmap_path)\n",
		 "      if !@button.bitmap || @retrodex_turbo != bitmap_path\n        @button.bitmap = Bitmap.new(bitmap_path)\n        @retrodex_turbo = bitmap_path\n      end\n"],
	]

	# Luka's title screen: when its music ended the game was reset, which loads
	# all its scripts again in the same Ruby. They are not made for that (the
	# game stopped with an error): the title stays and its music goes on.
	TITLE = [["RESTART_TITLE = true\n", "RESTART_TITLE = false\n"]]

	BUGS = [
		['pantalla de titulo luka', TITLE],
		# Random mode: its moves, with a name that Ruby 1.8 looked for outside too.
		['Random pokes', [['rand(PBMoves::PBMoves.maxValue', 'rand(PBMoves.maxValue']] * 4],
		# Ruby 1.8's size of a text was in bytes: today's is in letters.
		['Ruby Utilities', [["  def bytesize\n    return self.size\n  end\n", '']]],
		['Luka Scripting Utilities', [["  def bytesize\n    return self.size\n  end\n", '']]],
		# Water Bubble curing a burn.
		['PokeBattle_Battler', [["pbThis,PBAbilities.getName(user.ability))) if showMessages\n    end\n    if !(user.hasWorkingAbility(:SHEERFORCE)", "pbThis,PBAbilities.getName(user.ability)))\n    end\n    if !(user.hasWorkingAbility(:SHEERFORCE)"]]],
		# Minior's shell against sleep; Contrary.
		['PokeBattle_BattlerEffects', [
			["en un estado de letargo!\",pbThis))\n      return false\n    end\n    if self.hasWorkingAbility(:SHIELDSDOWN) &&\n      isConst?(self.species,PBSpecies,:MINIOR) &&  self.form==0\n",
			 "en un estado de letargo!\",pbThis))\n      return false\n    end\n    if self.hasWorkingAbility(:SHIELDSDOWN) &&\n      isConst?(self.species,PBSpecies,:MINIOR) &&  self.form==0\n      showMessages=true\n"],
			['PBAbilities.getName(self.ability))) if upanim', 'PBAbilities.getName(self.ability)))'],
			['PBAbilities.getName(self.ability))) if downanim', 'PBAbilities.getName(self.ability)))'],
		]],
		# Chatter, Wake-Up Slap on a Komala, Topsy-Turvy.
		['PokeBattle_MoveEffects', [
			["    if attacker.pokemon && attacker.pokemon.chatter\n      return attacker.pokemon.chatter.intensity*10/127\n    end\n", ''],
			['isConst(opponent.species,PBSpecies,:KOMALA)', 'isConst?(opponent.species,PBSpecies,:KOMALA)'],
			['pbShowAnimation(@id,attacker,opponent,hitnum,alltargets,showanimation) if !didsomething', 'pbShowAnimation(@id,attacker,opponent,hitnum,alltargets,showanimation)'],
		]],
		# Running from a battle that does not allow it.
		['PokeBattle_Battle', [['!pbIsOpposing?(idsPokemon)', '!pbIsOpposing?(idxPokemon)']]],
		['PItem_ItemEffects', [['scene.pbIsOpposing?(attacker.index)', 'battler.battle.pbIsOpposing?(battler.index)']]],
		['PScreen_Storage', [['getCurrentStorage.pbDelete(pkmn)', 'getCurrentStorage.pbDelete(box,index)']]],
		# Flash: the badge it asks for has no number in this game, an error. The game
		# has no dark maps, so the move always answers that it can't be used here.
		['PField_HiddenMoves', [["   if !$DEBUG &&\n      !(HIDDENMOVESCOUNTBADGES ? $Trainer.numbadges>=BADGEFORFLASH : $Trainer.badges[BADGEFORFLASH])\n", "   if false\n"]]],
		# Lines left from the tests of the game.
		['PField_BerryPlants', [
			["p \"here\",berryData,@oldstage if Input.trigger?(Input::CTRL)\n", "\n"],
			["p berryData if Input.trigger?(Input::CTRL)\n", "\n"],
		]],
	]

	# A saved game keeps a copy of its map, with the tileset's rules of that day.
	# An update of the game changed them and kept its magic number, so the copy
	# was used as it was: in Tarento (map 199) a soldier could not take his step
	# and the scene waited for ever, and a waterfall was drawn in place of the
	# flowers (black squares in the grass). Only what comes from the tileset and
	# no event changes: fog, panorama and battle background stay as saved.
	LOAD = [["$MapFactory.setMapChanged($game_map.map_id)\n", "RetrodexAfricanvs.refresh_tilesets($MapFactory); $MapFactory.setMapChanged($game_map.map_id)\n"]]
	TILESET_FIELDS = %w[tileset_name autotile_names passages priorities terrain_tags]

	def self.refresh_tilesets(factory)
		factory.maps.each do |map|
			id = map.instance_variable_get(:@map)&.tileset_id
			tileset = id && $data_tilesets && $data_tilesets[id]
			next unless tileset
			TILESET_FIELDS.each { |f| map.instance_variable_set("@#{f}", tileset.public_send(f)) }
		end
	rescue StandardError => e
		RetrodexSource.log("Africanvs: saved map left as it is: #{e.class}: #{e.message}")
	end

	# One notice of the achievements is written in Spanish for every language.
	UNLOCKED = [["setLogro(5, 3)\n        pbSEPlay(\"MiningAllFound\")\n        Kernel.pbMessage(", "setLogro(5, 3)\n        pbSEPlay(\"MiningAllFound\")\n        Kernel.pbMessage(RetrodexAfricanvs.unlocked || "]]

	def self.unlocked
		{ 1 => 'Achievement unlocked!', 2 => 'Obiettivo sbloccato!' }[$PokemonSystem.language]
	rescue StandardError
		nil
	end

	# Music named with accents or spaces its file does not have.
	MUSIC = {
		"Preparaci\u00f3n" => 'Preparacion',
		"asesinato de Julio C\u00e9sar" => 'asesinato de Julio Cesar',
		'pax romana' => 'pax-romana',
	}

	def self.fix_audio(audio)
		return unless audio.respond_to?(:name) && audio.name.is_a?(String)
		name = MUSIC[audio.name.dup.force_encoding(Encoding::UTF_8)]
		audio.name = name if name
	end

	# The author's hall of fame is another function: this call (a corner of
	# map 167) only stopped the game.
	def self.fix_list(list)
		list.each { |c| fix_audio(c.parameters[0]) if c.code == 241 }
		list.reject! { |c| c.code == 355 && c.parameters[0].to_s.strip == 'SalonDeFama.registrar' }
	end

	def self.fix_map(map)
		fix_audio(map.bgm)
		RetrodexSource.each_list(map) { |list| fix_list(list) }
	end

	KEY_INK = Color.new(80, 96, 48)
	PHONE_KEYS = { 'Tecla1' => 'X', 'Tecla2' => 'Y', 'Tecla3' => 'SELECT', 'Tecla4' => 'L', 'Tecla5' => 'A' }

	# The key of the arm wrestling: the phone's button on the same key.
	def self.draw_key(b, name)
		b.fill_rect(236, 268, 38, 40, b.get_pixel(238, 288))
		return RetrodexControls.pill(b, 216, 272, 80, 32, name) if name.length > 1
		b.font.bold = true rescue nil
		b.font.size = 36
		b.font.color = KEY_INK
		b.draw_text(232, 268 + RetrodexControls.ink_offset(b, 40), 46, 40, name, 1)
	end

	# Chariots: the key that leaves each of the four pages.
	def self.draw_tutorial(b)
		4.times do |i|
			x = i * 512 + 208
			b.fill_rect(x, 334, 34, 28, b.get_pixel(x + 30, 350))
			RetrodexUranium.letter(b, x + 4, 334, 26, 28, 'B', 26, Color.new(120, 120, 104))
		end
	end

	# The town map: the disc with the key that closes it.
	def self.draw_map(b)
		b.fill_rect(414, 5, 16, 18, Color.new(248, 248, 248))
		b.fill_rect(412, 8, 20, 12, Color.new(248, 248, 248))
		b.font.name = 'Power Red and Green' rescue nil
		b.font.bold = true rescue nil
		b.font.size = 24
		b.font.color = Color.new(32, 48, 152)
		b.draw_text(407, 2 + RetrodexControls.ink_offset(b, 24), 30, 24, 'B', 1)
	end

	GOLD = Color.new(248, 200, 72)
	BROWN = Color.new(104, 64, 24)
	def self.draw_start(b)
		b.clear
		b.font.name = 'Power Red and Green' rescue nil
		b.font.size = 32
		text = RetrodexControls.press
		y = RetrodexControls.ink_offset(b, b.height)
		b.font.color = BROWN
		b.draw_text(2, y + 2, b.width, b.height, text, 1)
		b.font.color = GOLD
		b.draw_text(0, y, b.width, b.height, text, 1)
	end

	PICTURES = {
		'Pictures/battleMegaEvo' => ->(b) { RetrodexUranium.letter(b, 57, 13, 18, 27, 'X', 28, Color.new(248, 248, 248), Color.new(0, 0, 0)) },
		'Pictures/Cuadrigas/tutorial' => ->(b) { draw_tutorial(b) },
		'Pictures/Cuadrigas/tutorial_eng' => ->(b) { draw_tutorial(b) },
		'Pictures/Voltorb Flip/boardbg' => RetrodexUranium::PICTURES['Voltorb Flip/boardbg'],
		'Pictures/mapbg' => ->(b) { draw_map(b) },
		'Pictures/mapbg_eng' => ->(b) { draw_map(b) },
		'Pictures/namingControls' => ->(b) { RetrodexGSVitro.draw_naming(b) },
		'Pictures/namingControls_eng' => ->(b) { RetrodexGSVitro.draw_naming(b) },
		'Pictures/eng/namingControls_eng' => ->(b) { RetrodexGSVitro.draw_naming(b) },
	}
	PHONE_KEYS.each { |file, name| PICTURES["Pictures/#{file}"] = ->(b) { draw_key(b, name) } }

	def self.picture(name)
		%r{(\A|[/\\])Graphics[/\\]#{name.split('/').map { |n| Regexp.escape(n) }.join('[/\\\\]')}(\.png)?\z}i
	end

	def self.game?
		RetrodexControls.game_title =~ /\APok[e\u00e9]mon Africanvs\b/i ? true : false
	end

	def self.run
		return unless game?
		$RETRODEX_Y_IS_ALT = true
		patch = RetrodexSource.method(:patch_script)
		patch.call('PSystem_Controls', 'Africanvs: phone buttons', CONTROLS)
		patch.call('PSystem_System', 'Africanvs: no turbo while arm wrestling', TURBO_KEY)
		patch.call('Scene_Map', 'Africanvs: X/START menu', SCENE_MAP)
		patch.call('Walk_Run', 'Africanvs: hold B to run', RUN)
		patch.call('PokemonFollow', 'Africanvs: R changes who follows', FOLLOWER)
		patch.call('Menu bezier', 'Africanvs: X/START close the menu', MENU)
		patch.call('Turbo', 'Africanvs: one picture of the turbo', TURBO)
		patch.call('PScreen_Load', 'Africanvs: saved map with the tileset of today', LOAD)
		patch.call('Pokemon_Evolution', 'Africanvs: achievement notice in the language played', UNLOCKED)
		BUGS.each { |name, changes| patch.call(name, "Africanvs: errors of #{name}", changes) }
		RetrodexSource.on_load_data(/Map\d+\.rxdata\z/i) { |map| fix_map(map) }
		PICTURES.each { |name, draw| RetrodexControls.modify_picture(picture(name)) { |b| draw.call(b) unless RetrodexControls.keyboard? } }
		%w[pokestart pokestart_eng].each { |name| RetrodexControls.modify_picture(picture("Titles/#{name}")) { |b| draw_start(b) } }
		RetrodexSource.log('Africanvs: phone buttons ready')
	rescue Exception => e
		RetrodexSource.log("Africanvs changes not set: #{e.class}: #{e.message}")
	end
end
# <<< retrodex-africanvs

# >>> retrodex-gadir (tested by modules/retrodex-engine/test/retrodex_games_test.rb)
# Pokemon Gadir Deluxe (Essentials 16, English and Spanish). It closed as soon as
# it started: one line today's Ruby refuses in the battle's statistics.
# Phone buttons like the other games: X/START menu (was B), B runs when held
# (was Z), SELECT registered item (was F5), Y turbo (was Alt). The pause menu has
# its own shortcuts on F5, F6, F7, F9 and Z: SELECT, L, R, Y and X, and says so.
# Game files untouched.
module RetrodexGadir
	ROWS = {
		'it' => [
			[:dpad, 'Muoviti e scorri gli elenchi'],
			['A', 'Interagisci e conferma (anche i testi)'],
			['B', 'Indietro. Tienilo premuto per correre'],
			['X', 'Menu (anche START). In lotta: Mega, info'],
			['Y', 'Turbo. Nel menu: Agenda'],
			['L', 'Pagina su. Nel menu: Volo'],
			['R', "Pagina gi\u00f9. Nel menu: Medaglie"],
			['SELECT', 'Strumento registrato. Nel menu: Med Kit'],
		],
		'en' => [
			[:dpad, 'Move and scroll through lists'],
			['A', 'Interact and confirm (typed text too)'],
			['B', 'Back. Hold it to run'],
			['X', 'Menu (START too). In battle: Mega, info'],
			['Y', 'Turbo. In the menu: Agenda'],
			['L', 'Page up. In the menu: Fly'],
			['R', 'Page down. In the menu: Medals'],
			['SELECT', 'Registered item. In the menu: Med Kit'],
		],
		'es' => [
			[:dpad, "Mu\u00e9vete y recorre las listas"],
			['A', "Interact\u00faa y confirma (textos tambi\u00e9n)"],
			['B', "Atr\u00e1s. Mantenlo pulsado para correr"],
			['X', "Men\u00fa (tambi\u00e9n START). Combate: Mega, info"],
			['Y', "Turbo. En el men\u00fa: Agenda"],
			['L', "P\u00e1gina arriba. En el men\u00fa: Vuelo"],
			['R', "P\u00e1gina abajo. En el men\u00fa: Medallas"],
			['SELECT', "Objeto registrado. En el men\u00fa: Med Kit"],
		],
		'fr' => [
			[:dpad, "D\u00e9place-toi et parcours les listes"],
			['A', 'Interagis et confirme (textes aussi)'],
			['B', 'Retour. Maintiens-le pour courir'],
			['X', "Menu (START aussi). Combat : M\u00e9ga, infos"],
			['Y', 'Turbo. Dans le menu : Agenda'],
			['L', "Page pr\u00e9c\u00e9dente. Dans le menu : Vol"],
			['R', "Page suivante. Dans le menu : M\u00e9dailles"],
			['SELECT', "Objet enregistr\u00e9. Dans le menu : Med Kit"],
		],
	}

	# F5 is SELECT too, in each place that asks for it: the game has a table of
	# keys, but on this engine it reads the engine's own keys and never the table.
	SELECT = [['Input.trigger?(Input::F5)', '(Input.trigger?(Input::F5) || Input.trigger?(Input::X))']]
	SELECT_SCRIPTS = ['Game_System', 'TextEntry', 'Scene_Map', 'PScreen_PauseMenu', 'PScreen_Pokedex', 'DEX Mejora']
	# Phone Y is the turbo, but in the menus it is the Agenda and the Pokedex's search.
	TURBO_KEY = [['if $CanToggle && Input.trigger?(Input::ALT)', 'if $CanToggle && RetrodexGadir.turbo_key?']]
	MENU = [
		['if Input.trigger?(Input::F6)', 'if Input.trigger?(Input::F6) || Input.trigger?(Input::L)'],
		['if Input.trigger?(Input::F7)', 'if Input.trigger?(Input::F7) || Input.trigger?(Input::R)'],
		['if Input.trigger?(Input::F9)', 'if Input.trigger?(Input::F9) || Input.trigger?(Input::Z)'],
	]
	# The list of the shortcuts. Fly without the Med Kit stopped the game: the text
	# was added to one that did not exist yet.
	LABELS = [
		["    if $PokemonBag.pbHasItem?(674)\n      loctext = _INTL(", "    loctext = \"\"\n    if $PokemonBag.pbHasItem?(674)\n      loctext = _INTL("],
		['"[F5]"', "RetrodexControls.keys_or('[SELECT]', '[F5]')"],
		['"[F6]"', "RetrodexControls.keys_or('[L]', '[F6]')"],
		['"[F7]"', "RetrodexControls.keys_or('[R]', '[F7]')"],
		['"[F9]"', "RetrodexControls.keys_or('[Y]', '[F9]')"],
		['"[Z]"', "RetrodexControls.keys_or('[X]', '[Z]')"],
	]

	BUGS = [
		# "next" outside of a loop: Ruby refuses the whole script and the game ends
		# at the start. The points are drawn "minus" times: none when it is 0 or
		# less, so without this line the page goes on with the types.
		['Info Combate', [["          minus = 4 - (stage.abs)\n          next if minus <= 0\n", "          minus = 4 - (stage.abs)\n"]]],
		# Ruby 1.8's size of a text was in bytes: today's is in letters.
		['LUKA UTILITIES', [["  def bytesize\n    return self.size\n  end\n", '']]],
		# Battle: each of these stopped the turn with an error message, on the PC too.
		# Curious Medicine and Cotton Down (a notice the game does not have), Water
		# Bubble curing a burn, Dragon Darts in a double battle.
		['PokeBattle_Battler', [
			["        showAbilityMessage(self)\n", ''],
			["          showAbilityMessage(target)\n", ''],
			['PBAbilities.getName(user.ability))) if showMessages', 'PBAbilities.getName(user.ability)))'],
			["    destinybond=false\n    for i in 0...numhits\n", "    destinybond=false\n    originalTarget=target\n    for i in 0...numhits\n"],
		]],
		# Minior's shell against its own sleep; Contrary.
		['PokeBattle_BattlerEffects', [
			["  def pbSleepSelf(duration=-1)\n", "  def pbSleepSelf(duration=-1)\n    showMessages=true\n"],
			["  def pbReduceStatWithCause(stat,increment,attacker,cause,showanim=true,showmessage=true,moldbreaker=false,ignoreContrary=false,ignoremirror=false)\n", "  def pbReduceStatWithCause(stat,increment,attacker,cause,showanim=true,showmessage=true,moldbreaker=false,ignoreContrary=false,ignoremirror=false)\n    downanim=true\n"],
		]],
		# Wake-Up Slap on a Komala; Power Shift.
		['PokeBattle_MoveEffects', [
			['isConst(opponent.species,PBSpecies,:KOMALA)', 'isConst?(opponent.species,PBSpecies,:KOMALA)'],
			["    attacker.effects[PBEffects::PowerShift]=!attacker.effects[PBEffects::PowerShift]\n", ''],
		]],
		# Switching while held by Octolock, running where it is not allowed, a wild
		# Pokemon that runs away by itself (Wimp Out, Emergency Exit).
		['PokeBattle_Battle', [
			['no puede ser cambiado!",thispkmn.pbThis,movename)', 'no puede ser cambiado!",thispkmn.pbThis)'],
			['!pbIsOpposing?(idsPokemon)', '!pbIsOpposing?(idxPokemon)'],
			["      return 0 if @opponent\n      @choices[i][0]=5 # run\n      @choices[i][1]=0 \n      @choices[i][2]=nil\n",
			 "      return 0 if @opponent\n      @choices[idxPokemon][0]=5 # run\n      @choices[idxPokemon][1]=0\n      @choices[idxPokemon][2]=nil\n"],
		]],
		# The list of the Mega stones: a name without its colon stopped Fling.
		['PItem_Items', [[',VINCULOSTARM,', ',:VINCULOSTARM,']]],
		# Battle info of a Pokemon using Rollout.
		['Info Combate', [
			['if (effect != 0 && !ROLLOUT_UPDATED)', 'if effect != 0'],
			['if (effect != 0 && ROLLOUT_UPDATED)', 'if effect != 0'],
			# Ability, item and last move were written over the list on the right.
			*([['x = xystat[stat.size-1][0]', 'x = 5']] * 2),
		]],
		['PScreen_Storage', [['getCurrentStorage.pbDelete(pkmn)', 'getCurrentStorage.pbDelete(box,index)']]],
		# Hall of fame: a Pokemon from nowhere.
		['Hall de la fama', [['mapname = INTL(', 'mapname = _INTL(']] * 2],
		# Triple Triad: the opponent without a move. Mystery Gift: deleting a card.
		['PMinigame_TripleTriad', [["          playerTurn=!playerTurn\n          continue\n", "          playerTurn=!playerTurn\n          next\n"]]],
		['REGALO MISTERIO2', [['Kernel.pbConfirmMessageSystem(1,false,', 'Kernel.pbConfirmMessage(']]],
		# Battle Frontier: "Rest", and the start and end of a challenge, saved to a
		# file without a number, which the game never shows: now to the game in use.
		['MULTIPLES PARTIDAS', [
			['def pbSave(safesave=false,archivo=NOMBREPARTIDA)', 'def pbSave(safesave=false,archivo=nil); archivo ||= RetrodexGadir.slot'],
		]],
		# Typed text (the Pokedex's search, codes): bytes read as Ruby 1.8 did.
		['ACENTOS', [
			['current = kbs[0x14]', 'current = kbs.getbyte(0x14)'],
			['kbs[0x14] = (current & 0xFE) | caps_real', 'kbs.setbyte(0x14, (current & 0xFE) | caps_real)'],
			['ch = buf[j]', 'ch = b[j]'],
			['insert((0xC0|((ch>>6)&0x1F)).chr+(0x80|(ch&0x3F)).chr)', "insert([ch].pack('U'))"],
		]],
		# Flash: the badge it asks for has no number in this game, an error. It works
		# where the map is dark, without a badge.
		['PField_HiddenMoves', [["   if !$DEBUG &&\n      !(HIDDENMOVESCOUNTBADGES ? $Trainer.numbadges>=BADGEFORFLASH : $Trainer.badges[BADGEFORFLASH])\n", "   if false\n"]]],
		# Lines left from the tests of the game.
		['PField_BerryPlants', [
			["p \"here\",berryData,@oldstage if Input.trigger?(Input::CTRL)\n", "\n"],
			["p berryData if Input.trigger?(Input::CTRL)\n", "\n"],
		]],
	]

	def self.turbo_key?
		return true if Input.trigger?(Input::ALT)
		return false unless Input.trigger?(Input::Z)
		!($game_temp && $game_temp.in_menu) && !Input.text_input
	rescue StandardError
		false
	end

	# "Z:INFO" in battle: each line takes the colour at its left, which is half
	# transparent, so it is written over and not on top.
	def self.draw_info(b)
		(12...35).each { |y| b.fill_rect(11, y, 14, 1, b.get_pixel(9, y)) }
		letter(b, 11, 12, 14, 22, 'X', 26, Color.new(248, 248, 248), Color.new(0, 0, 0))
	end

	# Medals: "X: EXIT - C: REWARDS".
	def self.draw_medals(b)
		{ 140 => 'B', 242 => 'A' }.each do |x, name|
			b.fill_rect(x, 2, 16, 23, b.get_pixel(60, 8))
			letter(b, x, 2, 16, 23, name, 26, Color.new(0, 0, 0))
		end
	end

	# A round key, 24 pixels wide: its inside again, then the phone's button.
	def self.draw_disc(b, x, y, button, disc = Color.new(248, 248, 248), ink = Color.new(32, 48, 152))
		b.fill_rect(x + 4, y + 3, 16, 18, disc)
		b.fill_rect(x + 2, y + 6, 20, 12, disc)
		letter(b, x + 1, y, 22, 24, button, 24, ink)
	end

	# Pokedex: "X EXIT, D SEARCH, PG UP, PG DOWN" along the bottom.
	def self.draw_dex(b)
		black = Color.new(0, 0, 0)
		light = Color.new(232, 240, 248)
		draw_disc(b, 14, 346, 'B', black, light)
		{ [122, 38] => 'Y', [274, 72] => 'L', [398, 72] => 'R' }.each do |(x, w), button|
			b.fill_rect(x + 8, 348, w - 16, 20, black)
			letter(b, x + 8, 346, w - 16, 24, button, 24, light)
		end
	end

	CLOSE = ->(b) { draw_disc(b, 410, 2, 'B') }

	def self.letter(b, x, y, w, h, button, size, ink, edge = nil)
		b.font.name = 'Power Red and Green' rescue nil
		b.font.bold = true rescue nil
		b.font.size = size
		text = RetrodexControls.label(button)
		ty = y + RetrodexControls.ink_offset(b, h)
		if edge
			b.font.color = edge
			[[-1, 0], [1, 0], [0, -1], [0, 1], [-1, -1], [1, 1], [1, -1], [-1, 1]].each { |dx, dy| b.draw_text(x - 4 + dx * 2, ty + dy * 2, w + 8, h, text, 1) }
		end
		b.font.color = ink
		b.draw_text(x - 4, ty, w + 8, h, text, 1)
	end

	def self.draw_start(b)
		b.font.name = 'Power Red and Green' rescue nil
		b.font.bold = true rescue nil
		b.font.size = 24
		y = RetrodexControls.ink_offset(b, b.height)
		b.font.color = Color.new(24, 40, 88)
		[[-2, 0], [2, 0], [0, -2], [0, 2]].each { |dx, dy| b.draw_text(dx, y + dy, b.width, b.height, RetrodexControls.press, 1) }
		b.font.color = Color.new(248, 248, 248)
		b.draw_text(0, y, b.width, b.height, RetrodexControls.press, 1)
	end

	PICTURES = {
		'Pictures/battleMegaEvo' => RetrodexAfricanvs::PICTURES['Pictures/battleMegaEvo'],
		'Pictures/Battle Stats/infoStats' => ->(b) { draw_info(b) },
		'Pictures/Logros/fondo' => ->(b) { draw_medals(b) },
		'Pictures/Voltorb Flip/boardbg' => RetrodexUranium::PICTURES['Voltorb Flip/boardbg'],
		'Pictures/pokedexbg' => ->(b) { draw_dex(b) },
		'Pictures/pokedexSearchbg' => CLOSE,
		'Pictures/pokedexEntry' => CLOSE,
		'Pictures/pokedexNest' => CLOSE,
		'Pictures/pokedexForm' => CLOSE,
		'Pictures/mapbg' => ->(b) { RetrodexAfricanvs.draw_map(b) },
		'Pictures/namingControls' => ->(b) { RetrodexGSVitro.draw_naming(b) },
	}

	def self.game?
		RetrodexControls.game_title =~ /\APok[e\u00e9]mon Gadir\b/i ? true : false
	end

	# Saves are read only in the game's own folder "Guardar", but Retrodex puts
	# the ones from the cloud, or chosen by the player, next to Game.ini, after
	# deciding with its own rules that they are the ones to use. They always go to
	# "Guardar" with the same name. Dates are never looked at, clocks may be
	# wrong. A different one that is there is copied first, with a name that the
	# cloud does not count; if the copy fails nothing changes.
	# Without a number: what the Battle Frontier wrote before it saved to a slot.
	SAVE = /\A(Partida_JessWishes\d*|Respaldo)\.rxdata\z/i
	COPIES = 3

	# The slot of the game in use; if it was never saved the first free one, as
	# the game's own automatic save does.
	def self.slot
		$game_temp.archivoguardado ||= (1..10).map { |n| "Partida_JessWishes#{n}" }.find { |f| !there?("Guardar/#{f}.rxdata") }
		$game_temp.archivoguardado || 'Partida_JessWishes'
	end

	def self.bring_saves(game = Dir.pwd)
		folder = File.join(game, 'Guardar')
		Dir.entries(game).grep(SAVE).sort.each do |name|
			begin
				from = File.join(game, name)
				bring_save(from, folder, name) if there?(from)
			rescue SystemCallError, IOError => e
				RetrodexSource.log("Gadir: #{name} not moved: #{e.class}")
			end
		end
	rescue SystemCallError => e
		RetrodexSource.log("Gadir: saves not moved: #{e.class}")
	end

	def self.bring_save(from, folder, name)
		Dir.mkdir(folder) unless File.directory?(folder)
		to = File.join(folder, name)
		if there?(to)
			now = IO.binread(to)
			return File.delete(from) if now == IO.binread(from)
			keep(to, now)
		end
		File.rename(from, to)
		RetrodexSource.log("Gadir: #{name} moved to Guardar")
	end

	def self.there?(file)
		File.file?(file) && File.size(file) > 0
	end

	# The numbers of the copies of a save, oldest first.
	def self.copies(file)
		start = "#{File.basename(file)}.retrodex-"
		Dir.entries(File.dirname(file)).map { |n| n.start_with?(start) && n[start.size..-1][/\A(\d+)\.bak\z/, 1] }.select { |n| n }.map(&:to_i).sort
	end

	# A new copy, complete or not there; only then the oldest ones go.
	def self.keep(file, data)
		name = ->(n) { "#{file}.retrodex-#{n}.bak" }
		old = copies(file)
		return if old.any? && IO.binread(name.(old.last)) == data
		copy = name.((old.last || 0) + 1)
		File.open("#{copy}.part", 'wb') do |f|
			f.write(data)
			f.flush
			f.fsync rescue nil
		end
		File.rename("#{copy}.part", copy)
		old[0, [old.size + 1 - COPIES, 0].max].each { |n| File.delete(name.(n)) rescue nil }
	end

	def self.run
		return unless game?
		bring_saves
		patch = RetrodexSource.method(:patch_script)
		BUGS.each { |name, changes| patch.call(name, "Gadir: errors of #{name}", changes) }
		SELECT_SCRIPTS.each { |name| patch.call(name, 'Gadir: SELECT is F5', SELECT) }
		patch.call('Scene_Map', 'Gadir: X/START menu', RetrodexAfricanvs::SCENE_MAP)
		patch.call('Walk_Run', 'Gadir: hold B to run', RetrodexAfricanvs::RUN)
		patch.call('MOD Regional', 'Gadir: Y turbo, not in the menus', TURBO_KEY)
		patch.call('PScreen_PauseMenu', 'Gadir: menu shortcuts on phone buttons', MENU)
		patch.call('PScreen_PauseMenu', 'Gadir: names of the menu shortcuts', LABELS)
		PICTURES.each { |name, draw| RetrodexControls.modify_picture(RetrodexAfricanvs.picture(name)) { |b| draw.call(b) unless RetrodexControls.keyboard? } }
		RetrodexControls.replace_picture(RetrodexAfricanvs.picture('Titles/pokestart'), 300, 28) { |b| draw_start(b) }
		RetrodexSource.log('Gadir: phone buttons ready')
	rescue Exception => e
		RetrodexSource.log("Gadir changes not set: #{e.class}: #{e.message}")
	end
end
# <<< retrodex-gadir

# >>> retrodex-copper (tested by modules/retrodex-engine/test/retrodex_games_test.rb)
# Pokemon Copper 2.0 (Game.ini title "Pokemon Copper", Essentials 21.1, English
# only). It starts and plays as it is: here are the phone's buttons. Its keys
# are Essentials' own, except the page down of lists, Boxes and summaries
# (JUMPDOWN, key S), which no phone button sends: R does it. The four pages of
# keyboard keys of the intro become ours, and texts and pictures name the
# phone's buttons.
module RetrodexCopper
	ROWS = {
		'it' => [
			[:dpad, 'Muoviti e scorri gli elenchi'],
			['A', 'Interagisci e conferma (anche i testi)'],
			['B', 'Indietro. Tienilo premuto per correre'],
			['X', 'Menu (anche START). In lotta: Mega. Mappa: vola'],
			['Y', "Menu rapido. Borsa: cerca. Squadra: Box del PC"],
			['L', "Velocit\u00e0 del gioco (1x, 1,5x, 2x)"],
			['R', "Pagina gi\u00f9 negli elenchi. Box successivo"],
			['SELECT', 'Pagina su negli elenchi. Box precedente'],
		],
		'en' => [
			[:dpad, 'Move and scroll through lists'],
			['A', 'Interact and confirm (typed text too)'],
			['B', 'Back. Hold it to run'],
			['X', 'Menu (START too). In battle: Mega. Map: fly'],
			['Y', 'Ready menu. Bag: search. Party: PC Boxes'],
			['L', 'Game speed (1x, 1.5x, 2x)'],
			['R', 'Page down in lists. Next Box'],
			['SELECT', 'Page up in lists. Previous Box'],
		],
		'es' => [
			[:dpad, "Mu\u00e9vete y recorre las listas"],
			['A', "Interact\u00faa y confirma (textos tambi\u00e9n)"],
			['B', "Atr\u00e1s. Mantenlo pulsado para correr"],
			['X', "Men\u00fa (tambi\u00e9n START). En combate: Mega. Mapa: volar"],
			['Y', "Men\u00fa r\u00e1pido. Mochila: buscar. Equipo: Cajas del PC"],
			['L', 'Velocidad del juego (1x, 1,5x, 2x)'],
			['R', "P\u00e1gina abajo en las listas. Caja siguiente"],
			['SELECT', "P\u00e1gina arriba en las listas. Caja anterior"],
		],
		'fr' => [
			[:dpad, "D\u00e9place-toi et parcours les listes"],
			['A', 'Interagis et confirme (textes aussi)'],
			['B', 'Retour. Maintiens-le pour courir'],
			['X', "Menu (START aussi). En combat : M\u00e9ga. Carte : voler"],
			['Y', "Menu rapide. Sac : chercher. \u00c9quipe : Bo\u00eetes du PC"],
			['L', 'Vitesse du jeu (1x, 1,5x, 2x)'],
			['R', "Page suivante des listes. Bo\u00eete suivante"],
			['SELECT', "Page pr\u00e9c\u00e9dente des listes. Bo\u00eete pr\u00e9c\u00e9dente"],
		],
	}

	OPTIONS = [
		["  \"name\"        => _INTL(\"Text Entry\"),\n", "  \"name\"        => _INTL(\"Text Entry\"),\n  \"condition\"   => proc { next RetrodexControls.keyboard? },\n"],
		# The window's size is the app's.
		["  \"name\"        => _INTL(\"Screen Size\"),\n", "  \"name\"        => _INTL(\"Screen Size\"),\n  \"condition\"   => proc { next false },\n"],
	]
	# The game saves every 500 steps since 2.0.0: its text still said 100.
	AUTOSAVE = [["the game auto\u2010saves every 100 steps.", "the game auto\u2010saves every 500 steps."]]
	TEXT_ENTRY = [['  if ($PokemonSystem.textinput == 1 rescue false)   # Keyboard', '  if RetrodexControls.keyboard? && ($PokemonSystem.textinput == 1 rescue false)   # Keyboard']]
	READY = [['pbMessage(_INTL("An item in the Bag can be registered to this key for instant use."))',
	          'pbMessage(RetrodexControls.pick(RetrodexTGOMRankUp::EMPTY_READY))']]
	REGION_MAP = [['(@mode == 0) ? _INTL("ACTION: Fly") : _INTL("ACTION: Cancel Fly")',
	               '(@mode == 0) ? _INTL("ACTION: Fly").sub("ACTION") { RetrodexControls.label("X") } : _INTL("ACTION: Cancel Fly").sub("ACTION") { RetrodexControls.label("X") }']]
	PARTY = [['_INTL("[Special]: To Boxes")', '_INTL("[Special]: To Boxes").sub("Special") { RetrodexControls.label("Y") }']]
	PLUGINS = [['Copper: phone button in the Bag', [['[["[D] Search / Sort", 6,', '[["[#{RetrodexControls.label("Y")}] Search / Sort", 6,']]],
	           # The slot's box hid the line of the Pokedex: both fit 16 lower.
	           ['Copper: Pokedex in the save window', [['@sprites["slotinfo"].y = 160', '@sprites["slotinfo"].y = (@sprites["locwindow"].height > 160) ? 176 : 160']]],
	           # The plane takes off with a sound of 8 seconds: true ones at 2x and 3x too.
	           ['Copper: scenes that follow a sound', [['timer_start = System.unscaled_uptime', 'timer_start = RetrodexSpeed.now'],
	                                                   ['until System.unscaled_uptime - timer_start >= seconds', 'until RetrodexSpeed.now - timer_start >= seconds']]]]
	# The author's PC zip differs from the Android one in this switch only: the
	# game's own page to set the keys, which reads the keyboard and not the phone's
	# buttons (R would do nothing). Off on the phone, as in the Android zip.
	SET_CONTROLS = [["  ENABLED = true\n", "  ENABLED = false\n"]]
	# The intro's four pages of keys become one, drawn by Retrodex.
	CONTROLS = RetrodexTGOMRankUp::CONTROLS.gsub('Graphics/Pictures/Controls help/help_bg', 'Graphics/UI/Controls help/bg')
	HELP_PICTURE = %r{(\A|[/\\])UI[/\\]Controls help[/\\]bg(\.png)?\z}i
	WHITE = Color.new(248, 248, 248)

	# The word ACTION or SPECIAL of a button of the battle, on its own colours.
	def self.draw_word(b, x, y, w, h, from, name)
		RetrodexAnil.cover(b, x, y, w, h, from)
		RetrodexControls.symbol(b, x, y, w, h, name)
	end

	PICTURES = {
		'Titles/start' => ->(b) { RetrodexTGOM.draw_strip(b) },
		'UI/Naming/overlay_controls' => lambda do |b|
			[[112, 78, 'Y'], [296, 76, 'B'], [378, 76, 'X']].each do |x, w, name|
				b.fill_rect(x, 5, w, 12, b.get_pixel(x + 1, 8))
				b.font.bold = true rescue nil
				b.font.size = 14
				b.font.color = Color.new(248, 248, 240)
				b.draw_text(x, 5 + RetrodexControls.ink_offset(b, 12), w, 12, RetrodexControls.label(name), 1)
			end
		end,
		'UI/Battle/cursor_mega' => ->(b) { [12, 58].each { |y| draw_word(b, 58, y, 76, 28, 54, 'X') } },
		'UI/Battle/cursor_shift' => ->(b) { draw_word(b, 92, 12, 88, 28, 88, 'Y') },
		'UI/Voltorb Flip/Voltorb Flip bg' => lambda do |b|
			b.fill_rect(39, 218, 50, 12, Color.new(66, 66, 66))
			RetrodexControls.fit_text(b, 39, 217, 50, 14, RetrodexControls.label('X'), WHITE, 16, 1)
		end,
	}

	def self.add_buttons(input)
		input.singleton_class.class_eval do
			%i[trigger? press? repeat? release?].each do |m|
				old = :"retrodex_copper_#{m}"
				next if method_defined?(old) || private_method_defined?(old)
				alias_method old, m
				define_method(m) do |b, *rest|
					hit = send(old, b, *rest)
					hit || (b == Input::Y ? send(old, Input::R, *rest) : hit)
				end
			end
		end
	end

	def self.game?
		RetrodexControls.game_title =~ /\APok[e\u00e9]mon Copper\z/i ? true : false
	end

	def self.run
		return unless game?
		add_buttons(Input)
		patch = RetrodexSource.method(:patch_script)
		patch.call('UI_Options', 'Copper: no PC options', OPTIONS)
		patch.call('UI_Options', 'Copper: steps of the autosave', AUTOSAVE)
		patch.call('UI_TextEntry', 'Copper: names with the letters on screen', TEXT_ENTRY)
		patch.call('UI_ReadyMenu', 'Copper: Ready menu on Y', READY)
		patch.call('UI_Party', 'Copper: Boxes with Y', PARTY)
		patch.call('UI_RegionMap', 'Copper: fly with X', REGION_MAP)
		patch.call('Essentials-SetControls', 'Copper: phone buttons with the PC zip', SET_CONTROLS) unless $RETRODEX_DESKTOP
		RetrodexSource.on_load_data(/PluginScripts\.rxdata\z/i) { |data| RetrodexSource.patch_plugins(data, PLUGINS) }
		if patch.call('UI_Controls', 'Copper: phone controls page', replace: CONTROLS)
			RetrodexControls.replace_picture(HELP_PICTURE, 512, 384) { |b| RetrodexControls.draw_page(b, RetrodexControls.pick(ROWS), :continue) }
		end
		PICTURES.each do |name, draw|
			re = %r{(\A|[/\\])Graphics[/\\]#{name.split('/').map { |n| Regexp.escape(n) }.join('[/\\\\]')}(\.png)?\z}i
			RetrodexControls.modify_picture(re) { |b| draw.call(b) unless RetrodexControls.keyboard? }
		end
		RetrodexSource.log('Copper: phone buttons ready')
	rescue Exception => e
		RetrodexSource.log("Copper controls not set: #{e.class}: #{e.message}")
	end
end
# <<< retrodex-copper

# >>> retrodex-void (tested by modules/retrodex-engine/test/retrodex_games_test.rb)
# Pokemon Void Redux 1.0.0 (Game.ini title "Pokemon Void 0.1.5", scripts title
# "Pokemon Void", Essentials 21.1, English only). Its keys are Essentials' own,
# except S: the battle's Scan reads it raw, and it is the page down of lists,
# Boxes and summaries. No phone button sends it: R does it. Texts and pictures
# name the phone's buttons.
module RetrodexVoid
	ROWS = {
		'it' => [
			[:dpad, 'Muoviti e scorri gli elenchi'],
			['A', 'Interagisci e conferma (anche i testi)'],
			['B', "Indietro. Tienilo premuto: cambi velocit\u00e0"],
			['X', 'Menu. Attacchi: Sync. Mappa: vola'],
			['Y', 'Menu rapido. In lotta: info. Squadra: Box'],
			['R', "In lotta: Scan. Elenchi: pagina gi\u00f9"],
			['SELECT', 'Attacchi: cambia Sync. Elenchi: pagina su'],
		],
		'en' => [
			[:dpad, 'Move and scroll through lists'],
			['A', 'Interact and confirm (typed text too)'],
			['B', 'Back. Hold it to change speed'],
			['X', 'Menu. Fight menu: Sync. Map: fly'],
			['Y', 'Ready menu. In battle: info. Party: Boxes'],
			['R', 'In battle: Scan. Lists: page down'],
			['SELECT', 'Fight menu: switch Sync. Lists: page up'],
		],
		'es' => [
			[:dpad, "Mu\u00e9vete y recorre las listas"],
			['A', "Interact\u00faa y confirma (textos tambi\u00e9n)"],
			['B', "Atr\u00e1s. Mantenlo para cambiar de velocidad"],
			['X', "Men\u00fa. Ataques: Sync. Mapa: volar"],
			['Y', "Men\u00fa r\u00e1pido. Combate: info. Equipo: Cajas"],
			['R', "En combate: Scan. Listas: p\u00e1gina abajo"],
			['SELECT', "Ataques: cambiar Sync. Listas: p\u00e1gina arriba"],
		],
		'fr' => [
			[:dpad, "D\u00e9place-toi et parcours les listes"],
			['A', 'Interagis et confirme (textes aussi)'],
			['B', 'Retour. Maintiens-le pour changer de vitesse'],
			['X', 'Menu. Attaques : Sync. Carte : voler'],
			['Y', "Menu rapide. Combat : infos. \u00c9quipe : Bo\u00eetes"],
			['R', 'En combat : Scan. Listes : page suivante'],
			['SELECT', "Attaques : changer Sync. Listes : page pr\u00e9c\u00e9dente"],
		],
	}

	MOVEMENT = [['Hold Back while moving to move at the other speed.")', 'Hold Back while moving to move at the other speed.").sub("Back") { RetrodexControls.label("B") }']]

	# Plugin name in the log => its changes. The names in the texts are read
	# when the game starts.
	def self.key(name)
		"\#{RetrodexControls.label('#{name}')}"
	end

	PLUGINS = [
		['Void: help pages', [
			['press <a>USE</a> to see its quests', "press <a>#{key('A')}</a> to see its quests"],
			['Press <a>USE</a> when a fish', "Press <a>#{key('A')}</a> when a fish"],
			['MASH USE to pull the marker up', "MASH #{key('A')} to pull the marker up"],
			['press <a>Z</a> to arm Sync-Tune <g>(A switches', "press <a>#{key('X')}</a> to arm Sync-Tune <g>(#{key('SELECT')} switches"],
			['press <a>Z</a> in the Fight menu', "press <a>#{key('X')}</a> in the Fight menu"],
		]],
		['Void: fishing', [
			['press USE to hook it', "press #{key('A')} to hook it"],
			['MASH USE to reel it in', "MASH #{key('A')} to reel it in"],
			['Mash USE to reel it in', "Mash #{key('A')} to reel it in"],
			['"BACK: let it go"', "\"#{key('B')}: let it go\""],
		]],
		['Void: the whisk', [['Mash the Use button to whisk', "Mash #{key('A')} to whisk"], ['WHISK! Mash Use!', "WHISK! Mash #{key('A')}!"]]],
		['Void: Pokedex forms', [
			['[["Z", _INTL("Forms")]]', "[[\"#{key('X')}\", _INTL(\"Forms\")]]"],
			['[["Z", _INTL("Shiny / Anomaly")]]', "[[\"#{key('X')}\", _INTL(\"Shiny / Anomaly\")]]"],
			['["USE", _INTL("Browse")]', "[\"#{key('A')}\", _INTL(\"Browse\")]"],
		]],
		['Void: the wheel', [["Press Use when the needle's on a number", "Press #{key('A')} when the needle's on a number"]]],
		['Void: credits', [['Hold Action to speed up', "Hold #{key('X')} to speed up"], ['Back to skip")', "#{key('B')} to skip\")"]]],
		['Void: character choice', [['BACK_HINT_TEXT = "X to go back"', "BACK_HINT_TEXT = \"#{key('B')} to go back\""]]],
		['Void: character editor', [['"X for Done / Cancel" : "X for Done / Back"', "\"#{key('B')} for Done / Cancel\" : \"#{key('B')} for Done / Back\""]]],
		['Void: registered items', [['mid, KEY_LABEL)', 'mid, RetrodexControls.label("Y"))']]],
		['Void: tutorial', [["def pbVoidSpotlight(targets, text, opts = {})\n", "def pbVoidSpotlight(targets, text, opts = {})\n  text = text.gsub(/(?<=press )USE\\b/i) { RetrodexControls.label('A') } if text.is_a?(String)\n"]]],
	]

	# The keys' letters in the game's pictures are a few pixels high: no font
	# draws them well.
	GLYPHS = {
		'R4' => %w[###. #..# #..# ###. #.#. #..#],
		'X4' => %w[#..# #..# .##. .##. #..# #..#],
		'b' => %w[#... ###. #..# #..# ###.],
		'B5' => %w[####. #...# #...# ####. #...# #...# #...# ####.],
		'SELECT' => ['.##.###.#...###..##.###', '#...#...#...#...#....#.', '.#..##..#...##..#....#.', '..#.#...#...#...#....#.', '..#.#...#...#...#....#.', '##..###.###.###..##..#.'],
	}
	CLEAR = Color.new(0, 0, 0, 0)

	def self.glyph(b, x, y, name, color, shadow = nil)
		[[shadow, 1], [color, 0]].each do |c, down|
			next unless c
			GLYPHS[name].each_with_index do |row, j|
				row.each_char.with_index { |ch, i| b.fill_rect(x + i, y + j + down, 1, 1, c) if ch == '#' }
			end
		end
	end

	# "[ Z ] - Activate" and "[ A ] - Cycle" beside the Sync button.
	def self.gimmick(b)
		white, shadow = b.get_pixel(2, 271), b.get_pixel(2, 276)
		b.fill_rect(9, 269, 5, 7, CLEAR)
		glyph(b, 9, 269, 'X4', white, shadow)
		b.fill_rect(0, 278, 23, 8, CLEAR)
		glyph(b, 0, 278, 'SELECT', white, shadow)
	end

	# The X over BACK at the top right of a page.
	def self.back(b, y)
		white = b.get_pixel(486, y)
		b.fill_rect(486, y, 5, 8, b.get_pixel(484, y))
		glyph(b, 486, y, 'B5', white)
	end

	PICTURES = {
		'UI/Scanning/fixed pos/s to scan' => lambda do |b|
			white = b.get_pixel(17, 5)
			RetrodexAnil.cover(b, 20, 2, 4, 6, 19)
			glyph(b, 20, 2, 'R4', white)
		end,
		'UI/Scanning/fixed pos/close prompt' => lambda do |b|
			white = b.get_pixel(458, 12)
			b.fill_rect(458, 11, 4, 5, CLEAR)
			glyph(b, 458, 11, 'b', white)
		end,
		'UI/Help/help_page' => ->(b) { back(b, 19) },
		'UI/Trainer Card/Card BG' => ->(b) { back(b, 15) },
	}
	['mega evo', 'sync break', 'sync tune'].product(%w[active inactive]) { |n, s| PICTURES["UI/Gimmick Cycle/#{n}_#{s}"] = ->(b) { gimmick(b) } }
	['Titles/start', 'UI/Naming/overlay_controls', 'UI/Battle/cursor_mega', 'UI/Battle/cursor_shift', 'UI/Voltorb Flip/Voltorb Flip bg'].each { |n| PICTURES[n] = RetrodexCopper::PICTURES[n] }

	# R is also the key S, for the battle's Scan.
	def self.add_buttons(input)
		RetrodexCopper.add_buttons(input)
		input.singleton_class.class_eval do
			%i[triggerex? pressex? repeatex?].each do |m|
				old = :"retrodex_void_#{m}"
				next if method_defined?(old) || private_method_defined?(old)
				alias_method old, m
				define_method(m) { |k, *rest| send(old, k, *rest) || (k == :S ? send(old, :W, *rest) : false) }
			end
		end
	end

	def self.game?
		RetrodexControls.game_title =~ /\APok[e\u00e9]mon Void( \d[\d.]*)?\z/i ? true : false
	end

	def self.run
		return unless game?
		add_buttons(Input)
		patch = RetrodexSource.method(:patch_script)
		patch.call('UI_Options', 'Void: no PC options', RetrodexCopper::OPTIONS)
		patch.call('UI_Options', 'Void: other speed with B', MOVEMENT)
		patch.call('UI_TextEntry', 'Void: names with the letters on screen', RetrodexCopper::TEXT_ENTRY)
		patch.call('UI_ReadyMenu', 'Void: Ready menu on Y', RetrodexCopper::READY)
		patch.call('UI_Party', 'Void: Boxes with Y', RetrodexCopper::PARTY)
		patch.call('UI_RegionMap', 'Void: fly with X', RetrodexCopper::REGION_MAP)
		RetrodexSource.on_load_data(/PluginScripts\.rxdata\z/i) { |data| RetrodexSource.patch_plugins(data, PLUGINS) }
		if patch.call('UI_Controls', 'Void: phone controls page', replace: RetrodexCopper::CONTROLS)
			RetrodexControls.replace_picture(RetrodexCopper::HELP_PICTURE, 512, 384) { |b| RetrodexControls.draw_page(b, RetrodexControls.pick(ROWS), :continue) }
		end
		PICTURES.each do |name, draw|
			re = %r{(\A|[/\\])Graphics[/\\]#{name.split('/').map { |n| Regexp.escape(n) }.join('[/\\\\]')}(\.png)?\z}i
			RetrodexControls.modify_picture(re) { |b| draw.call(b) unless RetrodexControls.keyboard? }
		end
		RetrodexSource.log('Void: phone buttons ready')
	rescue Exception => e
		RetrodexSource.log("Void controls not set: #{e.class}: #{e.message}")
	end
end
# <<< retrodex-void

# >>> retrodex-sevii (tested by modules/retrodex-engine/test/retrodex_games_test.rb)
# Pokemon HGSS: Sevii Islands Final 1.2.0 (Essentials 16.2, English only). Its
# own page to set the keys leaves L, R, Y and SELECT of the phone without a job,
# and its keys are kept in the save. Phone buttons like the other games: X/START
# menu (was B), hold B to run (was Z on and off), Y faster while held (was
# Shift), SELECT registered item (was F5), L and R pages. Then the errors of the
# game itself, and its PC only parts: the programs that bring saves of older
# versions, the size of the window and the online server. Game files untouched.
module RetrodexSevii
	ROWS = {
		'it' => [
			[:dpad, 'Muoviti e scorri gli elenchi'],
			['A', 'Interagisci e conferma'],
			['B', 'Indietro. Tienilo premuto per correre'],
			['X', 'Apri il menu (anche START). In lotta: Mega'],
			['Y', 'Tienilo premuto: il gioco accelera'],
			['L', 'Pagina su negli elenchi'],
			['R', "Pagina gi\u00f9 negli elenchi"],
			['SELECT', "Strumento registrato. Pok\u00e9dex: cerca"],
		],
		'en' => [
			[:dpad, 'Move and scroll through lists'],
			['A', 'Interact and confirm'],
			['B', 'Back. Hold it to run'],
			['X', 'Open the menu (START too). In battle: Mega'],
			['Y', 'Hold it: the game goes faster'],
			['L', 'Page up in lists'],
			['R', 'Page down in lists'],
			['SELECT', "Registered item. Pok\u00e9dex: search"],
		],
		'es' => [
			[:dpad, "Mu\u00e9vete y recorre las listas"],
			['A', "Interact\u00faa y confirma"],
			['B', "Atr\u00e1s. Mantenlo pulsado para correr"],
			['X', "Abre el men\u00fa (tambi\u00e9n START). Combate: Mega"],
			['Y', 'Mantenlo pulsado: el juego se acelera'],
			['L', "P\u00e1gina arriba en las listas"],
			['R', "P\u00e1gina abajo en las listas"],
			['SELECT', "Objeto registrado. Pok\u00e9dex: buscar"],
		],
		'fr' => [
			[:dpad, "D\u00e9place-toi et parcours les listes"],
			['A', 'Interagis et confirme'],
			['B', 'Retour. Maintiens-le pour courir'],
			['X', "Ouvre le menu (START aussi). Combat : M\u00e9ga"],
			['Y', "Maintiens-le : le jeu acc\u00e9l\u00e8re"],
			['L', "Page pr\u00e9c\u00e9dente dans les listes"],
			['R', 'Page suivante dans les listes'],
			['SELECT', "Objet enregistr\u00e9. Pok\u00e9dex : chercher"],
		],
	}

	# Input's numbers of the game => the keys that the phone's buttons send, and
	# the PC's own. Not the ones in the save: a save from a PC may have others.
	KEYS = {
		2 => [0x28], 4 => [0x25], 6 => [0x27], 8 => [0x26],
		11 => [0x5A], 12 => [0x58, 0x1B], 13 => [0x43, 0x0D, 0x20],
		17 => [0x51, 0x21], 18 => [0x57, 0x22], 25 => [0x46, 0x74, 0x41],
	}

	def self.keys(button)
		KEYS[button]
	end

	CONTROLS = [["    def buttonToKey(button)\n", "    def buttonToKey(button)\n      phone = RetrodexSevii.keys(button)\n      return phone if phone\n"]]
	SPEED = [['if self.pressex?(0x10)', 'if self.pressex?(0x10) || self.pressex?(0x44)']]
	MENU = [["      if Input.trigger?(Input::B) || @done\n", "      if Input.trigger?(Input::B) || Input.trigger?(Input::A) || @done\n"]]
	OPTIONS = [
		# Hold to run, as in the other games: the option can still change it.
		['    @runstyle    = 1 ', '    @runstyle    = 0 '],
		["    @PokemonOptions=pbAddOnOptions(@PokemonOptions)\n", "    @PokemonOptions=RetrodexSevii.options(pbAddOnOptions(@PokemonOptions))\n"],
		["           scene=PokemonControlsScene.new\n           screen=PokemonControls.new(scene)\n           pbFadeOutIn(99999) {\n              screen.pbStartScreen\n            }\n",
		 "           RetrodexKeysPage.show\n"],
		['optionname=_INTL("Set Controls")', 'optionname=_INTL("Controls")'],
	]

	# The size of the window is the app's.
	def self.options(list)
		list.reject { |o| o.name == _INTL('Screen Size') }
	end

	# With no save the game started a program for Windows that looks for the saves
	# of its older versions.
	TRANSFER = [
		['system("Data/transfer_hgss.exe")', 'false'],
		['system("Data/transfer_vj.exe")', 'false'],
	]
	# The server is reached with Windows' own functions: the game's words for a
	# server that does not answer, before it asks for the other player's number.
	ONLINE = [
		["    begin\n      msg = _ISPRINTF(\"What's the ID of the Trainer",
		 "    pbDisplay(_INTL(\"The online server is down at the moment.\"))\n    return false\n    begin\n      msg = _ISPRINTF(\"What's the ID of the Trainer"],
	]

	# The credits make a new picture of the whole screen for every step of their
	# drawings, thousands in all, and never free one: each is loaded once.
	def self.credits(name)
		@credits ||= {}
		@credits[name] = Bitmap.new("Graphics/Pictures/Credits/#{name}") if !@credits[name] || @credits[name].disposed?
		@credits[name]
	end

	def self.free_credits
		(@credits || {}).each_value { |b| b.dispose unless b.disposed? }
		@credits = nil
	end

	# The credits widen the screen to 1024x384: the engine keeps the shape of the
	# old one until the setting is written again, and the picture was squeezed.
	def self.shape
		Graphics.fixed_aspect_ratio = Graphics.fixed_aspect_ratio
	rescue StandardError, NotImplementedError
		nil
	end

	# A text the game does not pass to its translations, where the keys are named.
	TILES = [["Kernel.pbMessage(\"Controls: 'Z' - rotate; arrows - move around; 'Enter' - lock onto tile/finish; 'Esc' - give up.\")",
	          "Kernel.pbMessage(RetrodexKeyTexts.fix(\"Controls: 'Z' - rotate; arrows - move around; 'Enter' - lock onto tile/finish; 'Esc' - give up.\"))"]]

	CREDITS = [['Bitmap.new("Graphics/Pictures/Credits/', 'RetrodexSevii.credits("']] * 49 +
	          [["      Graphics.resize_screen(512+512,384)\n", "      Graphics.resize_screen(512+512,384)\n      RetrodexSevii.shape\n"],
	           ["        Graphics.resize_screen(512,384)\n", "        Graphics.resize_screen(512,384)\n        RetrodexSevii.shape\n"],
	           ["      @sprites[\"End2\"].dispose\n      pbWait(40)\n      if $MKXP\n",
	            "      @sprites[\"End2\"].dispose\n      RetrodexSevii.free_credits\n      pbWait(40)\n      if $MKXP\n"]]

	# Errors of the game itself, on the PC too: each stopped the game or the turn.
	BUGS = [
		# Its own error window hides what went wrong: the engine's shows it.
		["Marin's Utilities", RetrodexSolar::BUGS.assoc('Marin Scripting Utilities')[1]],
		# Left alone on the title until its music ended, the game closed.
		['Title Screen', RetrodexAfricanvs::TITLE],
		# Guard Spec. used in battle.
		['PItem_ItemEffects', RetrodexSolar::BUGS.assoc('PItem_ItemEffects')[1]],
		# Deleting a Pokemon from the storage by box and place.
		['PScreen_Storage', [['getCurrentStorage.pbDelete(pkmn)', 'getCurrentStorage.pbDelete(box,index)']]],
		# Contrary, in the two methods "WithCause": the same line is right in the
		# method before each of them, so the condition above it is needed too.
		['PokeBattle_BattlerEffects', %w[Increase Reduce].map { |way|
			name = way == 'Increase' ? 'upanim' : 'downanim'
			head = "    if pbCan#{way}StatStage?(stat,attacker,false,nil,moldbreaker,ignoreContrary)\n" \
			       "      increment=pb#{way}StatBasic(stat,increment,attacker,moldbreaker,ignoreContrary)\n      if increment>0\n        if ignoreContrary\n" \
			       "          @battle.pbDisplay(_INTL(\"{1}'s {2} activated!\",pbThis,PBAbilities.getName(self.ability)))"
			["#{head} if #{name}\n", "#{head}\n"]
		}],
		# Chatter and Topsy-Turvy.
		['PokeBattle_MoveEffects', [
			["    if attacker.pokemon && attacker.pokemon.chatter\n      return attacker.pokemon.chatter.intensity*10/127\n    end\n", ''],
			['pbShowAnimation(@id,attacker,opponent,hitnum,alltargets,showanimation) if !didsomething', 'pbShowAnimation(@id,attacker,opponent,hitnum,alltargets,showanimation)'],
		]],
		# A wild Pokemon that runs away.
		['PokeBattle_Battle', [["      @choices[i][0]=5 # run\n      @choices[i][1]=0 \n      @choices[i][2]=nil\n",
		                        "      @choices[idxPokemon][0]=5 # run\n      @choices[idxPokemon][1]=0\n      @choices[idxPokemon][2]=nil\n"]]],
		['PBattle_OrgBattle', [['setRuleset(StandardRules(', 'setRuleset(StandardRules.new(']] * 3],
		['PMinigame_TripleTriad', [["          playerTurn=!playerTurn\n          continue\n", "          playerTurn=!playerTurn\n          next\n"]]],
		['Messages', [["              @index=nextIndex\n              continue\n", "              @index=nextIndex\n              next\n"]]],
		# Title screen: the question to delete the save.
		['Title Screen', [['closeSplashDelete(scene,args)', 'closeTitleDelete']]],
	]

	# A wild double battle (Latios and Latias at Southern Island) stopped the game
	# when only one of the player's Pokemon could fight. It starts now with the
	# second place empty, as when one of the two faints with none left to send.
	ONE_POKEMON = [
		["        if sendout1 < 0 || sendout2 < 0\n          raise _INTL(\"Player doesn't",
		 "        retrodex_one = sendout1 >= 0 && sendout2 < 0 && !@opponent\n        if !retrodex_one && (sendout1 < 0 || sendout2 < 0)\n          raise _INTL(\"Player doesn't"],
		["        @battlers[2].pbInitialize(@party1[sendout2],sendout2,false)\n        pbDisplayBrief(_INTL(\"Go! {1} and {2}!\",",
		 "        @battlers[2].pbInitialize(@party1[sendout2],sendout2,false) unless retrodex_one\n        pbDisplayBrief(_INTL(\"Go! {1}!\",getBattlerPokemon(@battlers[0]).name)) if retrodex_one\n        RetrodexSevii.empty_box(@scene.sprites[\"battlebox2\"]) if retrodex_one\n        pbDisplayBrief(_INTL(\"Go! {1} and {2}!\","],
		["        pbDisplayBrief(_INTL(\"Go! {1} and {2}!\",getBattlerPokemon(@battlers[0]).name,getBattlerPokemon(@battlers[2]).name))\n",
		 "        pbDisplayBrief(_INTL(\"Go! {1} and {2}!\",getBattlerPokemon(@battlers[0]).name,getBattlerPokemon(@battlers[2]).name)) unless retrodex_one\n"],
		["      pbSendOutInitial(@doublebattle,0,@party1[sendout1],2,@party1[sendout2])\n",
		 "      pbSendOutInitial(@doublebattle && !retrodex_one,0,@party1[sendout1],2,@party1[sendout2])\n"],
	]
	# Its box, with the Pokemon's name and HP, is made now and stays hidden while
	# the place is empty: the battle menus move it with the other one.
	def self.empty_box(box)
		return unless box.respond_to?(:setUp) && box.respond_to?(:battler)
		box.setUp
		box.define_singleton_method(:visible=) { |v| super(v && battler.pokemon ? true : false) }
		box.visible = false
	end
	# Its Pokemon come out two at a time at the start of a double battle.
	ONE_SENDOUT = [["    max = @firstsendout ? (@battle.doublebattle ? 2 : 1) : 1\n    defaultvector",
	                "    max = @firstsendout ? (@battle.doublebattle && @battle.battlers[2].pokemon ? 2 : 1) : 1\n    defaultvector"]]

	# The sparkles of a shiny wild Pokemon: with the game's Battle Effects off it
	# showed none (a player lost a shiny he took for an ordinary one), and at 2x or
	# 3x they lasted half a second. Now always, and at the normal speed.
	SHINY_INTRO = [
		['if shinyBattler?(@battle.battlers[1]) && @battle.battlescene', 'if shinyBattler?(@battle.battlers[1])'],
		['if shinyBattler?(@battle.battlers[3]) && @battle.battlescene', 'if shinyBattler?(@battle.battlers[3])'],
	]
	SHINY_SLOW = [["  def pbCommonAnimationShiny(userindex,targetindex,hitnum=0)\n",
	               "  def pbCommonAnimationShiny(userindex,targetindex,hitnum=0)\n    RetrodexSevii.shiny = true\n    pbCommonAnimationShiny_retrodex(userindex,targetindex,hitnum)\n  ensure\n    RetrodexSevii.shiny = false\n  end\n" \
	               "  def pbCommonAnimationShiny_retrodex(userindex,targetindex,hitnum=0)\n"]]
	class << self
		attr_accessor :shiny
	end

	# Music that maps 39, 338 and 513 call with a name its file does not have:
	# they had none.
	MUSIC = {
		'S - Route 104 & 115 & 116' => 'S - Route 104_115_116',
		'S - Islands 6 & 7' => 'S - Islands 6_7',
		'S - Rustboro & Mauville' => 'S - Rustboro_Mauville',
	}

	def self.fix_audio(audio)
		return unless audio.respond_to?(:name) && audio.name.is_a?(String)
		name = MUSIC[audio.name]
		audio.name = name if name
	end

	def self.fix_map(map)
		fix_audio(map.bgm)
		RetrodexSource.each_list(map) { |list| list.each { |c| fix_audio(c.parameters[0]) if c.code == 241 } }
	end

	# Pokedex: "X QUIT, F5 SEARCH, PG UP, PG DN" along the bottom.
	def self.draw_dex(b)
		black = Color.new(0, 0, 0)
		light = Color.new(232, 240, 248)
		RetrodexGadir.draw_disc(b, 14, 346, 'B', black, light)
		{ [122, 38] => 'SELECT', [274, 72] => 'L', [398, 72] => 'R' }.each do |(x, w), button|
			b.fill_rect(x + 6, 348, w - 12, 20, black)
			next RetrodexGadir.letter(b, x + 8, 346, w - 16, 24, button, 24, light) if button.length == 1
			b.font.name = 'Power Clear' rescue nil
			b.font.bold = false rescue nil
			b.font.size = 14
			b.font.color = light
			b.draw_text(x - 4, 346 + RetrodexControls.ink_offset(b, 24), w + 8, 24, RetrodexControls.label(button), 1)
		end
	end

	# Letter grid: SPECIAL changes the letters, BACK deletes, ACTION goes to OK.
	def self.draw_naming(b)
		[[112, 78, 'SELECT'], [296, 76, 'B'], [378, 76, 'X']].each do |x, w, name|
			b.fill_rect(x, 5, w, 12, b.get_pixel(x + 1, 8))
			b.font.bold = true rescue nil
			b.font.size = 14
			b.font.color = Color.new(248, 248, 240)
			b.draw_text(x, 5 + RetrodexControls.ink_offset(b, 12), w, 12, RetrodexControls.label(name), 1)
		end
	end

	# Safari Zone: the key of the bicycle (F), the registered item, in a small box.
	def self.draw_safari(b)
		b.fill_rect(418, 342, 18, 20, b.get_pixel(420, 350))
		b.font.name = 'Power Clear' rescue nil
		b.font.bold = false rescue nil
		b.font.size = 14
		b.font.color = Color.new(248, 248, 248)
		b.draw_text(411, 341 + RetrodexControls.ink_offset(b, 22), 32, 22, RetrodexControls.label('SELECT')[0, 3], 1)
	end

	CLOSE = ->(b) { RetrodexSlotKeys.draw_top(b, [[410, 2, 'B']]) }
	PICTURES = {
		'Pictures/EBS/megaEvoButton' => lambda do |b|
			[12, 60].each { |y| RetrodexUranium.letter(b, 71, y, 18, 22, 'X', 26, Color.new(248, 248, 248), Color.new(120, 24, 40)) }
		end,
		# Battle (EBUISTYLE 2): mega evolution and back from the moves.
		'Pictures/EBS/nextGen/megaEvoButton' => lambda do |b|
			[26, 70].each { |x| RetrodexUranium.letter(b, x, 20, 12, 20, 'X', 20, Color.new(255, 255, 255), Color.new(21, 15, 24)) }
		end,
		'Pictures/EBS/nextGen/backButton' => lambda do |b|
			RetrodexUranium.letter(b, 26, 21, 12, 19, 'B', 20, Color.new(255, 255, 255), Color.new(85, 31, 27))
		end,
		# "(X) BACK" of a new quest: the disc is filled, B is drawn on it.
		'Pictures/questNewBack' => lambda do |b|
			b.fill_rect(378, 100, 20, 12, Color.new(248, 248, 248))
			b.fill_rect(382, 96, 12, 20, Color.new(248, 248, 248))
			RetrodexUranium.letter(b, 378, 95, 20, 22, 'B', 22, Color.new(48, 72, 200))
		end,
		'Pictures/battleMegaEvo' => RetrodexAfricanvs::PICTURES['Pictures/battleMegaEvo'],
		'Pictures/Voltorb Flip/boardbg' => RetrodexUranium::PICTURES['Voltorb Flip/boardbg'],
		'Pictures/Naming/overlay_controls' => ->(b) { draw_naming(b) },
		'Pictures/pokedexbg' => ->(b) { draw_dex(b) },
		'Pictures/pokedexSearchbg' => CLOSE,
		'Pictures/pokedexEntry' => CLOSE,
		'Pictures/pokedexNest' => CLOSE,
		'Pictures/pokedexForm' => CLOSE,
		'Pictures/mapbg2' => CLOSE,
		'Pictures/mapbg2f' => CLOSE,
		'Pictures/mapbgf' => CLOSE,
		'Pictures/safari' => ->(b) { draw_safari(b) },
		'Titles/start' => ->(b) { RetrodexTGOM.draw_strip(b) },
	}

	def self.game?
		RetrodexControls.game_title =~ /\APok[e\u00e9]mon HGSS: Sevii Islands/i ? true : false
	end

	def self.run
		return unless game?
		patch = RetrodexSource.method(:patch_script)
		patch.call('PSystem_CustomControls', 'Sevii Islands: phone buttons', CONTROLS)
		patch.call('Scene_Map', 'Sevii Islands: X/START menu', RetrodexAfricanvs::SCENE_MAP)
		patch.call('Walk_Run', 'Sevii Islands: hold B to run', RetrodexAfricanvs::RUN)
		patch.call('Speed Up', 'Sevii Islands: hold Y to go faster', SPEED)
		patch.call('DPPt Pause Menu', 'Sevii Islands: X/START close the menu', MENU)
		patch.call('PScreen_Options', 'Sevii Islands: options of the phone', OPTIONS)
		patch.call('Scene_Controls', 'Sevii Islands: phone controls page', replace: RetrodexSolar::HELP)
		patch.call('Transfer Save Files to MKXP', 'Sevii Islands: no Windows program at the start', TRANSFER)
		patch.call('Cable Club #3', 'Sevii Islands: no online server', ONLINE)
		patch.call('PMinigame_TilePuzzles', 'Sevii Islands: tile puzzle keys', TILES)
		patch.call('HGSS Credits Scene', 'Sevii Islands: credits', CREDITS)
		patch.call('EBS #1 Scene', 'Sevii Islands: shiny sparkles with Battle Effects off', SHINY_INTRO)
		patch.call('EBS #2 Animations', 'Sevii Islands: shiny sparkles at the normal speed', SHINY_SLOW)
		patch.call('EBS #0 Battle', 'Sevii Islands: wild double battle with one Pokemon', ONE_POKEMON)
		patch.call('EBS #1 Scene', 'Sevii Islands: one Pokemon sent out', ONE_SENDOUT)
		BUGS.each { |name, changes| patch.call(name, "Sevii Islands: errors of #{name}", changes) }
		RetrodexSource.on_load_data(/Map\d+\.rxdata\z/i) { |map| fix_map(map) }
		RetrodexControls.replace_picture(RetrodexPokeZ::HELP_PICTURE, 512, 384) { |b| RetrodexControls.draw_page(b, RetrodexControls.pick(ROWS), :continue) }
		RetrodexControls.replace_picture(RetrodexSolar::TITLE_PICTURE, 178, 18) { |b| RetrodexGSVitro.draw_title(b) }
		PICTURES.each { |name, draw| RetrodexControls.modify_picture(RetrodexAfricanvs.picture(name)) { |b| draw.call(b) unless RetrodexControls.keyboard? } }
		RetrodexSource.log('Sevii Islands: phone buttons ready')
	rescue Exception => e
		RetrodexSource.log("Sevii Islands changes not set: #{e.class}: #{e.message}")
	end
end
# <<< retrodex-sevii

# >>> retrodex-perseida (tested by modules/retrodex-engine/test/retrodex_games_test.rb)
# Pokemon Perseida Beta 3.05 (Essentials BES-T, by the author of GS Vitro).
# Phone buttons like the other games: X/START menu (was X, phone B), B runs when
# held (was Z), SELECT registered item (was F5), Y turbo in battles (was Alt) and
# the text log on the map (was F), R the quick ball in battle (was B), L the
# battle's information (was M). In the pause menu the map and the quests had only
# a key, M and F: L and X. A, S, D and F chose a move at once: on the phone three
# of them are buttons with something else to do. The other keys of the PC still
# work there. Then the game's own errors, each of which stopped it on the PC too.
# Game files untouched.
module RetrodexPerseida
	ROWS = {
		'it' => [
			[:dpad, 'Muoviti e scorri gli elenchi'],
			['A', 'Interagisci e conferma'],
			['B', 'Indietro. Tienilo premuto per correre'],
			['X', 'Menu (anche START). Nel menu: missioni'],
			['Y', 'Registro dei testi. In lotta: turbo'],
			['L', 'Salta i testi. Nel menu: mappa. In lotta: info'],
			['R', "Orologio Arcano. In lotta: Pok\u00e9 Ball rapida"],
			['SELECT', 'Oggetto registrato. Nel menu: squadra'],
		],
		'en' => [
			[:dpad, 'Move and scroll through lists'],
			['A', 'Interact and confirm'],
			['B', 'Back. Hold it to run'],
			['X', 'Menu (START too). In the menu: quests'],
			['Y', 'Text log. In battle: turbo'],
			['L', 'Skip texts. In the menu: map. In battle: info'],
			['R', "Arcane Clock. In battle: quick Pok\u00e9 Ball"],
			['SELECT', 'Registered item. In the menu: party'],
		],
		'es' => [
			[:dpad, "Mu\u00e9vete y recorre las listas"],
			['A', "Interact\u00faa y confirma"],
			['B', "Atr\u00e1s. Mantenlo pulsado para correr"],
			['X', "Men\u00fa (tambi\u00e9n START). En el men\u00fa: misiones"],
			['Y', 'Registro de textos. En combate: turbo'],
			['L', "Salta los textos. En el men\u00fa: mapa. En combate: info"],
			['R', "Reloj Arcano. En combate: Pok\u00e9 Ball r\u00e1pida"],
			['SELECT', "Objeto registrado. En el men\u00fa: equipo"],
		],
		'fr' => [
			[:dpad, "D\u00e9place-toi et parcours les listes"],
			['A', 'Interagis et confirme'],
			['B', 'Retour. Maintiens-le pour courir'],
			['X', "Menu (START aussi). Dans le menu : qu\u00eates"],
			['Y', 'Journal des textes. En combat : turbo'],
			['L', 'Passe les textes. Menu : carte. En combat : infos'],
			['R', "Horloge Arcane. En combat : Pok\u00e9 Ball rapide"],
			['SELECT', "Objet enregistr\u00e9. Dans le menu : \u00e9quipe"],
		],
	}

	CONTROLS = [
		["      return [0x74] # F5\n", "      return [0x74,0x41] # F5, phone SELECT\n"],
		['ITEMKEYSNAMES = [_INTL("F5"),_INTL("F4"),_INTL("F3")]', 'ITEMKEYSNAMES = RetrodexPerseida.item_names'],
	]
	SCENE_MAP = [
		["    if Input.trigger?(Input::B)\n      unless pbMapInterpreterRunning? || $game_system.menu_disabled",
		 "    if Input.trigger?(Input::A)\n      unless pbMapInterpreterRunning? || $game_system.menu_disabled"],
		["    if Input.trigger?(Input::A)\n      if !pbMapInterpreterRunning? && $PokemonGlobal && $PokemonSystem",
		 "    if Input.trigger?(Input::B)\n      if !pbMapInterpreterRunning? && $PokemonGlobal && $PokemonSystem"],
		# On the phone these two are the registered item and the text log.
		['elsif Input.trigger?(Input::X) && $Trainer.party.length>0', 'elsif RetrodexControls.keyboard? && Input.trigger?(Input::X) && $Trainer.party.length>0'],
		['elsif Input.trigger?(Input::Z) && $Trainer.pokegear', 'elsif RetrodexControls.keyboard? && Input.trigger?(Input::Z) && $Trainer.pokegear'],
	]
	LOG = [["    if Input.trigger?(Input::F)\n      Log.new", "    if Input.trigger?(Input::F) || Input.trigger?(Input::Z)\n      Log.new"]]
	MENU = [
		['if Input.trigger?(Input::F)', 'if Input.trigger?(Input::F) || Input.trigger?(Input::A)'],
		['if Input.trigger?(Input::M)', 'if Input.trigger?(Input::M) || Input.trigger?(Input::L)'],
		# T has the number of F4, so the key written on the icon did nothing.
		['if Input.trigger?(Input::T)', 'if (Input.trigger?(Input::T) || Input.triggerex?(0x54))'],
	]
	# On the phone these are buttons of something else. The same keys in the choice of the command and of the move.
	BATTLE = [
		["      if Input.trigger?(Input::X) #a\n", "      if RetrodexControls.keyboard? && Input.trigger?(Input::X) #a\n"],
		["      elsif Input.trigger?(Input::Y) #s\n", "      elsif RetrodexControls.keyboard? && Input.trigger?(Input::Y) #s\n"],
		["      elsif Input.trigger?(Input::Z) #d\n", "      elsif RetrodexControls.keyboard? && Input.trigger?(Input::Z) #d\n"],
		["      elsif Input.trigger?(Input::F) #f\n", "      elsif RetrodexControls.keyboard? && Input.trigger?(Input::F) #f\n"],
		["      if Input.trigger?(Input::X) #q\n", "      if RetrodexControls.keyboard? && Input.trigger?(Input::X) #q\n"],
		["      elsif Input.trigger?(Input::Y) #w\n        cmd", "      elsif RetrodexControls.keyboard? && Input.trigger?(Input::Y) #w\n        cmd"],
		["      elsif Input.trigger?(Input::Z) #e\n        cmd", "      elsif RetrodexControls.keyboard? && Input.trigger?(Input::Z) #e\n        cmd"],
		["      elsif Input.trigger?(Input::F) #r\n        cmd", "      elsif RetrodexControls.keyboard? && Input.trigger?(Input::F) #r\n        cmd"],
		['if Input.trigger?(Input::B2)', 'if Input.trigger?(Input::B2) || Input.trigger?(Input::R)'],
		*[['if Input.trigger?(Input::M) #M', 'if Input.trigger?(Input::M) || Input.trigger?(Input::L)']] * 2,
		*[['if Input.trigger?(Input::ALT)', 'if RetrodexPerseida.turbo?']] * 2,
	]
	# The last row, "back", registered the item on a key that does not exist (on
	# the phone, with one button, on F4).
	BAG = [['registerCommand!=registerCommands.size', 'registerCommand<registerCommands.size-1']]
	OPTIONS = [
		["       EnumOption.new(_INTL(\"Tecla Correr\")", "       *(RetrodexControls.keyboard? ? [EnumOption] : []).map { |k| k.new(_INTL(\"Tecla Correr\")"],
		["               $PokemonGlobal.runtoggle=false if $PokemonGlobal\n             end\n          }\n       ),", "               $PokemonGlobal.runtoggle=false if $PokemonGlobal\n             end\n          }\n       )},"],
		["       EnumOption.new(_INTL(\"Input de Texto\")", "       *(RetrodexControls.keyboard? ? [EnumOption] : []).map { |k| k.new(_INTL(\"Input de Texto\")"],
		["         proc {|value| $PokemonSystem.input=value }\n       ),", "         proc {|value| $PokemonSystem.input=value }\n       )},"],
	]
	NAMES = [['if $PokemonSystem.input==1 ', 'if $PokemonSystem.input==1 || !RetrodexControls.keyboard? ']]
	CRAFTER = [%w[C A], %w[X B], %w[Z X]].map { |key, button| ["    [\"#{key}: ", "    [RetrodexControls.label('#{button}')+\": "] }
	QUESTS = [[">Q/W:</c2>", ">\#{RetrodexControls.label('L')}/\#{RetrodexControls.label('R')}:</c2>"]]

	BUGS = [
		# The abilities that answer a hit (Wind Power, Electromorphosis, Toxic
		# Debris) look for their owner with a name this function does not have;
		# Seed Sower switches off a terrain that does not exist; Water Bubble and
		# Thermal Exchange curing a burn; the move that changes target in doubles.
		['PokeBattle_Battler', [
			["  def pbEffectsOnDealingDamage(move,user,target,damage)\n", "  def pbEffectsOnDealingDamage(move,user,target,damage)\n    attacker=target\n"],
			["          @battle.field.effects[PBEffects::HoneyTerrain]=0\n", ''],
			["  def pbEffectsAfterHit(user,target,thismove,turneffects)\n", "  def pbEffectsAfterHit(user,target,thismove,turneffects)\n    showMessages=true\n"],
			["showanimation=true,dancercheck=false)\n    realnumhits=0\n", "showanimation=true,dancercheck=false)\n    originalTarget=target\n    realnumhits=0\n"],
		]],
		# Rest with Purifying Salt or Minior's shell; Contrary.
		['PokeBattle_BattlerEffects', [
			["  def pbSleepSelf(duration=-1)\n", "  def pbSleepSelf(duration=-1)\n    showMessages=true\n"],
			["          @battle.pbDisplay(_INTL(\"\u00a1{2} de {1} activado!\",pbThis,PBAbilities.getName(self.ability))) if downanim\n        end\n        if ignoremirror\n          @battle.pbDisplay(_INTL(\"\u00a1{2} de {1} activada!\",attacker.pbThis,PBAbilities.getName(attacker.ability))) if showanim\n",
			 "          @battle.pbDisplay(_INTL(\"\u00a1{2} de {1} activado!\",pbThis,PBAbilities.getName(self.ability))) if showanim\n        end\n        if ignoremirror\n          @battle.pbDisplay(_INTL(\"\u00a1{2} de {1} activada!\",attacker.pbThis,PBAbilities.getName(attacker.ability))) if showanim\n"],
		]],
		['PokeBattle_MoveEffects', [['pbShowAnimation(@id,attacker,opponent,hitnum,alltargets,showanimation) if !didsomething', 'pbShowAnimation(@id,attacker,opponent,hitnum,alltargets,showanimation)']]],
		['PokeBattle_Battle', [
			['!pbIsOpposing?(idsPokemon)', '!pbIsOpposing?(idxPokemon)'],
			['thispkmn.pbThis,movename)', 'thispkmn.pbThis)'],
		]],
		# Cometry's help when the mana is low.
		['Signos_Poderes', [["  def pbApoyoCometry(index)\n", "  def pbApoyoCometry(index)\n    side=(pbIsOpposing?(index)) ? 1 : 0\n    owner=pbGetOwnerIndex(index)\n"]]],
		# Getting on the mount: its music was left out, not the line that plays it.
		['PField_Field', [["  if bikebgm\n", "  if false\n"]]],
		# The special candy never raised the HP: a sixth of its own code.
		['PItem_ItemEffects', [
			["DulceR = rand(5)\n", "DulceR = rand(6)\n"],
			['scene.pbIsOpposing?(attacker.index)', 'battler.battle.pbIsOpposing?(battler.index)'],
		]],
		['PScreen_Storage', [['getCurrentStorage.pbDelete(pkmn)', 'getCurrentStorage.pbDelete(box,index)']]],
		# Lines left from the tests of the game.
		['PField_BerryPlants', [
			["p \"here\",berryData,@oldstage if Input.trigger?(Input::CTRL)\n", "\n"],
			["p berryData if Input.trigger?(Input::CTRL)\n", "\n"],
		]],
	]
	START = [["def pbCallTitle #:nodoc:\n", "RetrodexPerseida.ready\ndef pbCallTitle #:nodoc:\n"]]

	# What the events ask for and this version does not have. Pokemon whose cry
	# is played and items that are given: number 0, for the game "none".
	NO_POKEMON = %i[LUXOSHI UMBROXI FIREGLYPH DOGQUA PSYDUCK2]
	NO_ITEMS = %i[DISFRAZPL DISFRAZP DISFRAZS DISFRAZF DISFRAZH DISFRAZA DISFRAZE DISFRAZHA GRANBAYA EVOCLAW]
	# The sixth gym's leader was given a new name in the dialogues only: his
	# battle did not start, and the story ended there.
	LEADER = { 'Ignatius' => 'Belenus' }

	module Compat
		private

		# The other two functions of the old quests answer nothing, on purpose.
		def pbCompletedQuest?(*) true end
		# Only the party's icons on the screen of one Pokemon Center.
		def pbPokemonCenterIcons(*) nil end
	end

	# Battles on the net: taken out of the game, not out of its menus.
	module NoPvp
		def self.open
			english = ($PokemonSystem.language rescue 0) == 1
			Kernel.pbMessage(english ? 'Online battles are not available.' : "Los combates en l\u00ednea no est\u00e1n disponibles.")
		end
	end

	module Trainers
		def pbLoadTrainer(type, name, *rest, **more)
			now = LEADER[name]
			found = super(type, now || name, *rest, **more)
			found[0].name = name if now && found && found[0]
			found
		end
	end

	# Once every script is loaded, before the title.
	def self.ready
		missing = ->(mod, names) { names.each { |n| mod.const_set(n, 0) unless mod.const_defined?(n) } }
		missing.(PBSpecies, NO_POKEMON)
		missing.(PBItems, NO_ITEMS)
		if !PBTrainers.const_defined?(:IGNATIUS) && PBTrainers.const_defined?(:BELENUS)
			PBTrainers.const_set(:IGNATIUS, PBTrainers::BELENUS)
			Object.prepend(Trainers)
		end
		Object.include(Compat)
		Object.const_set(:PVP, NoPvp) unless Object.const_defined?(:PVP)
	rescue Exception => e
		RetrodexSource.log("Perseida: names not added: #{e.class}: #{e.message}")
	end

	# Taking away an item that does not exist is an error, not "none".
	def self.fix_map(map)
		RetrodexSource.each_list(map) { |list| list.reject! { |c| c.code == 355 && c.parameters[0].to_s.strip == '$PokemonBag.pbDeleteItem(:GRANBAYA)' } }
	end

	def self.item_names
		RetrodexControls.keyboard? ? ["#{RetrodexControls.label('SELECT')} / F5", 'F4', 'F3'] : ['SELECT']
	end

	def self.turbo?
		Input.trigger?(Input::ALT) || Input.trigger?(Input::Z)
	end

	# The small key drawn on the game's icons, 22 dots wide: the phone's button.
	def self.draw_key(b, x, y, name)
		b.fill_rect(x + 2, y + 2, 18, 16, Color.new(232, 232, 232))
		b.font.name = 'Power Clear' rescue nil
		b.font.bold = true rescue nil
		b.font.size = 18
		b.font.color = Color.new(72, 72, 72)
		b.draw_text(x - 4, y + 2 + RetrodexControls.ink_offset(b, 16), 30, 16, name, 1)
	end

	def self.icon(name)
		->(b) { name ? draw_key(b, 40, 40, name) : b.clear_rect(40, 40, 22, 22) }
	end

	WHITE = Color.new(255, 255, 255)
	PICTURES = {
		'Pictures/menu/Menu_pokeball' => icon(nil),
		'Pictures/menu/Menu_pokegear' => icon('Y'),
		'Pictures/menu/Menu_reloj' => icon('R'),
		'Pictures/menu/Menu_bag' => icon(nil),
		'Pictures/menu/Menu_save' => icon(nil),
		'Pictures/menu/Menu_star' => icon(nil),
		'Pictures/menu/menu_icons_red' => ->(b) { draw_key(b, 62, 350, 'L'); draw_key(b, 158, 350, 'X') },
		'Pictures/Battle/infoButton' => ->(b) { draw_key(b, 2, 6, 'L') },
		'Pictures/Battle/shortBall' => ->(b) { draw_key(b, 42, 6, 'R') },
		'Pictures/Battle/battleCometry' => ->(b) { draw_cometry(b) },
		'Pictures/Battle/battlezodiac' => ->(b) { RetrodexUranium.letter(b, 138, 12, 20, 22, 'X', 30, Color.new(161, 235, 255)) },
		'Pictures/Battle/battleMegaEvo' => ->(b) { draw_mega(b) },
		'Pictures/namingControls' => ->(b) { RetrodexGSVitro.draw_naming(b) },
		'Pictures/Voltorb Flip/boardbg' => RetrodexUranium::PICTURES['Voltorb Flip/boardbg'],
		'Pictures/Mining/miningbg' => ->(b) { draw_mining(b) },
		'Pictures/Bolsa/bagReg0' => ->(b) { RetrodexGSVitro.draw_mark(b, 'SEL') },
		'Pictures/Pokedex/pokedexbg' => ->(b) { draw_dex(b) },
	}

	# "Z" in the balloon.
	def self.draw_cometry(b)
		b.fill_rect(74, 12, 18, 22, Color.new(245, 243, 218))
		RetrodexGadir.letter(b, 74, 12, 18, 22, 'X', 26, Color.new(80, 44, 96))
	end

	# "Z" on the colours, which change only from left to right.
	def self.draw_mega(b)
		(6...28).each { |y| b.blt(126, y, b, Rect.new(126, 4, 20, 1)) }
		RetrodexGadir.letter(b, 126, 6, 20, 22, 'X', 28, WHITE)
	end

	# "Pulsa Z" over the tools.
	def self.draw_mining(b)
		RetrodexUranium.letter(b, 484, 2, 16, 18, 'X', 20, WHITE, Color.new(0, 0, 0))
	end

	# "F5" before the lens and SEARCH.
	def self.draw_dex(b)
		b.fill_rect(26, 351, 22, 16, b.get_pixel(24, 358))
		b.font.name = 'Power Clear' rescue nil
		b.font.bold = false rescue nil
		b.font.size = 16
		b.font.color = WHITE
		b.draw_text(16, 350 + RetrodexControls.ink_offset(b, 18), 40, 18, 'SEL', 1)
	end

	def self.game?
		RetrodexControls.game_title =~ /\APok[e\u00e9]mon Perseida\b/i ? true : false
	end

	def self.run
		return unless game?
		patch = RetrodexSource.method(:patch_script)
		BUGS.each { |name, changes| patch.call(name, "Perseida: errors of #{name}", changes) }
		patch.call('Main', 'Perseida: names the events ask for', START)
		patch.call('PSystem_Controls', 'Perseida: SELECT is F5', CONTROLS)
		patch.call('Scene_Map', 'Perseida: X/START menu', SCENE_MAP)
		patch.call('Walk_Run', 'Perseida: hold B to run', RetrodexAfricanvs::RUN)
		patch.call('TextLog Kyu', 'Perseida: Y text log', LOG)
		patch.call('Menu_Base', 'Perseida: map and quests in the pause menu', MENU)
		patch.call('NewBattle_WSED_Commands', 'Perseida: battle buttons', BATTLE)
		patch.call('PScreen_Bag', 'Perseida: registering an item', BAG)
		patch.call('PScreen_Options', 'Perseida: no PC keyboard options', OPTIONS)
		patch.call('Extras', 'Perseida: names with the letter grid', NAMES)
		patch.call('Item Crafter', 'Perseida: buttons of the workshop', CRAFTER)
		patch.call('Quest_UI', 'Perseida: buttons of the quests', QUESTS)
		RetrodexSource.on_load_data(/Map\d+\.rxdata\z/i) { |map| fix_map(map) }
		PICTURES.each { |name, draw| RetrodexControls.modify_picture(RetrodexAfricanvs.picture(name)) { |b| draw.call(b) unless RetrodexControls.keyboard? } }
		RetrodexControls.replace_picture(RetrodexAfricanvs.picture('Titles/pokestart'), 178, 20) { |b| RetrodexGSVitro.draw_title(b) }
		RetrodexControls.replace_picture(RetrodexAfricanvs.picture('Titles/start'), 512, 32) { |b| RetrodexGSVitro.draw_title(b, true) }
		RetrodexSource.log('Perseida: phone buttons ready')
	rescue Exception => e
		RetrodexSource.log("Perseida changes not set: #{e.class}: #{e.message}")
	end
end
# <<< retrodex-perseida

# >>> retrodex-infinitefusion (tested by modules/retrodex-engine/test/retrodex_games_test.rb)
# Pokemon Infinite Fusion 6.9.5 (Essentials 19.1, scripts in Data/Scripts/**/*.rb).
# Phone buttons like the other games: X/START menu (was B), B runs when held (was
# X), Y the game's own speed (was SELECT), SELECT the registered items (was Y).
# Its controls for PC controllers are not copied: they are for another program,
# and it asked to start the game again. The list of the Pokedex entries, 23 MB,
# was downloaded at every start: now once a week. Game files untouched.
module RetrodexInfiniteFusion
	ROWS = {
		'it' => [
			[:dpad, 'Muoviti e scorri gli elenchi'],
			['A', 'Interagisci e conferma'],
			['B', 'Indietro. Tienilo premuto per correre'],
			['X', 'Apri il menu (anche START). Liste: ordina, cerca'],
			['Y', "Velocit\u00e0 del gioco (Opzioni: tieni o premi)"],
			['L', 'Pagina su negli elenchi, Box precedente'],
			['R', "Pagina gi\u00f9 negli elenchi, Box successivo"],
			['SELECT', 'Oggetti registrati. Nei Box: nome del Box'],
		],
		'en' => [
			[:dpad, 'Move and scroll through lists'],
			['A', 'Interact and confirm'],
			['B', 'Back. Hold it to run'],
			['X', 'Open the menu (START too). Lists: sort, search'],
			['Y', 'Game speed (Options: hold or toggle)'],
			['L', 'Page up in lists, previous Box'],
			['R', 'Page down in lists, next Box'],
			['SELECT', 'Registered items. In the Boxes: Box name'],
		],
		'es' => [
			[:dpad, "Mu\u00e9vete y recorre las listas"],
			['A', "Interact\u00faa y confirma"],
			['B', "Atr\u00e1s. Mantenlo pulsado para correr"],
			['X', "Abre el men\u00fa (tambi\u00e9n START). Listas: ordenar"],
			['Y', 'Velocidad del juego (Opciones: mantener o pulsar)'],
			['L', "P\u00e1gina arriba en las listas, Caja anterior"],
			['R', "P\u00e1gina abajo en las listas, Caja siguiente"],
			['SELECT', 'Objetos registrados. En las Cajas: su nombre'],
		],
		'fr' => [
			[:dpad, "D\u00e9place-toi et parcours les listes"],
			['A', 'Interagis et confirme'],
			['B', 'Retour. Maintiens-le pour courir'],
			['X', 'Ouvre le menu (START aussi). Listes : trier'],
			['Y', 'Vitesse du jeu (Options : maintenir ou appuyer)'],
			['L', "Page pr\u00e9c\u00e9dente des listes, Bo\u00eete pr\u00e9c\u00e9dente"],
			['R', "Page suivante des listes, Bo\u00eete suivante"],
			['SELECT', "Objets enregistr\u00e9s. Dans les Bo\u00eetes : leur nom"],
		],
	}

	SCENE_MAP = [
		["      elsif Input.trigger?(Input::BACK)\n        unless $game_system.menu_disabled || $game_player.moving?\n",
		 "      elsif Input.trigger?(Input::ACTION)\n        unless $game_system.menu_disabled || $game_player.moving?\n"],
	]
	RUN = [
		["($PokemonSystem.runstyle == 1) ^ Input.press?(Input::ACTION)", "($PokemonSystem.runstyle == 1) ^ Input.press?(Input::BACK)"],
		["return Input.press?(Input::ACTION) ? 5 : 5.6", "return Input.press?(Input::BACK) ? 5 : 5.6"],
	]
	# X/START close the menu they opened, like B.
	MENU = [["      if Input.trigger?(Input::BACK)\n        ret = -1\n", "      if Input.trigger?(Input::BACK) || Input.trigger?(Input::ACTION)\n        ret = -1\n"]]
	# Held, the game's speed would multiply Retrodex's own.
	SPEED = [["      if Input.press?(Input::X) && $CanToggle\n", "      if Input.press?(Input::X) && $CanToggle && RetrodexSpeed.speed == 1\n"]]
	KEYBINDINGS = [["  def copyKeybindings\n", "  def copyKeybindings\n    return\n"]]
	DEX = [["def updateCustomDexFile\n", "def updateCustomDexFile\n  return if RetrodexInfiniteFusion.recent?(Settings::CUSTOM_DEX_ENTRIES_PATH)\n"]]
	# Its data are covered with a key, taken away a byte at a time: seconds of
	# black screen at every start.
	COVER = [["    data.bytes.each_with_index.map { |b, i| b ^ ENCRYPTION_KEY[i % ENCRYPTION_KEY.length] }.pack(\"C*\")\n", "    RetrodexInfiniteFusion.xor(data, ENCRYPTION_KEY)\n"]]
	PART = 1 << 16
	# The 236,502 drawn fusions, read again from their list for every trainer of
	# a randomized game and for every question of a quiz.
	FUSIONS = [["redownload_file = false)\n  speciesList = []\n", "redownload_file = false)\n  drawn = RetrodexInfiniteFusion.fusions(Settings::CUSTOM_SPRITES_FILE_PATH, NB_POKEMON)\n  return drawn if drawn\n  speciesList = []\n"]]
	# The game writes its pictures one dot at a time: 2 seconds for the tiles of
	# a sea on a PC. The engine writes the same picture at once.
	SAVE_PICTURE = [["  def save_to_png(filename)\n", "  def save_to_png(filename)\n    return if RetrodexInfiniteFusion.save_picture(self, filename)\n"]]
	# Wild Pokemon of the events (all those under the sea, the Kinglers of the
	# Fishing Guru's brother, Milotic) are asked for as PBSpecies::KINGLER, and
	# only some names are written there: the others stopped the event.
	SPECIES = [["module PBSpecies\n", "module PBSpecies\n  def self.const_missing(name)\n    GameData::Species.exists?(name) ? name : super\n  end\n\n"]]
	# Authors and variants of the drawings: a list of 6.5 MB, read line by line
	# for each Pokemon met or shown (a second each time on a PC).
	VARIANTS = [["def map_alt_sprite_letters_for_pokemon(spriteName)\n  alt_sprites = {}\n", "def map_alt_sprite_letters_for_pokemon(spriteName)\n  found = RetrodexInfiniteFusion.variants(Settings::CREDITS_FILE_PATH, spriteName)\n  return found if found\n  alt_sprites = {}\n"]]
	AUTHOR = [["def getSpriteCredits(spriteName)\n", "def getSpriteCredits(spriteName)\n  row = RetrodexInfiniteFusion.credit(Settings::CREDITS_FILE_PATH, spriteName)\n  return (row[1] if row.is_a?(Array)) unless row.nil?\n"]]
	# The same list of drawn fusions that the start read line by line.
	DRAWN = [["    sprite_index = {}\n    File.foreach(Settings::CUSTOM_SPRITES_FILE_PATH) do |line|", "    sprite_index = RetrodexInfiniteFusion.drawn(Settings::CUSTOM_SPRITES_FILE_PATH)\n    (sprite_index.empty? ? File.foreach(Settings::CUSTOM_SPRITES_FILE_PATH) : []).each do |line|"]]
	# The list of the variants is newer than the drawings in the game, which are
	# downloaded when met: without network the Pokemon was invisible.
	DRAWING = [["bitmap = load_bitmap_from_spritesheet(pif_sprite)", "bitmap = RetrodexInfiniteFusion.drawing(self, pif_sprite)"]]
	# The first film looks at A once every two frames: half the presses were lost.
	FILM = [["break if Input.trigger?(Input::C) && @canStopEarly", "break if Input.press?(Input::C) && @canStopEarly"]]
	TITLE_PICTURE = %r{Titles/gen1_bg(?:\.png)?\z}i
	WEEK = 7 * 24 * 3600

	# The game reads its Z (registered items) on phone Y and its X (speed) on SELECT.
	module Buttons
		%i[trigger? repeat? release?].each do |m|
			define_method(m) { |b, *rest| super(RetrodexInfiniteFusion.swap(b), *rest) }
		end

		# The Magic Boots, a prize of the end, walk through walls with Ctrl: R.
		def press?(b, *rest)
			return true if super(RetrodexInfiniteFusion.swap(b), *rest)
			b == Input::CTRL && $DEBUG ? super(Input::R, *rest) : false
		end
	end

	# Connected to a network that lets nothing through, each request of the game
	# (settings at the start, drawings of the Pokemon met) held the picture still
	# for 21 seconds on a PC and two minutes on a phone. Now the server has a few
	# seconds to show up, and after a failure the game is offline for a while.
	module Online
		%i[get post post_body].each do |name|
			define_method(name) do |url, *rest|
				raise RetrodexOffline::NoAnswer, 'no answer' unless RetrodexInfiniteFusion.answers?(url)
				start = RetrodexInfiniteFusion.clock
				begin
					super(url, *rest)
				rescue StandardError
					RetrodexInfiniteFusion.silent! if RetrodexInfiniteFusion.clock - start > PATIENCE
					raise
				end
			end
		end
	end
	PATIENCE = 4
	SILENCE = 120
	@hosts = {}
	@silent = nil

	def self.clock
		Process.clock_gettime(Process::CLOCK_MONOTONIC)
	end

	def self.silent!
		@silent = clock
		RetrodexSource.log('Infinite Fusion: the server does not answer, offline for a while')
	end

	def self.answers?(url)
		return false if @silent && clock - @silent < SILENCE
		return false if @try&.alive? # still looking the name up: no request with another thread at work
		secure, host, port = url.to_s.match(%r{\Ahttp(s?)://([^/:]+)(?::(\d+))?}i)&.captures
		return true if host.nil? || (@hosts[host] && clock - @hosts[host] < SILENCE)
		begin
			require 'socket'
		rescue LoadError
			return true
		end
		start = clock
		@try = Thread.new do
			Socket.tcp(host, (port || (secure.empty? ? 80 : 443)).to_i, connect_timeout: PATIENCE) { true }
		rescue StandardError
			false
		end
		found = @try.join(PATIENCE + 1) && @try.value
		@try.kill
		found ? @hosts[host] = clock : (silent! if clock - start >= PATIENCE - 1)
		found ? true : false
	end

	def self.swap(key)
		return Input::X if key == Input::Z
		return Input::Z if key == Input::X
		key
	end

	# The same, a big number at a time. The key is 16 bytes, PART a multiple of it.
	def self.xor(data, key)
		hex = key.pack('C*').unpack1('H*') * (PART / key.length)
		whole = hex.to_i(16)
		out = String.new(capacity: data.bytesize)
		(0...data.bytesize).step(PART) do |i|
			part = data.byteslice(i, PART).unpack1('H*')
			cover = part.length == hex.length ? whole : hex[0, part.length].to_i(16)
			out << [(part.to_i(16) ^ cover).to_s(16).rjust(part.length, '0')].pack('H*')
		end
		out
	end

	# "12.34a.png": head 12 on body 34, as the number the game gives to a fusion.
	def self.fusions(path, base)
		return nil unless (size = File.size?(path))
		if @fusions.nil? || @fusions_of != [path, size]
			most = base * base + base
			@fusions = File.read(path).each_line.filter_map do |name|
				dot = name.index('.') or next
				number = name[dot + 1, 4].to_i * base + name.to_i
				number if number.between?(1, most)
			end
			@fusions_of = [path, size]
		end
		@fusions.dup
	end

	# The list of the authors as one text, each line after a line break. As
	# bytes, so that looking for a name takes some milliseconds.
	def self.authors(path)
		stamp = [path, File.size(path), File.mtime(path)]
		if @authors.nil? || @authors_of != stamp
			@authors = "\n".b + File.binread(path)
			@authors_of = stamp
		end
		@authors
	end

	# Lines that start with name, cut in fields.
	def self.author_lines(path, name)
		text = authors(path)
		start = "\n#{name}".b
		at = 0
		while (at = text.index(start, at))
			stop = text.index("\n".b, at + 1) || text.bytesize
			yield text.byteslice(at + 1, stop - at - 1).force_encoding('UTF-8').scrub.strip.split(',')
			at = stop
		end
	end

	# {letters => 'main', 'alt' or 'temp'} of the drawings called name.
	def self.variants(path, name)
		found = {}
		author_lines(path, name) do |row|
			letters = row[0][name.length..-1]
			found[letters] = row[2] if letters.match?(/\A[a-zA-Z]*\z/)
		end
		found
	rescue Exception => e
		RetrodexSource.log("Infinite Fusion variants: #{e.class}: #{e.message}")
		nil
	end

	# The line of one drawing, false when it has none, nil after a failure.
	def self.credit(path, name)
		author_lines(path, "#{name},") { |row| return row }
		false
	rescue Exception => e
		RetrodexSource.log("Infinite Fusion authors: #{e.class}: #{e.message}")
		nil
	end

	# {:B34H12 => ['', 'a']}: the letters of the drawings of each fusion.
	def self.drawn(path)
		list = {}
		File.read(path).scan(/^[ \t]*(\d+)\.(\d+)([a-zA-Z]*)\.png[ \t]*\r?$/) do |head, body, letters|
			(list[:"B#{body.to_i}H#{head.to_i}"] ||= []) << letters
		end
		list
	rescue Exception => e
		RetrodexSource.log("Infinite Fusion drawings: #{e.class}: #{e.message}")
		{}
	end

	def self.empty?(bitmap)
		[4, 1].each do |step|
			0.step(bitmap.height - 1, step) do |y|
				0.step(bitmap.width - 1, step) { |x| return false if bitmap.get_pixel(x, y).alpha > 0 }
			end
		end
		true
	end

	# The drawing, or the main one of that Pokemon when it is not there yet.
	# Without either, the game puts a fusion together by itself.
	def self.drawing(sheets, sprite)
		bitmap = sheets.load_bitmap_from_spritesheet(sprite)
		return bitmap if bitmap.nil? || sprite.type == :AUTOGEN || !empty?(bitmap)
		main = nil
		unless sprite.alt_letter.to_s.empty?
			first = sprite.dup
			first.alt_letter = ''
			main = sheets.load_bitmap_from_spritesheet(first) rescue nil
		end
		return main if main && !empty?(main)
		sprite.type == :CUSTOM ? nil : bitmap
	end

	# The title says "F1" next to a keyboard: a phone has none. The sky from
	# above and below closes over it.
	def self.erase(bitmap, columns, top, bottom)
		columns.each do |x|
			a, b = bitmap.get_pixel(x, top), bitmap.get_pixel(x, bottom)
			(top + 1...bottom).each do |y|
				k = (y - top).fdiv(bottom - top)
				bitmap.set_pixel(x, y, Color.new(a.red + (b.red - a.red) * k, a.green + (b.green - a.green) * k, a.blue + (b.blue - a.blue) * k))
			end
		end
	end

	def self.save_picture(bitmap, filename)
		path = File.expand_path(filename)
		File.delete(path) if File.exist?(path)
		bitmap.to_file(path)
		!!File.size?(path)
	rescue Exception
		false
	end

	def self.recent?(path)
		File.size?(path) && Time.now - File.mtime(path) < WEEK ? true : false
	rescue StandardError
		false
	end

	def self.game?
		RetrodexControls.game_title =~ /\Ainfinitefusion\z/i ? true : false
	end

	def self.run
		return unless game?
		Input.singleton_class.prepend(Buttons)
		HTTPLite.singleton_class.prepend(Online) if defined?(HTTPLite)
		patch = RetrodexSource.method(:patch_file)
		patch.call('000_Encryption.rb', 'Infinite Fusion: data read at once', COVER)
		patch.call('002_Scene_Map.rb', 'Infinite Fusion: X/START menu', SCENE_MAP)
		patch.call('010_Game_Player_Visuals.rb', 'Infinite Fusion: hold B to run', RUN)
		patch.call('001_UI_PauseMenu.rb', 'Infinite Fusion: X/START close the menu', MENU)
		patch.call('Spped Up.rb', 'Infinite Fusion: one speed at a time', SPEED)
		patch.call('013_UI_Load.rb', 'Infinite Fusion: no controls of PC controllers', KEYBINDINGS)
		patch.call('HttpCalls.rb', 'Infinite Fusion: Pokedex entries once a week', DEX)
		patch.call('randomizer gym leader edit.rb', 'Infinite Fusion: list of the fusions kept', FUSIONS)
		patch.call('Movie.rb', 'Infinite Fusion: A skips the film', FILM)
		patch.call('MarinUtilities.rb', 'Infinite Fusion: pictures written at once', SAVE_PICTURE)
		patch.call('PBSpecies.rb', 'Infinite Fusion: Pokemon of the events', SPECIES)
		RetrodexNewPictures.prepare
		patch.call('FusionSprites.rb', 'Infinite Fusion: variants found at once', VARIANTS)
		patch.call('002_PIFSpriteExtracter.rb', 'Infinite Fusion: no invisible Pokemon', DRAWING)
		patch.call('SpriteCreditsUtils.rb', 'Infinite Fusion: authors found at once', AUTHOR)
		patch.call('001_StartGame.rb', 'Infinite Fusion: list of the drawings', DRAWN)
		patch.call('002_UI_Controls.rb', 'Infinite Fusion: phone controls page', :replace, RetrodexUT::CONTROLS)
		RetrodexControls.replace_picture(RetrodexUT::HELP_PICTURE, 512, 384) do |b|
			RetrodexControls.draw_page(b, RetrodexControls.pick(ROWS), :continue)
		end
		RetrodexControls.modify_picture(TITLE_PICTURE) { |b| erase(b, 14..80, 8, 46) unless RetrodexControls.keyboard? }
		RetrodexControls.modify_picture(RetrodexUT::NAMING_PICTURE) { |b| RetrodexFireAsh.draw_naming(b) }
		RetrodexSource.log('Infinite Fusion: phone buttons ready')
	rescue Exception => e
		RetrodexSource.log("Infinite Fusion changes not set: #{e.class}: #{e.message}")
	end
end
# <<< retrodex-infinitefusion

# >>> retrodex-reminiscencia (tested by modules/retrodex-engine/test/retrodex_games_test.rb)
# Pokemon Reminiscencia V2.3 (Essentials BES-T, Spanish, English and Chinese).
# Its scripts are read from Data/export. Phone buttons like the other games:
# X/START menu (was X, phone B), B runs when held (was Z), SELECT registered
# item (was F5), Y turbo (was Alt), R text log (was F), L held skips the texts
# (was V). The screens with a letter of their own (T, S, 1 to 4) had no button
# at all: they are on L, R, X and SELECT, and the pictures and the texts say so.
# The keys of the PC still work there. Then the game's own errors, each of which
# stopped it on the PC too. Game files untouched.
module RetrodexReminiscencia
	ROWS = {
		'it' => [
			[:dpad, 'Muoviti e scorri gli elenchi'],
			['A', 'Interagisci e conferma'],
			['B', 'Indietro. Tienilo premuto per correre'],
			['X', "Menu (anche START). Nel menu: aiuto"],
			['Y', "Velocit\u00e0 del gioco"],
			['L', 'Tieni premuto: salta i testi. Nel menu: viaggio'],
			['R', "Registro dei testi. Nei dati: abilit\u00e0"],
			['SELECT', 'Oggetto registrato. In squadra: primo posto'],
		],
		'en' => [
			[:dpad, 'Move and scroll through lists'],
			['A', 'Interact and confirm'],
			['B', 'Back. Hold it to run'],
			['X', 'Menu (START too). In the menu: help'],
			['Y', 'Game speed'],
			['L', 'Hold: skip texts. In the menu: travel'],
			['R', 'Text log. In the summary: ability'],
			['SELECT', 'Registered item. In the party: first place'],
		],
		'es' => [
			[:dpad, "Mu\u00e9vete y recorre las listas"],
			['A', "Interact\u00faa y confirma"],
			['B', "Atr\u00e1s. Mantenlo pulsado para correr"],
			['X', "Men\u00fa (tambi\u00e9n START). En el men\u00fa: ayuda"],
			['Y', 'Velocidad del juego'],
			['L', "Mantenlo: salta los textos. En el men\u00fa: viaje"],
			['R', 'Registro de textos. En los datos: habilidad'],
			['SELECT', 'Objeto registrado. En el equipo: primer lugar'],
		],
		'fr' => [
			[:dpad, "D\u00e9place-toi et parcours les listes"],
			['A', 'Interagis et confirme'],
			['B', 'Retour. Maintiens-le pour courir'],
			['X', 'Menu (START aussi). Dans le menu : aide'],
			['Y', 'Vitesse du jeu'],
			['L', 'Maintiens-le : passe les textes. Menu : voyage'],
			['R', "Journal des textes. R\u00e9sum\u00e9 : talent"],
			['SELECT', "Objet enregistr\u00e9. \u00c9quipe : premi\u00e8re place"],
		],
	}

	HOLD = [['$PokemonGlobal.runtoggle) : Input.press?(Input::A)', '$PokemonGlobal.runtoggle) : Input.press?(Input::B)']]
	F5 = ['Input.trigger?(Input::F5)', '(Input.trigger?(Input::F5) || Input.trigger?(Input::X))']
	T_IS_L = ['if Input.triggerex?(0x54)', 'if Input.triggerex?(0x54) || RetrodexReminiscencia.use_l?']
	PAGES = [
		['if Input.triggerex?(0x53)', 'if Input.triggerex?(0x53) || Input.trigger?(Input::R)'],
		['if Input.triggerex?(0x41)', 'if Input.triggerex?(0x41) || Input.trigger?(Input::L)'],
	]
	MOVE = "        @infomove=true\n        @infohab=false\n        drawPageOne(@pokemon)\n      end\n"

	FILES = {
		'0530 Scene_Map' => ['X/START menu', [
			["    if Input.trigger?(Input::B)\n      unless pbMapInterpreterRunning? or $game_system.menu_disabled",
			 "    if Input.trigger?(Input::A)\n      unless pbMapInterpreterRunning? or $game_system.menu_disabled"],
			["    if Input.trigger?(Input::A)\n      if !pbMapInterpreterRunning? && $PokemonGlobal && $PokemonSystem",
			 "    if Input.trigger?(Input::B)\n      if !pbMapInterpreterRunning? && $PokemonGlobal && $PokemonSystem"],
			F5,
		]],
		'0170 Game_Character' => ['steps of the run with B', HOLD],
		'0200 Walk_Run' => ['hold B to run', HOLD],
		'0500 Messages' => ['hold L to skip the texts', [['if Input.pressex?(0x56)', 'if Input.pressex?(0x56) || RetrodexReminiscencia.skip?']]],
		'1910 Textlog' => ['R text log', [['if Input.triggerex?(0x46)', 'if Input.triggerex?(0x46) || Input.trigger?(Input::R)']]],
		'2150 Menu Pausa_NEW' => ['buttons of the pause menu', [T_IS_L, ['if Input.triggerex?(0x53)', 'if Input.triggerex?(0x53) || Input.trigger?(Input::A)']]],
		'2100 PScreen_Summary_NEW' => ['buttons of the summary', [
			["      if Input.triggerex?(0x31)\n", "      if Input.trigger?(Input::L)\n        @chosenmove=@infomove ? (@chosenmove+1)%4 : 0\n#{MOVE}      if Input.triggerex?(0x31)\n"],
			['if Input.triggerex?(0x54)', 'if Input.triggerex?(0x54) || Input.trigger?(Input::R)'],
		]],
		'2110 PScreen_Party_NEW' => ['buttons of the party', [
			['if Input.triggerex?(0x31) &&', 'if (Input.triggerex?(0x31) || Input.trigger?(Input::X)) &&'],
			T_IS_L,
		]],
		'1720 GiveRandomPoke' => ['L opens the bag', [T_IS_L]],
		'2473 Dating Sim Task Screen' => ['L and R change page (tasks)', PAGES],
		'2474 Dating Sim Build Screen' => ['L and R change page (objects)', PAGES],
		'2476 Dating Sim Support Screen' => ['L and R change page (friendship)', PAGES],
		'2571 PostGameStuff' => ['X skips a scene', [['if Input.triggerex?(0x53)', 'if Input.triggerex?(0x53) || Input.trigger?(Input::A)']]],
		'0510 TextEntry' => ['names with the letter grid', [
			['  if USEKEYBOARDTEXTENTRY', '  if USEKEYBOARDTEXTENTRY && RetrodexControls.keyboard?'],
			F5,
			# Made for 512x384: in the middle of the game's 640x480.
			["    @viewport=Viewport.new(0,0,Graphics.width,Graphics.height)\n    @viewport.z=99999\n    @helptext=helptext\n    @helper=CharacterEntryHelper.new(initialText)\n    @bitmaps=[\n",
				"    @viewport=Viewport.new((Graphics.width-512)/2,(Graphics.height-384)/2,512,384)\n    @viewport.z=99999\n    @helptext=helptext\n    @helper=CharacterEntryHelper.new(initialText)\n    @bitmaps=[\n"],
		]],
		# The list of the PC's keys: the page of the buttons.
		'2171 Ayudas UI' => ['page of the buttons in the help', [["      when 0\n        hideoptions\n", "      when 0\n        return RetrodexKeysPage.show\n        hideoptions\n"]]],
		'2172 Pantalla Final y Controles' => ['page of the buttons in a new game', [["def showControles\n", "def showControles\n    return RetrodexKeysPage.show(true)\n"]]],
		# The turbo's picture was loaded again at every frame.
		'2597 Turbo Anim' => ['one picture of the turbo', [
			["        elsif @button\n", "        elsif @button && @retrodex_turbo != $GameSpeed\n"],
			["        $buttonframes += 1\n", "        @retrodex_turbo = $GameSpeed\n        $buttonframes += 1\n"],
		]],
	}

	BUGS = {
		# In battle every picture copied each Pokemon twice and drew its leaning
		# shadow again, row by row, and all of them waited for Ruby to free
		# them: the memory grew by over a gigabyte in a minute.
		'1190 Pokemon_Sprites' => [
			["      self.bitmap=@isSubstitute ? @substitute.bitmap.clone : @_iconbitmap.bitmap.clone\n",
				"      RetrodexReminiscencia.battler(self,@isSubstitute ? @substitute : @_iconbitmap)\n"],
			["      @shadow.bitmap=@isSubstitute ? @substitute.bitmap.clone : @_iconbitmap.bitmap.clone\n", "\n"],
			["      @shadow.skew(70)\n", "      RetrodexReminiscencia.shadow(@shadow,@isSubstitute ? @substitute : @_iconbitmap)\n"],
		],
		# The move that changes target in doubles (Dragon Darts).
		'0760 PokeBattle_Battler' => [["showanimation=true,dancercheck=false)\n    realnumhits=0\n", "showanimation=true,dancercheck=false)\n    originalTarget=target\n    realnumhits=0\n"]],
		# Rest with Minior's shell.
		'0770 PokeBattle_BattlerEffects' => [["  def pbSleepSelf(duration=-1)\n", "  def pbSleepSelf(duration=-1)\n    showMessages=true\n"]],
		# Chatter, Wake-Up Slap on a Komala, Power Shift.
		'0790 PokeBattle_MoveEffects' => [
			["    if attacker.pokemon && attacker.pokemon.chatter\n      return attacker.pokemon.chatter.intensity*10/127\n    end\n", ''],
			['isConst(opponent.species,PBSpecies,:KOMALA)', 'isConst?(opponent.species,PBSpecies,:KOMALA)'],
			["    attacker.effects[PBEffects::PowerShift]=!attacker.effects[PBEffects::PowerShift]\n", ''],
		],
		# Changing a Pokemon held by Octolock; running where it is not allowed.
		'0800 PokeBattle_Battle' => [
			['thispkmn.pbThis,movename)', 'thispkmn.pbThis)'],
			['!pbIsOpposing?(idsPokemon)', '!pbIsOpposing?(idxPokemon)'],
		],
		# Flash: the badge it asks for has no number in this game.
		'0970 PField_HiddenMoves' => [["   if !$DEBUG &&\n      !(HIDDENMOVESCOUNTBADGES ? $Trainer.numbadges>=BADGEFORFLASH : $Trainer.badges[BADGEFORFLASH])\n", "   if false\n"]],
		# Lines left from the tests of the game.
		'1010 PField_BerryPlants' => [
			["p \"here\",berryData,@oldstage if Input.trigger?(Input::CTRL)\n", "\n"],
			["p berryData if Input.trigger?(Input::CTRL)\n", "\n"],
		],
		'1080 PItem_ItemEffects' => [['scene.pbIsOpposing?(attacker.index)', 'battler.battle.pbIsOpposing?(battler.index)']],
		'1350 PScreen_Storage_NEW' => [['getCurrentStorage.pbDelete(pkmn)', 'getCurrentStorage.pbDelete(box,index)']],
	}

	# L opened something: until it is let go, it does not skip the text of what it
	# opened ("you can't travel now" closed before it could be read).
	# Whether the picture made from this animation has to be drawn again (it is
	# anyway every 12 times, whatever a move did to it).
	def self.redraw?(sprite, source)
		now = [source.object_id, source.bitmap.object_id, source.currentIndex]
		last, count = sprite.instance_variable_get(:@retrodex_drawn)
		fresh = now != last || count >= 12
		sprite.instance_variable_set(:@retrodex_drawn, [now, fresh ? 1 : count + 1])
		fresh
	end

	# The sprite's own picture, always the same one, of this size.
	def self.canvas(sprite, w, h)
		b = sprite.instance_variable_get(:@retrodex_canvas)
		return b if b && !b.disposed? && b.width == w && b.height == h
		sprite.instance_variable_set(:@retrodex_drawn, nil)
		sprite.instance_variable_set(:@retrodex_canvas, Bitmap.new(w, h))
	end

	# As a new picture did: the whole of it is shown.
	def self.put(sprite, b)
		sprite.bitmap = b
		sprite.src_rect.set(0, 0, b.width, b.height)
	end

	def self.battler(sprite, source)
		from = source.bitmap
		b = canvas(sprite, from.width, from.height)
		if redraw?(sprite, source)
			b.clear
			b.blt(0, 0, from, from.rect)
		end
		put(sprite, b)
	end

	def self.shadow(sprite, source)
		return if !sprite.bitmap || !source
		from = source.bitmap
		angle = 70 * Math::PI / 180
		b = canvas(sprite, (from.width + (from.height - 1) / Math.tan(angle)).to_i, from.height)
		if redraw?(sprite, source)
			b.clear
			RetrodexLeanShadow.draw(b, from, angle)
		end
		put(sprite, b)
	end

	def self.use_l?
		return false unless Input.trigger?(Input::L)
		@l_used = true
	end

	def self.skip?
		return @l_used = false unless Input.press?(Input::L)
		!@l_used
	end

	WHITE = Color.new(255, 255, 255)
	PAPER = Color.new(218, 192, 133)
	PAPER_INK = Color.new(170, 134, 110)
	YELLOW = Color.new(255, 231, 115)

	# A key of the pictures: its letter goes, the phone's button comes.
	def self.key(b, x, y, w, h, button, size, ink = WHITE)
		b.fill_rect(x, y, w, h, b.get_pixel(x, y))
		RetrodexGadir.letter(b, x, y, w, h, button, size, ink)
	end

	def self.plate(button)
		return ->(b) { b.clear } unless button
		->(b) { b.fill_rect(4, 4, 24, 20, PAPER); RetrodexGadir.letter(b, 4, 3, 24, 22, button, 26, PAPER_INK) }
	end

	def self.pages(b)
		key(b, 32, 15, 14, 17, 'L', 22)
		key(b, 194, 15, 14, 17, 'R', 22)
	end

	# "C => Continue": in Spanish the picture moves, one frame at a time.
	def self.difficulty(y)
		lambda do |b|
			next draw_difficulty(b, y) unless b.respond_to?(:animated?) && b.animated?
			b.frame_count.times do |i|
				b.goto_and_stop(i)
				frame = b.snap_to_bitmap
				draw_difficulty(frame, y)
				b.remove_frame(i)
				b.add_frame(frame, i)
			end
			b.goto_and_play(0)
		end
	end

	def self.draw_difficulty(b, y)
		key(b, 244, y, 22, 22, 'A', 24, YELLOW)
	end

	PICTURES = {
		'battleMegaEvo' => ->(b) { key(b, 56, 12, 16, 20, 'X', 26) },
		'partyCancel' => ->(b) { key(b, 46, 9, 20, 18, 'B', 26) },
		'pulsaC' => ->(b) { key(b, 66, 10, 20, 16, 'A', 24) },
		'namingControls' => ->(b) { RetrodexGSVitro.draw_naming(b) },
		'Blessings/A' => ->(b) { key(b, 6, 7, 24, 20, 'SEL', 15) },
		'Blessings/C' => ->(b) { key(b, 6, 7, 23, 20, 'A', 28) },
		'Blessings/Z' => ->(b) { key(b, 6, 7, 23, 20, 'X', 28) },
		'DatingSimStuff/gender_bar' => ->(b) { pages(b) },
		'DatingSimStuff/build_select_bar' => ->(b) { pages(b) },
		'DatingSimStuff/support_bar' => ->(b) { pages(b) },
		'PantallaDificultad' => difficulty(341),
		'PantallaDificultad2' => difficulty(341),
		'PantallaDificultad_EN' => difficulty(334),
		'PantallaDificultad2_EN' => difficulty(330),
		'Teclas/1' => plate('L'), 'Teclas/2' => plate(nil), 'Teclas/3' => plate(nil), 'Teclas/4' => plate(nil),
		'Teclas/T' => plate('R'), 'Teclas/X' => plate('B'), 'Teclas/Z' => plate('X'),
	}
	['', '_EN'].each do |language|
		PICTURES["CajaAyuda#{language}"] = ->(b) { key(b, 6, 11, 24, 20, 'X', 28) }
		PICTURES["CajaMenu#{language}"] = ->(b) { key(b, 122, 11, 24, 20, 'L', 28) }
		PICTURES["CajaMejoras#{language}"] = ->(b) { key(b, 168, 11, 24, 20, 'L', 28) }
		PICTURES["CajaViaje#{language}"] = ->(b) { key(b, 168, 11, 24, 20, 'L', 28) }
		PICTURES["PokeRNGSelect#{language}"] = ->(b) { key(b, 366, 319, 24, 20, 'L', 28); key(b, 366, 369, 24, 20, 'B', 28) }
	end

	def self.picture(name)
		%r{(\A|[/\\])Graphics[/\\]Pictures[/\\]#{name.split('/').map { |n| Regexp.escape(n) }.join('[/\\\\]')}(\.png|\.gif)?\z}i
	end

	def self.game?
		RetrodexControls.game_title =~ /\A(?:Pok[e\u00e9]mon )?Reminiscencia\b/i ? true : false
	end

	# The first question of a new game has two links, opened with a command of
	# Windows: on the phone they do nothing, the game goes on.
	def self.no_links
		Object.class_eval do
			def system(*args)
				args[0].to_s.start_with?('start ') ? false : super
			end
			private :system
		end
	end

	def self.run
		return unless game?
		$RETRODEX_Y_IS_ALT = true
		FILES.each { |file, (what, changes)| RetrodexSource.patch_file("#{file}.rb", "Reminiscencia: #{what}", changes) }
		BUGS.each { |file, changes| RetrodexSource.patch_file("#{file}.rb", "Reminiscencia: errors of #{file[5..-1]}", changes) }
		PICTURES.each { |name, draw| RetrodexControls.modify_picture(picture(name)) { |b| draw.call(b) unless RetrodexControls.keyboard? } }
		no_links unless $RETRODEX_DESKTOP
		RetrodexSource.log('Reminiscencia: phone buttons ready')
	rescue Exception => e
		RetrodexSource.log("Reminiscencia changes not set: #{e.class}: #{e.message}")
	end
end
# <<< retrodex-reminiscencia

# >>> retrodex-flameice (tested by modules/retrodex-engine/test/retrodex_games_test.rb)
# Pokemon Flame and Pokemon Ice 2.5 (Essentials 19.1 with EBDX, Italian and
# English, by LadyPlaan). Phone buttons like the other games: X/START menu (was
# B), B runs when held (was X), L and R change Box and page, one page of
# controls. Then the games' own errors, each of which stopped an event or a
# battle on the PC too. Game files untouched.
module RetrodexFlameIce
	ROWS = {
		'it' => [
			[:dpad, 'Muoviti e scorri gli elenchi'],
			['A', 'Interagisci e conferma'],
			['B', 'Indietro. Tienilo premuto per correre'],
			['X', 'Menu (anche START). In lotta: Megaevoluzione'],
			['Y', 'Oggetti registrati. Nomi: cambia lettere'],
			['L', 'Pagina su negli elenchi, Box precedente'],
			['R', "Pagina gi\u00f9 negli elenchi, Box successivo"],
			['SELECT', 'Come L'],
		],
		'en' => [
			[:dpad, 'Move and scroll through lists'],
			['A', 'Interact and confirm'],
			['B', 'Back. Hold it to run'],
			['X', 'Menu (START too). In battle: Mega Evolution'],
			['Y', 'Registered items. Names: change letters'],
			['L', 'Page up in lists, previous Box'],
			['R', 'Page down in lists, next Box'],
			['SELECT', 'Same as L'],
		],
		'es' => [
			[:dpad, "Mu\u00e9vete y recorre las listas"],
			['A', "Interact\u00faa y confirma"],
			['B', "Atr\u00e1s. Mantenlo pulsado para correr"],
			['X', "Men\u00fa (tambi\u00e9n START). Combate: Megaevoluci\u00f3n"],
			['Y', 'Objetos registrados. Nombres: cambiar letras'],
			['L', "P\u00e1gina arriba en las listas, Caja anterior"],
			['R', "P\u00e1gina abajo en las listas, Caja siguiente"],
			['SELECT', 'Como L'],
		],
		'fr' => [
			[:dpad, "D\u00e9place-toi et parcours les listes"],
			['A', 'Interagis et confirme'],
			['B', 'Retour. Maintiens-le pour courir'],
			['X', "Menu (START aussi). En combat : M\u00e9ga-\u00c9volution"],
			['Y', "Objets enregistr\u00e9s. Noms : changer les lettres"],
			['L', "Page pr\u00e9c\u00e9dente des listes, Bo\u00eete pr\u00e9c\u00e9dente"],
			['R', "Page suivante des listes, Bo\u00eete suivante"],
			['SELECT', 'Comme L'],
		],
	}

	# X/START close the menu they opened, like B.
	MENU = [["      break if @scene.close || Input.trigger?(Input::B)\n", "      break if @scene.close || Input.trigger?(Input::B) || Input.trigger?(Input::A)\n"]]
	OPTIONS = [
		["       EnumOption.new(_INTL(\"Text Entry\"),", "       *(RetrodexControls.keyboard? ? [EnumOption] : []).map { |k| k.new(_INTL(\"Text Entry\"),"],
		# The window's size is the app's.
		["         proc { |value| $PokemonSystem.textinput = value }\n       ),\n       EnumOption.new(_INTL(\"Screen Size\"),",
		 "         proc { |value| $PokemonSystem.textinput = value }\n       )},\n       *[].map { |k| k.new(_INTL(\"Screen Size\"),"],
		["             pbSetResizeFactor($PokemonSystem.screensize)\n           end\n         }\n       )\n", "             pbSetResizeFactor($PokemonSystem.screensize)\n           end\n         }\n       )}\n"],
	]
	NAMES = [['  if ($PokemonSystem.textinput==1 rescue false)', '  if RetrodexControls.keyboard? && ($PokemonSystem.textinput==1 rescue false)']]
	# The first page asks the language: the cursor starts on the app's.
	LANGUAGE = [["  return pbShowCommands(nil,commands)\nend\n\ndef pbScreenCapture", "  return pbShowCommands(nil,commands,0,RetrodexFlameIce.first_language)\nend\n\ndef pbScreenCapture"]]

	BUGS = [
		# Leaf Guard, Flower Veil and Magnet Pull ask for several types together
		# (the game has types of its own like Grass/Poison), and the function took
		# one: the battle's turn stopped with an error.
		['PokeBattle_Battler', [["  def pbHasType?(type)\n    return false if !type\n    activeTypes = pbTypes(true)\n    return activeTypes.include?(GameData::Type.get(type).id)\n",
		                         "  def pbHasType?(type, *others)\n    return false if !type\n    activeTypes = pbTypes(true)\n    return [type, *others].any? { |t| (t = GameData::Type.try_get(t)) && activeTypes.include?(t.id) }\n"]]],
		# Chip Away, Darkest Lariat and Sacred Sword did not ignore the evasion.
		['Move_Effects_080-0FF', [["  def pbCalcAccuracyMultipliers(user,target,multipliers)\n", "  def pbCalcAccuracyModifiers(user,target,modifiers)\n"]]],
		['Move_Effects_000-07F', [['(user.Form+1)%2', '(user.form+1)%2']]],
		# A trainer choosing whom to send in after a move that does little.
		['AI_Switch', [['!pkmn.hasActiveAbility?(:LEVITATE)', '!pkmn.hasAbility?(:LEVITATE)']]],
		['AI_Move_Utilities', [
			["  def pbCalcTypeModPokemon(battlerThis,_battlerOther)\n", "  def pbCalcTypeModPokemon(battlerThis,target)\n"],
			['Effectivenesss::', 'Effectiveness::'],
		]],
		['Trainer', [['p.hasType(type)', 'p.hasType?(type)']]],
	]
	# The battles showed moves, abilities and items with the names of the English
	# game, that the Italian one translates.
	OWN_NAMES = [
		['GameData::Item.get(ball).real_name', 'GameData::Item.get(ball).name'],
		['GameData::Ability.get(battler.ability).real_name', 'GameData::Ability.get(battler.ability).name'],
		['GameData::Stat.get(stat).real_name', 'GameData::Stat.get(stat).name'],
		['GameData::Item.get(@pocket[i][0]).real_name', 'GameData::Item.get(@pocket[i][0]).name'],
		['GameData::Item.get(@lastUsed).real_name', 'GameData::Item.get(@lastUsed).name'],
		['"#{movedata.real_name}"', 'movedata.name'],
		['[[movedata.real_name, ', '[[movedata.name, '],
	]
	# A name that does not exist stopped the animation of Muddy Water halfway.
	WAVE = [[')*0.1 + BubbleSplash', ')*0.1'], [')*0.1 - BubbleSplash', ')*0.1']]
	# The menu read its words once, before the language was chosen, and wrote the
	# first player's name over its own entry for good.
	WORDS = [["    return @@menuEntry[ref][0]\n", "    name = @@menuEntry[ref][0]\n    return name.start_with?(\"\\\\\") ? name.dup : _INTL(name)\n"]]
	# Every tree and roof on the screen asked where its picture is on every frame
	# of a walk, with two new objects each: a quarter of the time of the scripts.
	# The place of a tile does not change: worked out once.
	TREES = [[
		"      rect = Rect.new(((id - 384)&7)*@tileSrcWidth,((id - 384)>>3)*@tileSrcHeight,\n         @tileSrcWidth,@tileSrcHeight)\n      rect = TileWrap::getWrappedRect(rect) if @shouldWrap\n      sprite.src_rect = rect\n",
		"      sprite.src_rect = ((@retrodex_places ||= {})[@shouldWrap] ||= {})[id] ||= begin\n        rect = Rect.new(((id - 384)&7)*@tileSrcWidth,((id - 384)>>3)*@tileSrcHeight,\n           @tileSrcWidth,@tileSrcHeight)\n        @shouldWrap ? TileWrap::getWrappedRect(rect) : rect\n      end\n",
	]]
	# The outdoor tileset is 45186 pixels high: 48 MB, read and cut in columns
	# again for each map around the player, up to three times at once.
	TILESET = [
		["    @tilemap.tileset = pbGetTileset(@map.tileset_name)\n", "    RetrodexFlameIce.tileset(@tilemap, @map.tileset_name)\n"],
		["    @tilemap.tileset.dispose\n", "    RetrodexFlameIce.free_tileset(@tilemap.tileset)\n"],
	]
	# The woods have a fog of their own, a picture of 2304x2432. It was read each
	# time they came into view from the road, and the walk stopped: 0.3 seconds on
	# a PC. Read on entering the area instead, behind the black screen.
	FOGS = [["    @spritesetGlobal = Spriteset_Global.new\n", "    @spritesetGlobal = Spriteset_Global.new; RetrodexFlameIce.fogs($game_map.map_id)\n"]]
	# Luka's Scripting Utilities looked for a key by listing all of them, in every
	# table of the game: the map asks it for each terrain on each frame.
	KEYS = [["    for key in args\n      return false if !self.keys.include?(key)\n", "    for key in args\n      return false if !self.key?(key)\n"]]
	# The question for the first Pokemon was made before looking for its
	# translation: always in English, or always in Italian with two types.
	STARTER = [
		*[["_INTL(\"<ac>Would you like to choose \#{@pkmnname}, <br>the \#{type1} type Pok\u00e8mon?</ac>\")", 'RetrodexFlameIce.starter(@pokemon)']] * 2,
		["_INTL(\"<ac>Vuoi scegliere \#{@pkmnname}, <br>il Pok\u00e8mon \#{type1}/\#{type2} ?</ac>\")", 'RetrodexFlameIce.starter(@pokemon)'],
		*[['["YES",', '[_INTL("YES"),']] * 2,
	]
	TITLE = [["class Scene_Intro\n", "RetrodexFlameIce.ready\nclass Scene_Intro\n"]]

	# The Italian game's words that were left in English, or that a translating
	# program had taken for something else ("Party" as a feast, "Release" as a
	# publication, a stat that "rose" as a flower).
	ITALIAN = {
		"{1}'s substitute faded!" => "Il sostituto di {1} \u00e8 svanito!",
		"It was stored in box \"{1}.\"" => "\u00c8 stato messo in {1}.",
		"It was stored in box \"{1}\"." => "\u00c8 stato messo in {1}.",
		'YES' => "S\u00cc",
		"<ac>Would you like to choose {1}, <br>the {2} type Pok\u00e9mon?</ac>" => "<ac>Vuoi scegliere {1}, <br>il Pok\u00e9mon di tipo {2}?</ac>",
		"{1} survived the poisoning.\\nThe poison faded away!\1" => "{1} \u00e8 sopravvissuto all'avvelenamento.\\nIl veleno \u00e8 svanito!\1",
		"You put the {1} away\\nin the <icon=bagPocket{2}>\\c[1]{3} Pocket\\c[0]." => "{1} messo via nella tasca\\n<icon=bagPocket{2}>\\c[1]{3}\\c[0].",
		"{1} forgot how to use {2}.\\nAnd...\1" => "{1} ha dimenticato {2}.\\nE...\1",
		"<c3=404040,B0B0B0>A mysterious Pok\u00e9mon Egg received from <c3=F83820,E09890>{1}<c3=404040,B0B0B0>.\n" => "<c3=404040,B0B0B0>Un misterioso Uovo di Pok\u00e9mon ricevuto da <c3=F83820,E09890>{1}<c3=404040,B0B0B0>.\n",
		"<c3=404040,B0B0B0>A mysterious Pok\u00e9mon Egg.\n" => "<c3=404040,B0B0B0>Un misterioso Uovo di Pok\u00e9mon.\n",
		"Use the Arrow keys to move the main character.\r\n\r\nYou can also use the Arrow keys to select entries and navigate menus." => "Usa le frecce per muovere il personaggio.\r\n\r\nCon le frecce scegli anche le voci dei men\u00f9.",
		"STOCK POK\u00e9MON:\n {1} Lv.{2} MaxHP: {3}\nTHIS POK\u00e9MON:\n {4} Lv.{5} MaxHP: {6}" => "POK\u00c9MON CHE HAI:\n {1} Lv.{2} PS max: {3}\nQUESTO POK\u00c9MON:\n {4} Lv.{5} PS max: {6}",
		"You already have a Pok\u00e9dex." => "Hai gi\u00e0 un Pok\u00e9dex.",
		'Which one do you want back?' => 'Quale rivuoi indietro?',
		'RUN' => 'FUGA',
		'Run' => 'Fuga',
		'PARTY' => 'SQUADRA',
		'FIGHT' => 'LOTTA',
		'Fight' => 'Lotta',
		'BALL' => 'BALL',
		'BAIT' => 'ESCA',
		'CANCEL' => 'ANNULLA',
		'Cancel' => 'Annulla',
		'CONFIRM' => 'CONFERMA',
		'Switch' => 'Scambia',
		'Switch In' => 'Manda in campo',
		'Item' => 'Strumento',
		'Items' => 'Strumenti',
		'Medicine' => 'Cure',
		'Berries' => 'Bacche',
		'Battle Items' => 'Per lotta',
		'Key Items' => 'Strum. base',
		'Read' => 'Leggi',
		'Take' => 'Prendi',
		'Give' => 'Dai',
		'Move' => 'Sposta',
		'Toss' => 'Butta',
		'Register' => 'Registra',
		"Use on which Pok\u00e9mon?" => "Su quale Pok\u00e9mon vuoi usarlo?",
		"Give to which Pok\u00e9mon?" => "A quale Pok\u00e9mon vuoi darlo?",
		'Move to where?' => 'Dove vuoi spostarlo?',
		'Move {1} to where?' => 'Dove vuoi spostare {1}?',
		'Do what with {1}?' => 'Cosa vuoi fare con {1}?',
		'Do what with an item?' => 'Cosa vuoi fare con lo strumento?',
		'Do what with the mail?' => 'Cosa vuoi fare con il messaggio?',
		'ABLE' => "S\u00cc PU\u00d2",
		'NOT ABLE' => "NON PU\u00d2",
		'INELIGIBLE' => 'NON AMMESSO',
		'ELEVENTH' => 'UNDICESIMO',
		'Entry' => 'Partecipa',
		'No Entry' => 'Non partecipa',
		'HP' => 'PS',
		'Sp. Atk' => 'Att. Sp.',
		'Sp. Def' => 'Dif. Sp.',
		'Ability' => "Abilit\u00e0",
		'No ability' => "Nessuna abilit\u00e0",
		'No item' => 'Nessuno strumento',
		'SKILLS' => 'STATISTICHE',
		'MOVES' => 'MOSSE',
		'RIBBONS' => 'FIOCCHI',
		'RENTAL' => 'IN PRESTITO',
		'POWER' => 'POTENZA',
		'No. of Ribbons:' => 'Numero di fiocchi:',
		'OT' => 'AO',
		'Mark' => 'Segna',
		'Give item' => 'Dai strumento',
		'Take item' => 'Prendi strumento',
		"There is no Pok\u00e9mon." => "Non c'\u00e8 nessun Pok\u00e9mon.",
		"The {1} can't be held." => "Non si pu\u00f2 dare {1} a un Pok\u00e9mon.",
		'Strong willed.' => "Ha molta forza di volont\u00e0.",
		'Quick to flee.' => 'Pronto a scappare.',
		'Often lost in thought.' => 'Spesso perso nei suoi pensieri.',
		'Alert to sounds.' => 'Attento ai suoni.',
		'Nods off a lot.' => 'Si appisola spesso.',
		'Badges:' => 'Medaglie:',
		'Badges<r><c3={1}>{2}</c3><br>' => 'Medaglie<r><c3={1}>{2}</c3><br>',
		'Quit' => 'Esci',
		'Type {1}/{2}' => 'Tipo {1}/{2}',
		'Speech frame {1}.' => 'Riquadro dei dialoghi {1}.',
		'Speech Frame' => 'Riquadro dialoghi',
		'Battle Effects' => 'Effetti in lotta',
		'Battle Style' => 'Stile di lotta',
		'On' => "S\u00ec",
		'Off' => 'No',
		'Set' => 'Fisso',
		'Default Movement' => 'Movimento',
		'Running' => 'Di corsa',
		'SE Volume' => 'Volume dei suoni',
		'An item in the Bag can be registered to this key for instant use.' => "Uno strumento della Borsa pu\u00f2 essere registrato su questo pulsante per usarlo subito.",
		'Party: {1}' => 'Squadra: {1}',
		'Exit' => 'Esci',
		'Continue Box operations?' => 'Vuoi continuare con i Box?',
		'Exit from the Box?' => 'Vuoi uscire dai Box?',
		'Shift' => 'Scambia',
		'Place' => 'Posa',
		'Store' => 'Deposita',
		'Withdraw' => 'Ritira',
		'Release' => 'Libera',
		"Can't withdraw from party..." => "\u00c8 gi\u00e0 nella tua squadra...",
		"Your party's full!" => "La tua squadra \u00e8 al completo!",
		'Your party is full!' => "La tua squadra \u00e8 al completo!",
		"Can't deposit from box..." => "\u00c8 gi\u00e0 in un Box...",
		'Deposit in which Box?' => 'In quale Box vuoi depositarlo?',
		'The Box is full.' => "Il Box \u00e8 pieno.",
		"You can't release an Egg." => 'Non puoi liberare un Uovo.',
		'{1} was released.' => "{1} \u00e8 stato liberato.",
		'Take this {1}?' => 'Vuoi prendere {1}?',
		"Can't store the {1}." => 'Non puoi mettere via {1}.',
		'{1} is now being held.' => 'Ora {1} ha lo strumento.',
		'Jump' => 'Vai a',
		'Wallpaper' => 'Sfondo',
		'Jump to which Box?' => 'A quale Box vuoi andare?',
		'Box name?' => 'Nome del Box?',
		'Select' => 'Scegli',
		'Organize Boxes' => 'Organizza i Box',
		"Deposit Pok\u00e9mon" => "Deposita Pok\u00e9mon",
		"Organize the Pok\u00e9mon in Boxes and in your party." => "Organizza i Pok\u00e9mon nei Box e nella tua squadra.",
		"Move Pok\u00e9mon stored in Boxes to your party." => "Sposta nella tua squadra i Pok\u00e9mon dei Box.",
		"Store Pok\u00e9mon in your party in Boxes." => "Metti nei Box i Pok\u00e9mon della tua squadra.",
		'Withdraw Item' => 'Ritira strumento',
		'Deposit Item' => 'Deposita strumento',
		'Toss Item' => 'Butta strumento',
		'Take out items from the PC.' => 'Ritira strumenti dal PC.',
		'Store items in the PC.' => 'Deposita strumenti nel PC.',
		'Throw away items stored in the PC.' => 'Butta via strumenti depositati nel PC.',
		'Mailbox' => 'Messaggi',
		'Turn Off' => 'Spegni',
		'Bill' => 'Bill',
		'Which PC should be accessed?' => 'A quale PC vuoi accedere?',
		'UPPER' => 'MAIUSC.',
		'lower' => 'minusc.',
		'Would you like to nickname the newly hatched {1}?' => 'Vuoi dare un soprannome a {1}?',
		'Your name?' => 'Come ti chiami?',
		'Forget a move to learn {1}?' => 'Vuoi dimenticare una mossa per imparare {1}?',
		'Which move should be forgotten?' => 'Quale mossa vuoi dimenticare?',
		'Give up on learning {1}?' => 'Vuoi rinunciare a imparare {1}?',
		"Use next Pok\u00e9mon?" => "Vuoi usare un altro Pok\u00e9mon?",
		'Gotcha! {1} was caught!' => "Preso! {1} \u00e8 stato catturato!",
		'{1} sent out {2}!' => '{1} manda in campo {2}!',
		'{1} sent out {2} and {3}!' => '{1} manda in campo {2} e {3}!',
		'{1} sent out {2}, {3} and {4}!' => '{1} manda in campo {2}, {3} e {4}!',
		'Oh! A wild {1} appeared!' => "Oh! \u00c8 apparso {1} selvatico!",
		'You are challenged by {1}!' => '{1} ti sfida!',
		'Good job, {1}! Come back!' => 'Ottimo lavoro, {1}! Rientra!',
		'OK, {1}! Come back!' => 'OK, {1}! Rientra!',
		'{1}, come back!' => '{1}, rientra!',
		'You blacked out!' => "Non hai pi\u00f9 Pok\u00e9mon che possano lottare!",
		"You couldn't get away!" => 'Non riesci a scappare!',
		'You got away safely!' => 'Scampato pericolo!',
		'the opposing {1}' => '{1} avversario',
		'The opposing {1}' => '{1} avversario',
		'the wild {1}' => '{1} selvatico',
		'The wild {1}' => '{1} selvatico',
		'the ally {1}' => '{1} alleato',
		'The ally {1}' => '{1} alleato',
		'{1} fainted!' => "{1} \u00e8 esausto!",
		'{1} grew to Lv. {2}!' => '{1} sale al livello {2}!',
		"{1}'s attack missed!" => "L'attacco di {1} va a vuoto!",
		'A critical hit!' => 'Brutto colpo!',
		'A critical hit on {1}!' => 'Brutto colpo su {1}!',
		'Hit 1 time!' => 'Colpito 1 volta!',
		'Hit {1} times!' => 'Colpito {1} volte!',
		"{1}'s {2} rose!" => '{2} di {1} aumenta!',
		"{1}'s {2} rose sharply!" => '{2} di {1} aumenta di molto!',
		"{1}'s {2} rose drastically!" => '{2} di {1} aumenta moltissimo!',
		"{1}'s {2} fell!" => '{2} di {1} diminuisce!',
		"{1}'s {2} harshly fell!" => '{2} di {1} diminuisce di molto!',
		"{1}'s {2} severely fell!" => '{2} di {1} diminuisce moltissimo!',
		"{1}'s {2} won't go any higher!" => "{2} di {1} non pu\u00f2 aumentare di pi\u00f9!",
		"{1}'s {2} won't go any lower!" => "{2} di {1} non pu\u00f2 diminuire di pi\u00f9!",
		"{1}'s {2} raised its {3}!" => '{2} di {1}: {3} aumenta!',
		"{1}'s {2} sharply raised its {3}!" => '{2} di {1}: {3} aumenta di molto!',
		"{1}'s {2} drastically raised its {3}!" => '{2} di {1}: {3} aumenta moltissimo!',
		"{1}'s {2} lowered its {3}!" => '{2} di {1}: {3} diminuisce!',
		"{1}'s {2} harshly lowered its {3}!" => '{2} di {1}: {3} diminuisce di molto!',
		"{1}'s {2} severely lowered its {3}!" => '{2} di {1}: {3} diminuisce moltissimo!',
		"{1}'s {2} raised {3}'s {4}!" => '{2} di {1}: {4} di {3} aumenta!',
		"{1}'s {2} sharply raised {3}'s {4}!" => '{2} di {1}: {4} di {3} aumenta di molto!',
		"{1}'s {2} drastically raised {3}'s {4}!" => '{2} di {1}: {4} di {3} aumenta moltissimo!',
		"{1}'s {2} lowered {3}'s {4}!" => '{2} di {1}: {4} di {3} diminuisce!',
		"{1}'s {2} harshly lowered {3}'s {4}!" => '{2} di {1}: {4} di {3} diminuisce di molto!',
		"{1}'s {2} severely lowered {3}'s {4}!" => '{2} di {1}: {4} di {3} diminuisce moltissimo!',
		"{1}'s {2} activated!" => '{2} di {1} si attiva!',
		"{1}'s {2} blocks {3}!" => '{2} di {1} blocca {3}!',
		"{1}'s {2} made {3} ineffective!" => '{2} di {1} rende inefficace {3}!',
		"{1}'s {2} woke it up!" => "{2} di {1} l'ha svegliato!",
		"{1}'s {2} popped!" => "{2} di {1} \u00e8 scoppiato!",
		"{1}'s {2} prevents switching!" => '{2} di {1} impedisce il cambio!',
		'{1} is already in battle!' => "{1} \u00e8 gi\u00e0 in campo!",
		'{1} fell for the taunt!' => '{1} cade nella provocazione!',
		'{1} shed Leech Seed!' => '{1} si libera di Parassiseme!',
		'{1} put in a substitute!' => '{1} crea un sostituto!',
		"{1} cannot be burned because of {2}'s {3}!" => '{3} di {2} impedisce le scottature di {1}!',
		'It started to hail!' => 'Inizia a grandinare!',
		'Hail' => 'Grandine',
		'Rain' => 'Pioggia',
		'Harsh Sun' => 'Sole accecante',
		'Rash' => 'Ardente',
		'Bold' => 'Sicura',
		"Items can't be used here." => 'Qui non si possono usare strumenti.',
		'Continue' => 'Continua',
		'Options' => 'Opzioni',
		'Quit Game' => 'Esci dal gioco',
		'Would you like to save the game?' => 'Vuoi salvare la partita?',
		'WARNING!' => 'ATTENZIONE!',
		'There is a different game file that is already saved.' => "C'\u00e8 gi\u00e0 il salvataggio di un'altra partita.",
		'Are you sure you want to save now and overwrite the other save file?' => "Vuoi salvare lo stesso, sostituendo l'altro salvataggio?",
		'The save file is corrupt. A backup will be loaded.' => "Il salvataggio \u00e8 danneggiato. Verr\u00e0 usata la copia di riserva.",
		'The save file is corrupt, or is incompatible with this game.' => "Il salvataggio \u00e8 danneggiato o non \u00e8 di questo gioco.",
		'Do you want to delete the save file and start anew?' => 'Vuoi cancellare il salvataggio e ricominciare?',
		'The saved data was deleted.' => 'I dati salvati sono stati cancellati.',
		'All saved data could not be deleted.' => "Non \u00e8 stato possibile cancellare tutti i dati salvati.",
		'Hardy' => 'Ardita',
		'Lonely' => 'Schiva',
		'Brave' => 'Audace',
		'Adamant' => 'Decisa',
		'Naughty' => 'Birbona',
		'Relaxed' => 'Placida',
		'Impish' => 'Scaltra',
		'Lax' => 'Fiacca',
		'Timid' => 'Timida',
		'Hasty' => 'Lesta',
		'Serious' => 'Seria',
		'Jolly' => 'Allegra',
		'Naive' => 'Ingenua',
		'Modest' => 'Modesta',
		'Mild' => 'Mite',
		'Quiet' => 'Quieta',
		'Bashful' => 'Ritrosa',
		'Calm' => 'Calma',
		'Sassy' => 'Vivace',
		'Careful' => 'Cauta',
		'Quirky' => 'Furba',
		"{1}'s" => '{1}:',
		'New Game' => 'Nuova partita',
		'Language' => 'Lingua',
		'Choose' => 'Scegli',
		'The party is full; do you want to send someone to the PC?' => "La squadra \u00e8 al completo: vuoi mandare qualcuno nel PC?",
		'{1} was sent to {2}.' => "{1} \u00e8 stato mandato in {2}.",
		"\r\nOh! A bite!" => "\r\nOh! Abbocca!",
		"Max. HP<r>+{1}\r\nAttack<r>+{2}\r\nDefense<r>+{3}\r\nSp. Atk<r>+{4}\r\nSp. Def<r>+{5}\r\nSpeed<r>+{6}" => "PS max<r>+{1}\r\nAttacco<r>+{2}\r\nDifesa<r>+{3}\r\nAtt. Sp.<r>+{4}\r\nDif. Sp.<r>+{5}\r\nVelocit\u00e0<r>+{6}",
		"Max. HP<r>{1}\r\nAttack<r>{2}\r\nDefense<r>{3}\r\nSp. Atk<r>{4}\r\nSp. Def<r>{5}\r\nSpeed<r>{6}" => "PS max<r>{1}\r\nAttacco<r>{2}\r\nDifesa<r>{3}\r\nAtt. Sp.<r>{4}\r\nDif. Sp.<r>{5}\r\nVelocit\u00e0<r>{6}",
		"\\se[]What?\r\n{1} is evolving!\\^" => "\\se[]Cosa?\r\n{1} si sta evolvendo!\\^",
		"Huh?\r\n{1} stopped evolving!" => "Eh?\r\n{1} ha smesso di evolversi!",
		"Money:\r\n<r>{1}" => "Denaro:\r\n<r>{1}",
		"Money:\r\n{1}" => "Denaro:\r\n{1}",
		'In Bag:<r>{1}  ' => 'Nella Borsa:<r>{1}  ',
		"<c3=404040,B0B0B0>\"The Egg Watch\"\n" => "<c3=404040,B0B0B0>\"Stato dell'Uovo\"\n",
		"<c3=F83820,E09890>{1}<c3=404040,B0B0B0> nature.\n" => "Natura <c3=F83820,E09890>{1}<c3=404040,B0B0B0>.\n",
		"<c3=404040,B0B0B0>Egg hatched.\n" => "<c3=404040,B0B0B0>Nato da un Uovo.\n",
		"For {1}'s {2},\r\n{3} sends {4}.\1" => "In cambio di {2} di {1},\r\n{3} manda {4}.\1",
		"PA:  Ding-dong!\1" => "PA: Ding-dong!\1",
		'PA:  Your safari game is over!' => "PA: La tua partita al Safari \u00e8 finita!",
		'ANNOUNCER:  BEEEEEP!' => 'ANNUNCIATORE: BEEEEEP!',
		'ANNOUNCER:  The Bug-Catching Contest is over!' => "ANNUNCIATORE: La Gara Pigliamosche \u00e8 finita!",
	}

	# Four maps of Ice ask for tiles that their tileset does not have (Flame has
	# the same maps without them): walking next to one was an error.
	def self.fix_tiles(map, tilesets)
		limit = tilesets && tilesets[map.tileset_id]&.passages&.xsize.to_i
		return 0 unless limit && limit > 384
		data = map.data
		wrong = 0
		data.zsize.times do |z|
			data.ysize.times do |y|
				data.xsize.times { |x| (data[x, y, z] = 0; wrong += 1) if data[x, y, z] >= limit }
			end
		end
		wrong
	end

	# "New game" of Ice 2.5 starts in an empty house of the third town, where its
	# author was trying something: without a name, a Pokemon, the player's picture
	# and the whole beginning, which is in the game, the same as Flame's.
	def self.fix_start(system)
		return unless RetrodexControls.game_title =~ /Ice\b/i && system.start_map_id == 536
		system.start_map_id = 351
		system.start_x = 9
		system.start_y = 7
		RetrodexSource.log('Flame/Ice: a new game starts from the beginning')
	end

	# The crossing between Seritte and Vangeo calls a scene that the game does
	# not have, only its pictures and its sound: the event stopped there, in the dark.
	module Ferry
		FOLDER = 'Graphics/Pictures/Seagallop/'
		SECONDS = 3.0

		def self.run(back)
			view = Viewport.new(0, 0, Graphics.width, Graphics.height)
			view.z = 99999
			names = %w[waterBg waterTrail waterBoat_2 waterWind0]
			pictures = names.map { |n| Bitmap.new(FOLDER + n) }
			made = pictures.dup
			wide = Bitmap.new(Graphics.width + 64, Graphics.height)
			made << wide
			0.step(wide.width - 1, 32) { |x| wide.stretch_blt(Rect.new(x, 0, 32, wide.height), pictures[0], pictures[0].rect) }
			sea, trail, boat, wind = [wide, *pictures[1, 3]].each_with_index.map do |b, i|
				s = Sprite.new(view)
				s.bitmap = b
				s.z = i
				s.mirror = back if i > 0
				s
			end
			trail.zoom_x = trail.zoom_y = wind.zoom_x = wind.zoom_y = 2.0
			boat.y = Graphics.height / 2 - 64
			trail.y = boat.y + 60
			pbSEPlay('SoundBoat') rescue nil
			frames = (Graphics.frame_rate * SECONDS).round
			way = Graphics.width + 223 + 354
			frames.times do |i|
				step = i * 8
				at = -223 + way * i / frames
				sea.x = back ? step % 32 - 32 : -(step % 32)
				boat.x = back ? Graphics.width - at - 223 : at
				trail.x = back ? boat.x + 200 : boat.x - 331
				wind.x = back ? (step * 2) % (Graphics.width + 172) - 172 : Graphics.width - (step * 2) % (Graphics.width + 172)
				view.color = Color.new(0, 0, 0, i < 10 ? 255 - i * 25 : (i > frames - 10 ? 255 - (frames - i) * 25 : 0))
				Graphics.update
				Input.update
			end
		ensure
			[sea, trail, boat, wind].each { |s| s&.dispose }
			made&.each(&:dispose)
			view&.dispose
		end
	end

	module Compat
		private

		def seaGallop
			Ferry.run($game_map && $game_map.map_id == 412)
		rescue StandardError => e
			RetrodexSource.log("Flame/Ice: crossing not shown: #{e.class}: #{e.message}")
		end
	end

	module Texts
		%i[getFromHash getFromMapHash].each do |name|
			define_method(name) { |type, key| RetrodexFlameIce.italian(key, super(type, key)) }
		end
	end

	SOUND = /\\(?:se|me|bgm)\[[^\]]*\]/i

	# The names of the sounds were translated with the texts around them, and
	# those sounds (saving, buying, a move learnt...) were never heard.
	def self.italian(key, text)
		return text unless key.is_a?(String) && italian?
		text = ITALIAN[key] || text
		return text unless key.include?('e[') && text.is_a?(String)
		sounds = key.scan(SOUND)
		text.gsub(SOUND) { |s| sounds.shift || s }
	end

	# The maps with the same tall tileset show the same picture. Two are kept,
	# also when nobody shows them: a house and the town outside.
	def self.tileset(loader, name)
		@tilesets = (@tilesets || []).reject { |t| t[:bitmap].disposed? }
		map = loader.instance_variable_get(:@tilemap)
		if (kept = @tilesets.find { |t| t[:name] == name })
			map.tileset = kept[:bitmap]
			map.instance_variable_set(:@shouldWrap, true)
			kept[:shown] += 1
			return
		end
		fewer_tilesets(2)
		loader.tileset = pbGetTileset(name)
		return unless map.instance_variable_get(:@shouldWrap)
		@tilesets << { name: name, bitmap: loader.tileset, shown: 1 }
	end

	def self.free_tileset(bitmap)
		kept = (@tilesets || []).find { |t| t[:bitmap].equal?(bitmap) }
		return bitmap.dispose unless kept
		kept[:shown] -= 1
		fewer_tilesets(3)
	end

	# The oldest go, among those that nobody shows.
	def self.fewer_tilesets(than)
		while @tilesets.length >= than && (old = @tilesets.find { |t| t[:shown] <= 0 })
			@tilesets.delete(old)
			old[:bitmap].dispose
		end
	end

	# The fogs of the maps one can walk to from here. One alone is never let go
	# while walking, as the next map shows it too: kept only when there are more.
	def self.fogs(id)
		names = fogs_around(id)
		names = [] if names.length < 2
		@fogs = (@fogs || {}).reject { |_, picture| picture.disposed? } # after F12
		(@fogs.keys - names).each { |name| @fogs.delete(name).dispose }
		names.each do |name|
			file = "Graphics/Fogs/#{name}"
			@fogs[name] ||= AnimatedBitmap.new(file)
			# The game forgets the pictures it has read at each change of map.
			RPG::Cache.setKey(file, @fogs[name].bitmap)
		end
	rescue StandardError => e
		RetrodexSource.log("Flame/Ice: fogs read while walking: #{e.class}: #{e.message}")
	end

	def self.fogs_around(id)
		@fogs_around ||= {}
		return @fogs_around[id] if @fogs_around[id]
		links = MapFactoryHelper.getMapConnections
		area = [id]
		area.each { |map| (links[map] || []).each { |c| [c[0], c[3]].each { |m| area << m unless area.include?(m) } } }
		names = area.length < 2 ? [] : area.map { |map| $data_tilesets[load_data(format('Data/Map%03d.rxdata', map)).tileset_id].fog_name.to_s }.uniq - ['']
		area.each { |map| @fogs_around[map] = names }
		names
	end

	def self.starter(pkmn)
		types = pkmn.types.compact.uniq.map { |t| GameData::Type.get(t).name }
		_INTL("<ac>Would you like to choose {1}, <br>the {2} type Pok\u00e9mon?</ac>", pkmn.name, types.join('/'))
	end

	def self.italian?
		($PokemonSystem ? $PokemonSystem.language : 0) == 1
	end

	def self.first_language
		RetrodexControls.lang == 'it' ? 1 : 0
	end

	# Once every script is loaded, before the title.
	def self.ready
		return if @ready
		@ready = true
		Object.include(Compat)
		MessageTypes.singleton_class.prepend(Texts)
	rescue Exception => e
		RetrodexSource.log("Flame/Ice: scripts not completed: #{e.class}: #{e.message}")
	end

	WHITE = Color.new(248, 248, 248)
	DARK = Color.new(56, 56, 56)

	# A key's name on the picture's own colours.
	def self.word(b, x, y, w, h, from, name, ink)
		RetrodexAnil.cover(b, x, y, w, h, from)
		b.font.name = 'Power Clear' rescue nil
		b.font.bold = false rescue nil
		b.font.size = 20
		b.font.color = ink
		b.draw_text(x, y + RetrodexControls.ink_offset(b, h), w, h, RetrodexControls.label(name), 1)
	end

	ESC = ->(b) { word(b, 456, 355, 34, 19, 455, 'B', Color.new(200, 200, 200)) }
	INFO = ->(b) { word(b, 52, 299, 60, 20, 51, 'A', Color.new(120, 216, 24)) }
	PICTURES = {
		'MODTS/start' => ->(b) { RetrodexTGOM.draw_strip(b) },
		'EBDX/Pictures/UI/megaButton' => lambda do |b|
			[25, 69].each { |x| RetrodexGadir.letter(b, x, 17, 14, 20, 'X', 24, WHITE, DARK) }
		end,
		'Pictures/Pokedex/list_overlay' => ->(b) { ESC.(b); INFO.(b); word(b, 314, 355, 60, 19, 313, 'X', Color.new(200, 200, 200)) },
		'Pictures/Pokedex/listsearch_overlay' => ->(b) { ESC.(b); INFO.(b) },
		'Pictures/Pokedex/info_overlay' => ESC,
		'Pictures/Pokedex/overlay_area' => ESC,
		'Pictures/Pokedex/map_overlay' => ESC,
		'Pictures/Pokedex/forms_overlay' => ESC,
		'Pictures/Voltorb Flip/boardbg' => RetrodexUranium::PICTURES['Voltorb Flip/boardbg'],
	}

	# Pictures with words that the game has in Italian too, and always showed in
	# English: the blackboard of the beginning, the types, the four seasons.
	ITALIAN_PICTURES = %r{(?:\A|[/\\])Graphics[/\\]((?:Pictures[/\\](?:types|inizio-lavagna[1-4]scritta|Pokedex[/\\]icon_types|Location[/\\](?:Autumn|Spring|Summer|Winter))|EBDX[/\\]Pictures[/\\](?:UI[/\\]types|Pokedex[/\\]dexOverlay|Bag[/\\](?:back|itemCancel|itemConfirm|last|pocketIcons))))(?:\.png)?\z}i

	def self.draw_italian(b, name)
		return unless italian?
		ours = Bitmap.new("Graphics/#{name}_ita")
		if ours.width == b.width && ours.height <= b.height
			b.fill_rect(ours.rect, Color.new(0, 0, 0, 0))
			b.blt(0, 0, ours, ours.rect)
		end
	ensure
		ours&.dispose
	end

	# The games have no phone button for JUMPDOWN and none on L.
	module Buttons
		%i[trigger? press? repeat? release?].each do |m|
			define_method(m) do |b, *rest|
				hit = super(b, *rest)
				other = { Input::X => Input::L, Input::Y => Input::R }[b]
				hit || (other ? super(other, *rest) : hit)
			end
		end
	end

	def self.game?
		RetrodexControls.game_title =~ /\APok[e\u00e9]mon (?:Flame|Ice)\b/i ? true : false
	end

	def self.run
		return unless game?
		Input.singleton_class.prepend(Buttons)
		patch = RetrodexSource.method(:patch_script)
		BUGS.each { |name, changes| patch.call(name, "Flame/Ice: errors of #{name}", changes) }
		patch.call('CustomTilemap', 'Flame/Ice: trees and roofs', TREES)
		patch.call('Spriteset_Map', 'Flame/Ice: one picture of the tall tilesets', TILESET)
		patch.call('Scene_Map', 'Flame/Ice: X/START menu', RetrodexInfiniteFusion::SCENE_MAP)
		patch.call('Scene_Map', 'Flame/Ice: fogs read on entering', FOGS)
		patch.call('Game_Player_Visuals', 'Flame/Ice: hold B to run', RetrodexInfiniteFusion::RUN[0, 1])
		patch.call('UI_Options', 'Flame/Ice: no PC options', OPTIONS)
		patch.call('Utilities', "Flame/Ice: the app's language first", LANGUAGE)
		patch.call('UI_Controls', 'Flame/Ice: phone controls page', replace: RetrodexUT::CONTROLS)
		RetrodexSource.on_load_data(/PluginScripts\.rxdata\z/i) do |data|
			RetrodexSource.patch_plugins(data, [
				['Flame/Ice: X/START close the menu', MENU],
				['Flame/Ice: words of the menu', WORDS],
				['Flame/Ice: keys of the tables', KEYS],
				['Flame/Ice: Muddy Water', WAVE],
				*OWN_NAMES.map { |c| ["Flame/Ice: names in the game's language", [c]] },
				['Flame/Ice: names with the letters on screen', NAMES],
				['Flame/Ice: question for the first one', STARTER],
				['Flame/Ice: missing scenes and texts', TITLE],
			])
		end
		RetrodexSource.on_load_data(/System\.rxdata\z/i) { |system| fix_start(system) }
		RetrodexSource.on_load_data(/Map(?:481|499|500|532)\.rxdata\z/i) do |map|
			wrong = fix_tiles(map, $data_tilesets)
			RetrodexSource.log("Flame/Ice: #{wrong} tiles that do not exist taken away") if wrong > 0
		end
		RetrodexControls.replace_picture(RetrodexUT::HELP_PICTURE, 512, 384) { |b| RetrodexControls.draw_page(b, RetrodexControls.pick(ROWS), :continue) }
		RetrodexControls.modify_picture(ITALIAN_PICTURES) { |b, name| draw_italian(b, name) }
		PICTURES.each do |name, draw|
			re = %r{(\A|[/\\])#{name.split('/').map { |n| Regexp.escape(n) }.join('[/\\\\]')}(\.png)?\z}i
			RetrodexControls.modify_picture(re) { |b| draw.call(b) unless RetrodexControls.keyboard? }
		end
		RetrodexSource.log('Flame/Ice: phone buttons ready')
	rescue Exception => e
		RetrodexSource.log("Flame/Ice changes not set: #{e.class}: #{e.message}")
	end
end
# <<< retrodex-flameice

# >>> retrodex-solareclipse (tested by modules/retrodex-engine/test/retrodex_games_test.rb)
# Pokemon Solar Eclipse 1.12.1 (Essentials 19.1 with EBDX, English, by Peti and
# Gelato). Its phone buttons were already right. Here: names that do not exist
# in the battle scripts, each of which stopped the turn with an error on the PC
# too; the characters that say which key to press; the quick heal, which was on
# Ctrl; the options made for a keyboard, two of which
# could take a direction away from the cross. Game
# files untouched.
module RetrodexSolarEclipse
	ROWS = {
		'it' => [
			[:dpad, 'Muoviti e scorri gli elenchi'],
			['A', 'Interagisci e conferma'],
			['B', "Indietro. Tienilo premuto per cambiare passo"],
			['X', 'Menu (anche START). In lotta: Megaevoluzione'],
			['Y', 'Oggetti registrati. Nomi: cambia lettere'],
			['L', 'Salvataggio rapido. Elenchi: pagina su'],
			['R', "Velocit\u00e0 del gioco. Elenchi: pagina gi\u00f9"],
			['SELECT', "Il Pok\u00e9mon che ti segue rientra o esce"],
		],
		'en' => [
			[:dpad, 'Move and scroll through lists'],
			['A', 'Interact and confirm'],
			['B', 'Back. Hold it to change pace'],
			['X', 'Menu (START too). In battle: Mega Evolution'],
			['Y', 'Registered items. Names: change letters'],
			['L', 'Quick save. Lists: page up'],
			['R', "The game's speed. Lists: page down"],
			['SELECT', "Call back or send out the Pok\u00e9mon behind you"],
		],
		'es' => [
			[:dpad, "Mu\u00e9vete y recorre las listas"],
			['A', "Interact\u00faa y confirma"],
			['B', "Atr\u00e1s. Mantenlo pulsado para cambiar de paso"],
			['X', "Men\u00fa (tambi\u00e9n START). Combate: Megaevoluci\u00f3n"],
			['Y', 'Objetos registrados. Nombres: cambiar letras'],
			['L', "Guardado r\u00e1pido. Listas: p\u00e1gina arriba"],
			['R', "Velocidad del juego. Listas: p\u00e1gina abajo"],
			['SELECT', "Guarda o saca al Pok\u00e9mon que te sigue"],
		],
		'fr' => [
			[:dpad, "D\u00e9place-toi et parcours les listes"],
			['A', 'Interagis et confirme'],
			['B', "Retour. Maintiens-le pour changer d'allure"],
			['X', "Menu (START aussi). En combat : M\u00e9ga-\u00c9volution"],
			['Y', "Objets enregistr\u00e9s. Noms : changer les lettres"],
			['L', "Sauvegarde rapide. Listes : page pr\u00e9c\u00e9dente"],
			['R', 'Vitesse du jeu. Listes : page suivante'],
			['SELECT', "Rappelle ou fait sortir le Pok\u00e9mon qui te suit"],
		],
	}

	BERRY = ["    amt = user.totalhp / 8\n    if battler.hasActiveAbility?(:RIPEN)\n      battle.pbShowAbilitySplash(battler)\n      amt *= 2\n    end\n    battle.pbCommonAnimation(\"EatBerry\", target)\n    battle.pbHideAbilitySplash(battler) if battler.hasActiveAbility?(:RIPEN)\n",
	         "    amt = user.totalhp / 8\n    if target.hasActiveAbility?(:RIPEN)\n      battle.pbShowAbilitySplash(target)\n      amt *= 2\n    end\n    battle.pbCommonAnimation(\"EatBerry\", target)\n    battle.pbHideAbilitySplash(target) if target.hasActiveAbility?(:RIPEN)\n"]
	# Who comes in after Chilly Reception and Shed Tail: as after U-turn.
	COMES_IN = ['@battle.pbOnBattlerEnteringBattle(user.index)', 'user.pbEffectsOnSwitchIn(true)']

	BUGS = [
		# Anger Shell, Klawf's: written with the names of another kind of Ability.
		# The last "false" says that nobody has left the field.
		['BattleHandlers_Abilities', [
			["BattleHandlers::AbilityOnHPDroppedBelowHalf.add(:ANGERSHELL,\n  proc { |ability,battler,battle|\n    next if !move.damagingMove?\n    battle.pbShowAbilitySplash(battler,true)\n    battle.pbHideAbilitySplash(battler)\n    showAnim = true\n    battle.pbShowAbilitySplash(target)\n",
			 "BattleHandlers::AbilityOnHPDroppedBelowHalf.add(:ANGERSHELL,\n  proc { |ability,battler,battle|\n    user = target = battler\n    battle.pbShowAbilitySplash(battler)\n    showAnim = true\n"],
			["        showAnim = false\n      end\n    end\n    battle.pbHideAbilitySplash(target)\n  }\n)\n\nBattleHandlers::TargetAbilityOnHit.add(:ELECTROMORPHOSIS,",
			 "        showAnim = false\n      end\n    end\n    battle.pbHideAbilitySplash(target)\n    next false\n  }\n)\n\nBattleHandlers::TargetAbilityOnHit.add(:ELECTROMORPHOSIS,"],
		]],
		# Neutralizing Gas with an Ability Shield on the field.
		['BattleHandlers_Abilities', [["        itemname = GameData::Item.get(target.item).name\n        @battle.pbDisplay(_INTL(\"{1}'s Ability is protected by the effects of its {2}!\",b.pbThis,itemname))\n",
		                               "        itemname = GameData::Item.get(b.item).name\n        battle.pbDisplay(_INTL(\"{1}'s Ability is protected by the effects of its {2}!\",b.pbThis,itemname))\n"]]],
		# Jaboca and Rowap Berry: every time one was eaten.
		['BattleHandlers_Items', [BERRY] * 2],
		# Red Card against Suction Cups or Guard Dog.
		['BattleHandlers_Items', [['if Battle::Scene::USE_ABILITY_SPLASH', 'if PokeBattle_SceneConstants::USE_ABILITY_SPLASH']]],
		# Synchronize against a team behind Safeguard.
		['Battler_Statuses', [["       !(user && user.hasActiveAbility?(:INFILTRATOR))\n      return false\n    end\n    return true\n  end\n\n  #=============================================================================\n  # Generalised infliction",
		                       "       !(target && target.hasActiveAbility?(:INFILTRATOR))\n      return false\n    end\n    return true\n  end\n\n  #=============================================================================\n  # Generalised infliction"]]],
		# A Pokemon that does not obey: the turn stopped there.
		['Battler_UseMove_SuccessChecks', [["    b = 0\n    if !forced\n      b = ((@level+badgeLevel)*@battle.pbRandom(256)/256).floor\n    end\n",
		                                     "    b = ((@level+badgeLevel)*@battle.pbRandom(256)/256).floor\n"]]],
		# Chip Away, Darkest Lariat and Sacred Sword did not ignore the evasion.
		['Move_Effects_080-0FF', [["  def pbCalcAccuracyMultipliers(user,target,multipliers)\n", "  def pbCalcAccuracyModifiers(user,target,modifiers)\n"]]],
		['Move_Effects_180-1FF', [COMES_IN] * 2],
		['Move_Effects_180-1FF', [
			['@battle.eachSameSideBattler(user).each do |b|', '@battle.eachSameSideBattler(user) do |b|'],
			["        b.pbOnLosingAbility(oldAbil)\n        b.pbTriggerAbilityOnGainingIt\n", "        b.pbOnAbilityChanged(oldAbil)\n        b.pbEffectsOnSwitchIn\n"],
		]],
		# A trainer thinking of Chilly Reception, Surging Strikes or a change.
		['AI_Move_EffectScores', [['@battle.pbTeamAbleNonActiveCount(user.index)', '@battle.pbAbleNonActiveCount(user.index)']]],
		['AI_Move_EffectScores_Gen8', [['if targets.stages[stat] > 1', 'if target.stages[stat] > 1']]],
		['AI_Switch', [['!pkmn.hasActiveAbility?(:LEVITATE)', '!pkmn.hasAbility?(:LEVITATE)']]],
		['AI_Move_Utilities', [
			["  def pbCalcTypeModPokemon(battlerThis,_battlerOther)\n", "  def pbCalcTypeModPokemon(battlerThis,target)\n"],
			['Effectivenesss::', 'Effectiveness::'],
		]],
		# Necrozma and Calyrex going back to their first form without other moves.
		['Minigame_TripleTriad', [["          playerTurn = !playerTurn\n          continue\n", "          playerTurn = !playerTurn\n          next\n"]]],
		['Minigame_TripleTriad', [["          pbDisplayPaused(_INTL(\"The {1} card? Oh, no.", "          pbMessage(_INTL(\"The {1} card? Oh, no."]]],
		['FormHandlers', [['pbLearnMove(:CONFUSION) if pkmn.numMoves == 0', 'pbLearnMove(pkmn, :CONFUSION, true) if pkmn.numMoves == 0']] * 2],
	]

	# "Control Input: Config" listens to the keys of a computer, and "Control
	# Settings" gives an action another key: on a phone a direction was lost for
	# good. The window's size is the app's. With a keyboard they stay.
	OPTIONS = [
		["  def itemCount\n    return @options.length+2\n", "  def itemCount\n    return @options.length+(RetrodexControls.keyboard? ? 2 : 1)\n"],
		["    optionname=nil\n    if index==@options.length+1\n", "    optionname=nil\n    if index==@options.length+(RetrodexControls.keyboard? ? 1 : 0)\n"],
		["       EnumOption.new(_INTL(\"Text Entry\"),", "       *(RetrodexControls.keyboard? ? [EnumOption] : []).map { |k| k.new(_INTL(\"Text Entry\"),"],
		["         proc { |value| $PokemonSystem.textinput = value }\n       ),\n       EnumOption.new(_INTL(\"Control Input\"),",
		 "         proc { |value| $PokemonSystem.textinput = value }\n       )},\n       *(RetrodexControls.keyboard? ? [EnumOption] : []).map { |k| k.new(_INTL(\"Control Input\"),"],
		["         proc { |value| $PokemonSystem.controlinput = value }\n       ),\n       EnumOption.new(_INTL(\"Screen Size\"),",
		 "         proc { |value| $PokemonSystem.controlinput = value }\n       )},\n       *(RetrodexControls.keyboard? ? [EnumOption] : []).map { |k| k.new(_INTL(\"Screen Size\"),"],
		["             pbSetResizeFactor($PokemonSystem.screensize)\n           end\n         }\n       )\n", "             pbSetResizeFactor($PokemonSystem.screensize)\n           end\n         }\n       )}\n"],
		["          break if @sprites[\"option\"].index==@PokemonOptions.length+1\n", "          break if @sprites[\"option\"].index==@PokemonOptions.length+(RetrodexControls.keyboard? ? 1 : 0)\n"],
		["      if @optionIndex==@PokemonOptions.length+1\n", "      if @optionIndex==@PokemonOptions.length+(RetrodexControls.keyboard? ? 1 : 0)\n"],
	]
	# Names are written with the letters on the screen.
	LETTERS = [['  if ($PokemonSystem.textinput==1 rescue false)', '  if RetrodexControls.keyboard? && ($PokemonSystem.textinput==1 rescue false)']]
	READY = [["    $scene = pbCallTitle\n", "    RetrodexSolarEclipse.ready\n    $scene = pbCallTitle\n"]]
	# R turns the page, and there it must not change the game's speed as well.
	SPEED_UP = [["      if trigger?(Input::AUX2)\n", "      if !RetrodexSolarEclipse.paging? && trigger?(Input::AUX2)\n"]]
	# A ball thrown at a boss already beaten, with another one on the field.
	BOSS = [["    battler = battler.pbPartner if battler.fainted?\n", "    battler = self.battlers[battler.index ^ 2] || battler if battler.fainted?\n"]]
	# L turns the page, but on the map it saves: only SELECT is for the follower.
	FOLLOWER = [['Input.trigger?(Input.const_get(FollowingPkmn::TOGGLE_FOLLOWER_KEY))', 'RetrodexSolarEclipse.follower_key?(Input.const_get(FollowingPkmn::TOGGLE_FOLLOWER_KEY))']]

	# The pictures with a key's name: drawn over while the game runs.
	GREY = Color.new(200, 200, 200)
	GOLD = Color.new(248, 184, 24)
	TEAL = Color.new(232, 248, 248)
	WORD = ->(b, *place) { RetrodexFlameIce.word(b, *place) }
	# The arrow beside it comes up to different columns: the colours are those on its right.
	BACK = ->(b) { WORD.(b, 459, 355, 31, 19, 490, 'B', GREY) }
	INFO = ->(b) { RetrodexAnil.cover(b, 52, 299, 60, 20, 51); WORD.(b, 92, 299, 18, 20, 51, 'A', GOLD) }
	SEARCH = ->(b) { WORD.(b, 314, 355, 60, 19, 313, 'X', GREY) }
	TURN = ->(b) { WORD.(b, 359, 355, 42, 19, 401, 'X', GREY) }
	PICTURES = {
		'MODTS/start' => RetrodexFlameIce::PICTURES['MODTS/start'],
		'EBDX/Pictures/UI/megaButton' => RetrodexFlameIce::PICTURES['EBDX/Pictures/UI/megaButton'],
		'Pictures/GenderSelection/bgOverlay2' => ->(b) { [[211, 'L'], [288, 'R']].each { |x, name| WORD.(b, x, 291, 12, 17, x == 211 ? 210 : 300, name, TEAL) } },
		'Pictures/Pokedex/list_overlay' => ->(b) { [BACK, INFO, SEARCH].each { |d| d.(b) } },
		'Pictures/Pokedex/listsearch_overlay' => ->(b) { [BACK, INFO, SEARCH].each { |d| d.(b) } },
		'Pictures/Trainer Card/card_overlay' => ->(b) { BACK.(b); TURN.(b) },
		'Pictures/Trainer Card/card_overlay_3' => ->(b) { BACK.(b); TURN.(b) },
		'Pictures/colourBG' => ->(b) { WORD.(b, 444, 357, 50, 16, 494, 'A', GREY) },
		'Pictures/Voltorb Flip/boardbg' => RetrodexUranium::PICTURES['Voltorb Flip/boardbg'],
	}
	%w[BerryPots/bg_pot DayCareChecker/overlay EncounterUI/overlay GameGallery/hud QuestUI/bg_2 frontierRecordbg outfitBG phoneoverlay
	   Pokedex/forms_overlay Pokedex/forms_overlay_1 Pokedex/info_overlay Pokedex/info_overlay_1 Pokedex/overlay_advanced Pokedex/overlay_area Pokedex/overlay_area_1
	   TrainerClub/friendList TrainerClub/friendProfile TrainerClub/myProfile].each { |n| PICTURES["Pictures/#{n}"] = BACK }
	%w[1 2 4].each { |n| PICTURES["Pictures/Trainer Card/card_overlay_#{n}"] = BACK }

	# What the game calls its actions -> the phone's buttons.
	NAMES = { 'Action' => 'A', 'Cancel' => 'B', 'Menu' => 'X', 'Ready Menu' => 'Y', 'Quick Save' => 'L', 'Speed-Up' => 'R', 'Scroll Up' => 'L', 'Scroll Down' => 'R' }
	# The exam's map: there "Scroll Up" is for the follower.
	FOLLOWER_MAP = 89

	def self.button(action)
		return 'SELECT' if action == 'Scroll Up' && $game_map && $game_map.map_id == FOLLOWER_MAP
		NAMES[action]
	end

	# The characters ask the page of the controls for the key's name. Saves made
	# with "Config" chosen, also on a computer, are played with the phone's buttons.
	module Actions
		def controlinput
			RetrodexControls.keyboard? ? super : nil
		end

		def game_control_code(action)
			name = RetrodexSolarEclipse.button(action) unless RetrodexControls.keyboard?
			name ? [name] : super
		end
	end

	module KeyNames
		def key_name(code)
			code.is_a?(String) ? code : super
		end
	end

	# JUMPUP (Input::X) is on SELECT alone, and JUMPDOWN (Input::Y) on no button
	# of the phone: L and R too. The old method is kept, not a module put in
	# front: what hooks Input by alias later would call itself for ever.
	def self.page_buttons(input)
		%i[trigger? press? repeat? release?].each do |m|
			was = input.method(m)
			input.define_singleton_method(m) do |b, *rest|
				RetrodexSolarEclipse.asked if b == Input::Y
				hit = was.call(b, *rest)
				other = { Input::X => Input::L, Input::Y => Input::R }[b]
				hit || (other && !RetrodexControls.keyboard? ? was.call(other, *rest) : hit)
			end
		end
	end

	@frame = 0
	@asked = -9

	def self.asked
		@asked = @frame
	end

	# Somebody listened to JUMPDOWN in the frame before this one.
	def self.paging?
		@frame += 1
		!RetrodexControls.keyboard? && @frame - @asked <= 2
	end

	def self.follower_key?(key)
		Input.trigger?(key) && (RetrodexControls.keyboard? || !Input.trigger?(Input::L))
	end

	# The nurse without words: Ctrl held while talking to her, and B.
	def self.quick_heal?
		Input.press?(Input::CTRL) || (!RetrodexControls.keyboard? && Input.press?(Input::B))
	end

	def self.fix_nurse(events)
		done = 0
		(events || []).compact.each do |event|
			next unless event.name.to_s =~ /nurse/i
			event.list.each do |c|
				next unless c.code == 111 && c.parameters[0] == 12 && c.parameters[1] == 'Input.press?(Input::CTRL)'
				c.parameters[1] = 'RetrodexSolarEclipse.quick_heal?'
				done += 1
			end
		end
		RetrodexSource.log("Solar Eclipse: quick heal with B, #{done} places")
	end

	# Once the scripts and the plugins are loaded, before the title: a plugin
	# keeps the methods of Input by alias.
	def self.ready
		return if @ready
		@ready = true
		page_buttons(Input)
		PokemonSystem.prepend(Actions)
		Keys.singleton_class.prepend(KeyNames)
		RetrodexSource.log('Solar Eclipse: phone buttons ready')
	rescue Exception => e
		RetrodexSource.log("Solar Eclipse: phone buttons not set: #{e.class}: #{e.message}")
	end

	def self.game?
		RetrodexControls.game_title =~ /\APok[e\u00e9]mon Solar Eclipse\b/i ? true : false
	end

	def self.run
		return unless game?
		patch = RetrodexSource.method(:patch_script)
		BUGS.each { |name, changes| patch.call(name, "Solar Eclipse: errors of #{name}", changes) }
		patch.call('UI_Options', 'Solar Eclipse: no options of a keyboard', OPTIONS)
		patch.call('UI_TextEntry', 'Solar Eclipse: names with the letters on screen', LETTERS)
		patch.call('Main', 'Solar Eclipse: buttons after the plugins', READY)
		RetrodexSource.on_load_data(/PluginScripts\.rxdata\z/i) do |data|
			RetrodexSource.patch_plugins(data, [
				['Solar Eclipse: R turns the page', SPEED_UP],
				['Solar Eclipse: SELECT for the follower', FOLLOWER],
				['Solar Eclipse: ball at a beaten boss', BOSS],
				['Solar Eclipse: names with the letters on screen', LETTERS],
			])
		end
		PICTURES.each { |name, draw| RetrodexControls.modify_picture(RetrodexAfricanvs.picture(name)) { |b| draw.call(b) unless RetrodexControls.keyboard? } }
		RetrodexSource.on_load_data(/CommonEvents\.rxdata\z/i) { |events| fix_nurse(events) }
	rescue Exception => e
		RetrodexSource.log("Solar Eclipse changes not set: #{e.class}: #{e.message}")
	end
end
# <<< retrodex-solareclipse

# >>> retrodex-orre (tested by modules/retrodex-engine/test/retrodex_games_test.rb)
# Pokemon Orre 2.1.5 (Game.ini title "Pokemon Orre", Essentials 21.1, English
# only). Its keys, options, pages and pictures are the ones of Pokemon Copper,
# so its changes are used here too: only the Bag has no search.
module RetrodexOrre
	READY = { 'it' => "Menu rapido. In squadra: Box del PC", 'en' => 'Ready menu. In the party: PC Boxes',
	          'es' => "Men\u00fa r\u00e1pido. En el equipo: Cajas del PC", 'fr' => "Menu rapide. Dans l'\u00e9quipe : Bo\u00eetes du PC" }
	ROWS = RetrodexCopper::ROWS.map { |lang, rows| [lang, rows.map { |k, text| [k, k == 'Y' ? READY[lang] : text] }] }.to_h

	PATCHES = [
		['UI_Options', 'Orre: no PC options', RetrodexCopper::OPTIONS],
		['UI_TextEntry', 'Orre: names with the letters on screen', RetrodexCopper::TEXT_ENTRY],
		['UI_ReadyMenu', 'Orre: Ready menu on Y', RetrodexCopper::READY],
		['UI_Party', 'Orre: Boxes with Y', RetrodexCopper::PARTY],
		['UI_RegionMap', 'Orre: fly with X', RetrodexCopper::REGION_MAP],
		# "Continue" closed the game when a Pokemon of the party had never been
		# looked at before saving: the switches are not there yet on that page.
		# Its colour is then only worked out, and kept once the game is loaded.
		['override shiny odds', 'Orre: shiny Pokemon before the save is loaded', [
			['if $game_switches[237]', 'if $game_switches && $game_switches[237]'],
			['@shiny = d < chance', "return d < chance if !$game_switches\n      @shiny = d < chance"],
		]],
	]

	# The Tin Tower (maps 181 to 183) was black: the half of its tileset with the
	# rooms, the great pillar and the roof is empty in the game, and no other file
	# has it. Here it is drawn again, in the places the maps ask for. Units are the
	# 16 pixels a tile of these games is made of.
	module Tower
		COLORS = {
			line: [48, 24, 32], dark: [88, 48, 40], wood: [136, 80, 56], plank: [176, 112, 72], shine: [208, 148, 96],
			wine: [112, 32, 40], red: [168, 48, 48], rose: [216, 88, 72], brass: [152, 96, 24], gold: [216, 160, 48], glow: [248, 224, 128],
			paper: [240, 216, 168], fold: [216, 184, 136], tile: [72, 88, 120], ridge: [104, 124, 156], gap: [48, 56, 88], board: [166, 104, 66],
			shade: [32, 16, 24, 96], light: [248, 232, 160], flame: [240, 128, 48],
		}
		SKY = [[0, 64, 72, 136], [150, 128, 104, 168], [270, 224, 144, 144], [380, 248, 192, 128], [512, 248, 224, 168]]
		CLOUDS = [[40, 70, 16], [150, 40, 12], [330, 60, 18], [430, 120, 14], [90, 170, 20], [390, 210, 22], [30, 290, 24], [440, 310, 20], [110, 380, 22], [370, 400, 24]]

		def self.at(col, row)
			@x = col * 16
			@y = row * 16
		end

		def self.box(x, y, w, h, color)
			@b.fill_rect((@x + x) * 2, (@y + y) * 2, w * 2, h * 2, color.is_a?(Symbol) ? @colors[color] : color)
		end

		# A piece with a dark edge, lit from the left.
		def self.post(x, y, w, h, side, face, light)
			box(x, y, w, h, :line)
			box(x + 1, y, w - 2, h, side)
			box(x + 1, y, w - 4, h, face)
			box(x + 2, y, 1, h, light)
		end

		def self.draw(bitmap)
			return if bitmap.get_pixel(5 * 32 + 8, 32 + 8).alpha > 0 # a later version that has it
			@colors = COLORS.transform_values { |c| Color.new(*c) }
			@b = bitmap
			walls
			lamps
			floor
			rails
			stairs
			columns
			pillar
			terrace
			sky
		end

		def self.walls
			at(2, 1)
			wall(96)
			at(3, 5) # the wall at the sides
			box(0, 0, 16, 16, :dark)
			box(2, 0, 12, 16, :wine)
			box(4, 0, 3, 16, :red)
			box(0, 0, 1, 16, :line)
			box(15, 0, 1, 16, :line)
			at(6, 16) # the one at the bottom
			box(0, 0, 16, 16, :line)
			box(0, 0, 16, 6, :dark)
			box(0, 0, 16, 2, :wood)
			at(5, 13) # the way out
			box(0, 0, 48, 16, :line)
			box(1, 1, 46, 15, :wine)
			box(3, 3, 42, 13, :red)
			box(3, 3, 42, 1, :gold)
			box(3, 3, 1, 13, :gold)
			box(44, 3, 1, 13, :gold)
			at(5, 14)
			box(0, 0, 48, 16, :line)
			box(1, 0, 46, 6, :glow)
			box(1, 6, 46, 4, :gold)
		end

		def self.wall(width)
			box(0, 0, width, 48, :dark)
			box(0, 0, width, 11, :wine)
			box(0, 2, width, 5, :red)
			box(0, 2, width, 1, :rose)
			box(0, 9, width, 2, :gold)
			box(0, 11, width, 1, :line)
			box(0, 12, width, 22, :paper)
			box(0, 12, width, 2, :fold)
			(width / 8).times { |i| box(i * 8 + 3, 12, 1, 22, :wood) }
			box(0, 22, width, 1, :wood)
			box(0, 34, width, 1, :line)
			box(0, 35, width, 10, :wood)
			box(0, 35, width, 1, :shine)
			(width / 8).times { |i| box(i * 8 + 7, 36, 1, 9, :dark) }
			box(0, 45, width, 3, :line)
			(width / 48).times do |i|
				post(i * 48 - 4 + (i == 0 ? 4 : 0), 0, 8, 46, :wine, :red, :rose)
				box(i * 48 + (i == 0 ? 1 : -3), 8, 6, 3, :gold)
			end
		end

		# Six pictures of the flame, over the same piece of wall.
		def self.lamps
			[[0, 41], [1, 41], [2, 41], [3, 41], [0, 42], [1, 42]].each_with_index do |(col, row), i|
				at(col, row)
				box(0, 0, 16, 16, :paper)
				2.times { |k| box(k * 8 + 3, 0, 1, 16, :wood) }
				box(0, 6, 16, 1, :wood)
				high = [4, 5, 6, 5, 4, 3][i]
				box(1, 10 - high, 14, high + 2, :light)
				box(5, 11, 6, 4, :line)
				box(6, 11, 4, 3, :gold)
				box(6, 11 - high, 4, high, :flame)
				box(7, 10 - high, 2, high, :glow)
			end
		end

		def self.floor
			at(4, 41)
			6.times do |i|
				box(0, i * 8, 64, 8, i.even? ? :plank : :board)
				box(0, i * 8, 64, 1, :shine)
				box(0, i * 8 + 7, 64, 1, :wood)
				x = (i * 28 + 10) % 64
				box(x, i * 8, 1, 8, :wood)
				box((x + 20) % 58, i * 8 + 3, 5, 1, :wood)
				box((x + 40) % 58, i * 8 + 5, 4, 1, :wood)
			end
			at(6, 89) # the terrace on the roof, two tiles by two
			4.times do |i|
				box(0, i * 8, 32, 8, :plank)
				box(0, i * 8, 32, 1, :shine)
				box(0, i * 8 + 7, 32, 1, :wood)
				box(i.even? ? 6 : 22, i * 8, 1, 8, :wood)
			end
		end

		# A piece of railing: its upper tile, and the one people bump into.
		def self.rail_top(from = 0, to = 16)
			box(from, 7, to - from, 5, :line)
			box(from, 8, to - from, 3, :red)
			box(from, 8, to - from, 1, :rose)
			(from...to).step(8) { |x| box(x + 3, 12, 2, 4, :wine) }
		end

		def self.rail_foot(from = 0, to = 16)
			(from...to).step(8) { |x| box(x + 3, 0, 2, 5, :wine) }
			box(from, 5, to - from, 4, :line)
			box(from, 6, to - from, 2, :red)
			box(from, 9, to - from, 3, :shade)
		end

		def self.rail_side
			post(5, 0, 6, 16, :wine, :red, :rose)
		end

		def self.knob
			post(4, 4, 8, 12, :wine, :red, :rose)
			box(4, 2, 8, 4, :line)
			box(5, 1, 6, 4, :gold)
			box(6, 1, 2, 2, :glow)
		end

		def self.rails
			at(6, 26); rail_top
			at(6, 27); rail_foot
			[[2, 8, 16], [4, 0, 8]].each do |col, from, to|
				at(col, 26); rail_top(from, to); knob
				at(col, 27); rail_foot(from, to); post(4, 0, 8, 11, :wine, :red, :rose); box(4, 11, 8, 2, :line)
			end
			[[5, 27], [6, 21], [6, 22], [6, 23]].each { |col, row| at(col, row); rail_side }
		end

		# The steps up (three tiles by four) and down (three by three).
		def self.stairs
			at(4, 30)
			box(4, 0, 40, 62, :line)
			box(5, 0, 38, 61, :wood)
			14.times do |i|
				box(9, i * 4 + 4, 30, 4, i < 4 ? :wood : :plank)
				box(9, i * 4 + 4, 30, 1, i < 4 ? :plank : :shine)
				box(9, i * 4 + 7, 30, 1, :dark)
			end
			box(9, 0, 30, 4, :line)
			post(4, 0, 6, 62, :wine, :red, :rose)
			post(38, 0, 6, 62, :wine, :red, :rose)
			[4, 38].each { |x| box(x, 58, 6, 3, :gold) }
			[[1, 31], [1, 32], [1, 33]].each_with_index { |(col, row), i| at(col, row); hole(0, i) }
			[[2, 30], [2, 32], [2, 33]].each_with_index { |(col, row), i| at(col, row); hole(1, i) }
			[[3, 31], [3, 32], [3, 33]].each_with_index { |(col, row), i| at(col, row); hole(2, i) }
		end

		def self.hole(col, row)
			box(0, 0, 16, 16, :line)
			4.times { |i| n = row * 4 + i; box(0, i * 4, 16, 3, [:line, :line, :line, :dark, :dark, :dark, :wood, :wood, :wood, :plank, :plank, :plank][n]) }
			if col != 1
				x = col == 0 ? 0 : 11
				box(x, 0, 5, 16, :wood)
				box(x + 1, 0, 2, 16, :shine)
				box(col == 0 ? 5 : 10, 0, 1, 16, :line)
			end
			if row == 0
				box(0, 0, 16, 5, :wood)
				box(0, 1, 16, 2, :shine)
				box(0, 5, 16, 1, :line) if col == 1
			elsif row == 2
				box(0, 14, 16, 2, :dark)
			end
		end

		# The columns of the rooms, and the foot of the great pillar.
		def self.columns
			at(0, 36)
			box(20, 47, 20, 8, :shade)
			post(16, 6, 16, 46, :wine, :red, :rose)
			box(15, 4, 18, 6, :line)
			box(16, 5, 16, 4, :gold)
			box(17, 5, 5, 1, :glow)
			box(13, 0, 22, 5, :line)
			box(14, 1, 20, 3, :red)
			box(14, 1, 20, 1, :rose)
			box(14, 44, 20, 9, :line)
			box(15, 45, 18, 7, :brass)
			box(15, 45, 18, 3, :gold)
			box(17, 45, 5, 1, :glow)
			at(0, 13)
			box(8, 52, 68, 8, :shade)
			box(6, 14, 68, 40, :line)
			box(7, 15, 66, 32, :wood)
			box(9, 17, 62, 28, :plank)
			box(7, 15, 66, 1, :shine)
			box(7, 47, 66, 6, :dark)
			box(7, 47, 66, 1, :gold)
			8.times { |i| box(11 + i * 8, 49, 2, 3, :brass) }
		end

		# It sways: seven pictures, from one side to the other.
		def self.pillar
			one = Bitmap.new(96, 320)
			sheet, @b = @b, one
			at(0, 0)
			box(10, 0, 28, 160, :line)
			[[11, 26, :dark], [11, 22, :wood], [13, 16, :plank], [16, 5, :shine]].each { |x, w, color| box(x, 0, w, 160, color) }
			14.times { |i| box(14 + i * 5 % 19, 4 + i * 11, 1, 7, :wood) }
			[0, 50, 100, 146].each do |y|
				box(9, y, 30, 10, :line)
				box(10, y + 1, 28, 8, :brass)
				box(10, y + 1, 22, 6, :gold)
				box(14, y + 2, 6, 2, :glow)
			end
			@b = sheet
			7.times do |i|
				col = i % 2 * 3
				row = 48 + i / 2 * 10
				160.step(1, -8) do |y|
					top = y - 8
					lean = ((i - 3) * 2.0 * (160 - y) / 160).round
					@b.blt((col * 16 + 9 + lean) * 2, (row * 16 + top) * 2, one, Rect.new(18, top * 2, 60, 16))
				end
			end
			one.dispose
		end

		def self.terrace
			at(0, 89); knob
			at(4, 89); knob
			[[1, 0, 16], [2, 0, 16], [3, 0, 16], [0, 8, 16], [4, 0, 8]].each { |col, from, to| at(col, 90); back_rail(from, to) }
			[0, 4].each do |col|
				at(col, 90); rail_side
				(91..93).each { |row| at(col, row); rail_side }
				at(col, 94); front_rail(col == 0 ? 8 : 0, col == 0 ? 16 : 8); post(4, 0, 8, 14, :wine, :red, :rose); box(4, 13, 8, 2, :line)
			end
			[0, 1, 3, 4].each { |col| at(col, 95); front_rail(0, 16) }
			[[1, 8], [3, 0]].each { |col, x| at(col, 95); post(x, 0, 8, 16, :wine, :red, :rose); box(x + 1, 0, 6, 3, :gold) }
			at(2, 95); steps
			# The way down to the hatch, between two hand rails.
			[96, 97].each do |row|
				at(1, row); box(8, 0, 8, 16, :dark); post(8, 0, 6, 16, :wine, :red, :rose)
				at(2, row); steps
				at(3, row); box(0, 0, 8, 16, :dark); post(2, 0, 6, 16, :wine, :red, :rose)
			end
			at(1, 99)
			box(6, 0, 36, 30, :line)
			box(7, 0, 34, 28, :wood)
			box(7, 0, 34, 2, :shine)
			box(11, 4, 26, 21, :line)
			5.times { |i| box(12, 5 + i * 4, 24, 3, [:plank, :wood, :wood, :dark, :dark][i]) }
			# A lantern on each corner.
			[[1, 104], [4, 104], [1, 107], [4, 107]].each { |col, row| at(col, row); lantern }
		end

		def self.steps
			box(0, 0, 16, 16, :plank)
			4.times { |i| box(0, i * 4, 16, 1, :shine); box(0, i * 4 + 3, 16, 1, :wood) }
		end

		def self.back_rail(from, to)
			box(from, 0, to - from, 5, :line)
			box(from, 1, to - from, 3, :red)
			box(from, 1, to - from, 1, :rose)
			(from...to).step(8) { |x| box(x + 3, 5, 2, 6, :wine) }
			box(from, 11, to - from, 3, :line)
			box(from, 12, to - from, 1, :red)
		end

		def self.front_rail(from, to)
			box(from, 4, to - from, 12, :dark)
			back_rail(from, to)
			box(from, 14, to - from, 2, :line)
		end

		def self.lantern
			post(20, 14, 8, 32, :wine, :red, :rose)
			box(18, 43, 12, 4, :line)
			box(19, 43, 10, 3, :gold)
			box(15, 8, 18, 14, :line)
			box(16, 10, 16, 10, :gold)
			box(18, 11, 12, 8, :glow)
			box(23, 10, 2, 10, :brass)
			box(13, 6, 22, 4, :line)
			box(14, 6, 20, 3, :red)
			box(17, 3, 14, 4, :line)
			box(18, 4, 12, 3, :red)
			box(18, 4, 12, 1, :rose)
			box(22, 0, 4, 4, :gold)
		end

		# The picture around the terrace: the evening sky, and the roofs below. The
		# maps keep it in four strips, one next to the other in the tileset.
		def self.sky
			view = Bitmap.new(464 * 2, 512 * 2)
			sheet, @b = @b, view
			at(0, 0)
			0.step(508, 4) do |y|
				a, z = SKY.each_cons(2).find { |_, n| y < n[0] }
				k = (y - a[0]).to_f / (z[0] - a[0])
				box(0, y, 464, 4, Color.new(*(1..3).map { |i| (a[i] + (z[i] - a[i]) * k).round }))
			end
			CLOUDS.each { |x, y, size| cloud(x, y, size) }
			roof(256, 416, 73, 79)
			box(98, 424, 268, 20, :wine)
			33.times { |i| box(100 + i * 8, 426, 4, 16, i.even? ? :red : :paper) }
			box(86, 422, 292, 4, :line)
			roof(444, 512, 150, 70)
			@b = sheet
			[[0, 110, 32], [8, 145, 32], [16, 180, 32], [24, 215, 32]].each do |col, row, rows|
				@b.blt(0, row * 32, view, Rect.new(col * 32, 0, [256, (29 - col) * 32].min, rows * 32))
			end
			view.dispose
		end

		def self.cloud(x, y, size)
			[[Color.new(200, 136, 160), 2], [Color.new(248, 208, 192), 0], [Color.new(255, 236, 216), -3]].each do |color, down|
				[[-2, 0, 0.6], [-1, -0.25, 0.8], [0, -0.5, 1], [1, -0.2, 0.85], [2, 0, 0.6]].each do |dx, dy, k|
					r = (size * k).round + (down < 0 ? down : 0)
					cy = y + dy * size + down
					(-r).step([r, (y + size / 3 + down - cy).to_i].min, 2) do |i|
						half = Math.sqrt(r * r - i * i).round
						left = [(x + dx * size * 0.9).round - half, 0].max
						right = [(x + dx * size * 0.9).round + half, 464].min
						box(left, (cy + i).round, right - left, 2, color) if right > left
					end
				end
			end
		end

		# A roof that opens towards the bottom, its middle under the steps.
		def self.roof(top, bottom, half, more)
			width = lambda { |y| half + (more * ((y - top).to_f / (bottom - top))**1.6).round }
			top.step(bottom - 1, 2) do |y|
				w = width.call(y)
				box(232 - w - 2, y, w * 2 + 4, 2, :line)
				box(232 - w, y, w * 2, 2, (y - top) % 8 == 6 ? :gap : :tile)
			end
			0.step(half + more, 8) do |x|
				from = (top...bottom).step(2).find { |y| width.call(y) > x + 3 } or next
				[232 + x, 232 - x].uniq.each { |at_x| box(at_x - 1, from, 2, bottom - from, :ridge) }
			end
			return if bottom >= 512
			w = width.call(bottom)
			box(232 - w - 4, bottom, w * 2 + 8, 6, :line)
			box(232 - w - 3, bottom + 1, w * 2 + 6, 3, :gold)
		end
	end

	# Two Pokemon of the maps could not be seen: their pictures are not in the
	# game. They are made from its own ones.
	def self.draw_missing
		RetrodexControls.modify_picture(%r{Graphics[/\\]Tilesets[/\\]special_locations(\.png)?\z}i) { |b| Tower.draw(b) }
		RetrodexControls.replace_picture(%r{Graphics[/\\]Characters[/\\]pokemon 19(\.png)?\z}i, 256, 256) do |b|
			from = Bitmap.new('Graphics/Characters/LICKITUNG')
			b.blt(0, 0, from, from.rect)
			from.dispose
		end
		RetrodexControls.replace_picture(%r{Graphics[/\\]Characters[/\\]Pokemon_Hooh(\.png)?\z}i, 512, 512) do |b|
			from = Bitmap.new('Graphics/Pokemon/Front/HOOH')
			16.times { |i| b.stretch_blt(Rect.new(i % 4 * 128, i / 4 * 128, 128, 128), from, from.rect) }
			from.dispose
		end
	end

	# Pika Fly's last page named keys of a PC. Then the defects of the game: Me
	# First ended the battle with an error (the move has function_code, not
	# function, since Essentials 21), the box of the slot hid the line of the
	# Pokedex, and a type asked for no other type looked for a constant that is
	# gone.
	PLUGINS = [
		['Orre: phone buttons in Pika Fly', [
			['["ENTER - Play Again"', '[RetrodexControls.keys_or("A - Play Again", "ENTER - Play Again")'],
			['["ESC - Quit"', '[RetrodexControls.keys_or("B - Quit", "ESC - Quit")'],
		]],
		['Orre: Me First', [['@moveBlacklist.include?(oppMove.function)', '@moveBlacklist.include?(oppMove.function_code)']]],
		['Orre: Pokedex in the save window', RetrodexCopper::PLUGINS[1][1]],
		['Orre: no other type', [['Effectiveness::NORMAL_EFFECTIVE_ONE if', 'Effectiveness::NORMAL_EFFECTIVE if']]],
	]

	def self.game?
		RetrodexControls.game_title =~ /\APok[e\u00e9]mon Orre\z/i ? true : false
	end

	def self.run
		return unless game?
		RetrodexCopper.add_buttons(Input)
		PATCHES.each { |name, what, changes| RetrodexSource.patch_script(name, what, changes) }
		RetrodexSource.on_load_data(/PluginScripts\.rxdata\z/i) { |data| RetrodexSource.patch_plugins(data, PLUGINS) }
		if RetrodexSource.patch_script('UI_Controls', 'Orre: phone controls page', replace: RetrodexCopper::CONTROLS)
			RetrodexControls.replace_picture(RetrodexCopper::HELP_PICTURE, 512, 384) { |b| RetrodexControls.draw_page(b, RetrodexControls.pick(ROWS), :continue) }
		end
		RetrodexCopper::PICTURES.each do |name, draw|
			re = %r{(\A|[/\\])Graphics[/\\]#{name.split('/').map { |n| Regexp.escape(n) }.join('[/\\\\]')}(\.png)?\z}i
			RetrodexControls.modify_picture(re) { |b| draw.call(b) unless RetrodexControls.keyboard? }
		end
		# Three Pokemon Centers asked for a music that is not in the game: they were silent.
		RetrodexSource.on_load_data(/Map(081|175|240)\.rxdata\z/i) { |map| map.bgm.name = 'XD 17 Pokemon Center' if map.bgm.name == 'Poke Center' }
		draw_missing
		RetrodexSource.log('Orre: phone buttons ready')
	rescue Exception => e
		RetrodexSource.log("Orre controls not set: #{e.class}: #{e.message}")
	end
end
# <<< retrodex-orre

# >>> retrodex-oneshot (tested by modules/retrodex-engine/test/retrodex_games_test.rb)
# OneShot: The Pancake Episode (free, by Future Cat). Its engine is a fork of mkxp
# with modules that ours does not have: here is what the game's scripts use of
# them (the values are those of the fork, github.com/elizagamedev/mkxp-oneshot).
# The rest is the phone's buttons and the save that the game promises.
module RetrodexOneShot
	ROWS = {
		'it' => [
			[:dpad, 'Muoviti e scorri i menu'],
			['A', 'Interagisci e conferma'],
			['B', 'Indietro. Tienilo premuto per correre'],
			['X', 'Menu: istruzioni e impostazioni (anche START)'],
			['Y', 'Inventario'],
			['R', 'Salta i testi, se attivo nelle impostazioni'],
			['SELECT', "Metti via l'oggetto scelto"],
		],
		'en' => [
			[:dpad, 'Move and go through the menus'],
			['A', 'Interact and confirm'],
			['B', 'Back. Hold it to run'],
			['X', 'Menu: notes and settings (START too)'],
			['Y', 'Inventory'],
			['R', 'Skip text, if turned on in the settings'],
			['SELECT', 'Put away the chosen item'],
		],
		'es' => [
			[:dpad, "Mu\u00e9vete y recorre los men\u00fas"],
			['A', "Interact\u00faa y confirma"],
			['B', "Atr\u00e1s. Mantenlo pulsado para correr"],
			['X', "Men\u00fa: notas y ajustes (tambi\u00e9n START)"],
			['Y', 'Inventario'],
			['R', "Omite el texto, si lo activas en los ajustes"],
			['SELECT', 'Guarda el objeto elegido'],
		],
		'fr' => [
			[:dpad, "D\u00e9place-toi et parcours les menus"],
			['A', 'Interagis et confirme'],
			['B', 'Retour. Maintiens-le pour courir'],
			['X', "Menu : notes et param\u00e8tres (START aussi)"],
			['Y', 'Inventaire'],
			['R', "Passe le texte, si activ\u00e9 dans les param\u00e8tres"],
			['SELECT', "Range l'objet choisi"],
		],
	}

	# The languages the game has, by the app's code; English for the others.
	LANGUAGES = { 'es' => 'es', 'fr' => 'fr', 'ja' => 'ja', 'ko' => 'ko', 'tr' => 'tr', 'zh' => 'zh_CN' }

	def self.language
		LANGUAGES.fetch($RETRODEX_LANG.to_s.downcase, 'en')
	end

	# SELECT is A on a keyboard: "Deactivate", as the Back button in the original.
	KEYS = { ACTION: :C, CANCEL: :B, MENU: :A, ITEMS: :Z, RUN: :B, DEACTIVATE: :X }

	def self.add_input(input)
		KEYS.each { |name, key| input.const_set(name, input.const_get(key)) unless input.const_defined?(name, false) }
		# Closing is the app's business: the engine ends the game by itself.
		input.define_singleton_method(:quit?) { false } unless input.respond_to?(:quit?)
	end

	# Two volumes, 0 to 100: one for the music (BGM and ME), one for the sounds
	# (BGS and SE). Kept here as whole numbers: the engine's own bgm_volume loses
	# one now and then (29 comes back as 28) and the setting would not go up.
	module Volume
		# The old methods are held here and not under another name: on iPhone the
		# next game finds the same Audio, with its own methods put back.
		def self.add(audio)
			volumes = { bgm: 100, sfx: 100 }
			playing = nil
			%i[me bgs se].each do |kind|
				old = audio.method(:"#{kind}_play")
				audio.define_singleton_method(:"#{kind}_play") do |file, volume = 100, *rest|
					playing = [file, volume, *rest] if kind == :bgs
					old.call(file, (volume * volumes[kind == :me ? :bgm : :sfx] / 100).to_i, *rest)
				end
			end
			%i[bgs_stop bgs_fade].each do |name|
				old = audio.method(name)
				audio.define_singleton_method(name) do |*args|
					playing = nil
					old.call(*args)
				end
			end
			audio.define_singleton_method(:bgm_volume) { volumes[:bgm] }
			audio.define_singleton_method(:sfx_volume) { volumes[:sfx] }
			audio.define_singleton_method(:bgm_volume=) do |value|
				volumes[:bgm] = value.to_i.clamp(0, 100)
				bgm_set_volume(volumes[:bgm])
			end
			# Also the sound that is playing: the same file goes on, at the new volume.
			audio.define_singleton_method(:sfx_volume=) do |value|
				volumes[:sfx] = value.to_i.clamp(0, 100)
				bgs_play(*playing) if playing
			end
		end
	end

	module Engine
		module Msg
			INFO, YESNO, WARN, ERR = 0, 1, 2, 3
		end
		OS = 'retrodex'
		DE = ''
		JOURNAL = ''
		# The scripts want a name; this episode never shows it. Not the one of the
		# phone or of the account.
		USER_NAME = 'Player'

		class << self
			def crc32(text)
				Zlib.crc32(text)
			end

			# Only damaged saves ask for it in this episode.
			def msgbox(_type, text = '', *)
				RetrodexSource.log("OneShot: #{text}")
				RetrodexSaveCheck.show.call(text.to_s.strip)
				true
			end

			# Buttons of the original's windows, its close button, its puzzles.
			%i[set_yes_no allow_exit exiting shake reset_obscured].each { |m| define_method(m) { |*| nil } }

			def obscured_cleared?
				false
			end

			def textinput(*)
				''
			end
		end
	end

	# "Enabled" only makes the game take LANG: without Steam it is always English.
	module SteamStub
		LANG = nil

		def self.enabled?
			true
		end

		def self.unlock(*) end
		def self.lock(*) end

		def self.unlocked?(*)
			false
		end
	end

	# A second program and the computer's wallpaper: nothing here.
	module JournalStub
		def self.active?
			false
		end

		def self.set(*) end
		def self.setLang(*) end
	end

	module WallpaperStub
		def self.set(*) end
		def self.reset(*) end
	end

	def self.save_folder
		dir = ENV['RETRODEX_SAVE_DIR'].to_s
		dir = System.data_directory.to_s if dir.empty?
		dir.sub(%r{[/\\]+\z}, '')
	end

	def self.add_modules
		require 'zlib' unless defined?(Zlib)
		%i[SAVE_PATH GAME_PATH DOCS_PATH].each { |name| Engine.const_set(name, save_folder) unless Engine.const_defined?(name, false) }
		Engine.const_set(:LANG, language) unless Engine.const_defined?(:LANG, false)
		{ Oneshot: Engine, Steam: SteamStub, Journal: JournalStub, Wallpaper: WallpaperStub }.each do |name, mod|
			Object.const_set(name, mod) unless Object.const_defined?(name)
		end
		add_input(Input)
		Volume.add(Audio)
		# Maps that go round: none in this episode.
		Tilemap.send(:attr_accessor, :wrapping) unless Tilemap.method_defined?(:wrapping=)
		# A puzzle of OneShot with the window's position, not in this episode.
		Sprite.send(:attr_accessor, :obscured) unless Sprite.method_defined?(:obscured=)
		add_texts(Bitmap)
	end

	# The game's translated texts are objects of its own that turn into strings when
	# asked (to_str), as its engine did: ours wants the string.
	def self.add_texts(bitmap)
		%i[draw_text text_size].each do |name|
			old = bitmap.instance_method(name)
			bitmap.send(:define_method, name) do |*args|
				old.bind_call(self, *args.map { |a| !a.is_a?(String) && a.respond_to?(:to_str) ? a.to_str : a })
			end
		end
	end

	# The save. "Closing the game will save your progress. This game also autosaves
	# after some key events", its instructions say, but a variable that the story of
	# OneShot sets, and this episode never does, stopped every save. It saves when
	# an event ends (and on closing, as it already tried to), from the end of the
	# introduction. The names end in .rxdata, the saves that the app exports and
	# keeps in the cloud.
	UNSET = '  if ($game_variables[3] == 0)'
	SAVES = [
		["Oneshot::SAVE_PATH + '/save.dat'", "Oneshot::SAVE_PATH + '/save.rxdata'"],
		["Oneshot::SAVE_PATH + '/p-settings.dat'", "Oneshot::SAVE_PATH + '/p-settings.rxdata'"],
		*([[UNSET, '  if ($game_map.map_id == $data_system.start_map_id)']] * 2),
		# Every copy damaged too: the save is put aside, not deleted.
		["\t\t  File.delete(SAVE_FILE_NAME)\n", "\t\t  File.rename(SAVE_FILE_NAME, SAVE_FILE_NAME + '.damaged')\n"],
		["All save backups corrupt!  Deleting corrupt save and shutting down.", "All the copies of the save are damaged. It was put aside: open the game again to start over."],
		# A copy is missing when the app was closed while it moved them: the search
		# stopped there, with good ones after it.
		*%w[save p-settings].map { |name|
			line = "\t    if !File.exists?(Oneshot::SAVE_PATH + \"/save_backups/#{name}\" + (i).to_s + \".bk\")\n"
			[line, line.sub("if ", "next if i < 6 && ") + line]
		},
		["  return FileTest.exist?(SAVE_FILE_NAME)\n", "  return RetrodexOneShot.save?(SAVE_FILE_NAME)\n"],
		["def quit_game_no_save\n", "def quit_game_no_save\n  RetrodexOneShot.finish(SAVE_FILE_NAME)\n"],
		["  File.open(filename, 'wb') do |file|\n    # Wrire", "  retrodex_player = RetrodexOneShot::Trainer.of($game_oneshot)\n  File.open(filename, 'wb') do |file|\n    # Wrire"],
		["    Marshal.dump($game_temp.footstep_sfx , file)\n  end\nend\n\ndef write_perma_flags", "    Marshal.dump($game_temp.footstep_sfx , file)\n    Marshal.dump(retrodex_player, file)\n  end\nend\n\ndef write_perma_flags"],
	]

	# The app's cloud tells two playthroughs apart by the number that Pokemon games
	# give the player (src/cloud/core/match.ts), and this game has none. It gets
	# one with the first save of a new game. It stays in an object that the game
	# saves, as a plain number, and is written again after everything the game
	# reads: the save also opens where this class does not exist.
	class Trainer
		def self.of(game)
			id = game.instance_variable_get(:@retrodex_id) || game.instance_variable_set(:@retrodex_id, rand(1..0xfffffffe))
			new.tap { |t| t.instance_variable_set(:@id, id) }
		end
	end
	FRAME = [["      # Frame update\n      update\n", "      # Frame update\n      update\n      RetrodexOneShot.autosave\n"]]
	# A damaged file of the settings stopped the game at every start.
	SETTINGS_FILE = [['$persistent = Marshal.load(file)', '$persistent = (Marshal.load(file) rescue Persistent.new)']]

	def self.autosave
		busy = $game_system.map_interpreter.running? || $game_temp.player_transferring || !$scene.is_a?(Scene_Map)
		ended = @busy && !busy
		@busy = busy
		TOPLEVEL_BINDING.receiver.send(:save) if ended
	rescue SystemCallError, IOError => e
		RetrodexSource.log("OneShot: not saved: #{e.class}: #{e.message}")
	end

	# The story is over: the next time it starts from the title. The file stays,
	# nearly empty: if it were deleted the cloud would bring the old one back.
	def self.finish(file)
		File.open(file, 'wb') { |f| Marshal.dump(nil, f) } if File.exist?(file)
	rescue SystemCallError => e
		RetrodexSource.log("OneShot: end not noted: #{e.class}")
	end

	def self.save?(file)
		File.file?(file) && File.size(file) > 16
	end

	# The settings: "Configure Controls (Press F1)" is the original's window, and
	# a phone has no windows to leave the full screen for.
	def self.hidden
		$RETRODEX_DESKTOP ? [8] : [2, 8]
	end

	def self.step(index, by, size)
		loop do
			index = (index + by) % size
			return index unless hidden.include?(index)
		end
	end

	def self.row(index)
		index - hidden.count { |i| i < index }
	end

	def self.setting(text)
		text.to_s.sub('(R)') { "(#{RetrodexControls.label('R')})" }
	end

	NAME = 'spr.bitmap.draw_text(0, 0, spr.bitmap.width, spr.bitmap.height, @data[i])'
	SETTINGS = [
		['ITEM_SPACING * i', 'ITEM_SPACING * RetrodexOneShot.row(i)'],
		['if @visible == false', 'if @visible == false || RetrodexOneShot.hidden.include?(i)'],
		*([[NAME, NAME.sub('@data[i]', 'RetrodexOneShot.setting(@data[i])')]] * 2),
		['@index = (@index - 1) % @data.size', '@index = RetrodexOneShot.step(@index, -1, @data.size)'],
		['@index = (@index + 1) % @data.size', '@index = RetrodexOneShot.step(@index, 1, @data.size)'],
	]

	CONTROLS_PICTURE = %r{[/\\]Pictures[/\\](\w+[/\\])?instruction1(\.png)?\z}i
	OTHER_PICTURE = %r{[/\\]Pictures[/\\](\w+[/\\])?instruction4(\.png)?\z}i

	def self.draw_controls(b)
		page = Bitmap.new(512, 384)
		RetrodexControls.draw_page(page, RetrodexControls.pick(ROWS), :continue)
		b.stretch_blt(b.rect, page, page.rect)
		page.dispose
	end

	# "Although fullscreen is an option, the game is best in windowed mode": the
	# first lines of the page, at the same height in every language.
	def self.draw_other(b)
		b.fill_rect(12, 48, 296, 74, b.get_pixel(14, 44))
	end

	def self.game?
		RetrodexHiddenScripts.active? && $RGSS_SCRIPTS.any? { |s| s[1] == 'Game_Oneshot' }
	end

	def self.run
		return unless game?
		add_modules
		patch = RetrodexSource.method(:patch_script)
		patch.call('SaveLoad', 'OneShot: the promised save', SAVES) && patch.call('Scene_Map', 'OneShot: autosave', FRAME)
		patch.call('Persistent', 'OneShot: damaged settings', SETTINGS_FILE)
		patch.call('Window_Settings', 'OneShot: no PC settings', SETTINGS)
		RetrodexControls.replace_picture(CONTROLS_PICTURE, 640, 480) { |b| draw_controls(b) }
		RetrodexControls.modify_picture(OTHER_PICTURE) { |b| draw_other(b) } unless $RETRODEX_DESKTOP
		RetrodexSource.log('OneShot: ready')
	rescue Exception => e
		RetrodexSource.log("OneShot changes not set: #{e.class}: #{e.message}")
	end
end
# <<< retrodex-oneshot

# >>> retrodex-slot-keys (tested by modules/retrodex-engine/test/retrodex_games_test.rb)
# The slot machine of nearly every Essentials game says "C STOP" and "X EXIT"
# at the top of its picture (Reborn: Z), the PC's keys. On the phone the discs
# say A and B. Games whose picture has a plain top are left alone.
module RetrodexSlotKeys
	PICTURE = %r{(\A|[/\\])Graphics[/\\](Pictures|UI)[/\\]Slot Machine[/\\]bg(\.png)?\z}i
	DISCS = [[294, 'A'], [414, 'B']]

	def self.draw(b)
		return if b.width != 512 || RetrodexControls.keyboard?
		back = b.get_pixel(290, 1)
		DISCS.each do |x, button|
			# Gadir Deluxe: this disc is a little further left.
			x = 286 if x == 294 && b.get_pixel(287, 16) != back
			ink = b.get_pixel(x, 16)
			next if ink == back
			b.fill_rect(x + 3, 9, 18, 14, ink)
			b.fill_rect(x + 5, 7, 14, 18, ink)
			RetrodexControls.fit_text(b, x, 5, 24, 22, RetrodexControls.label(button), back, 22, 1)
		end
	end

	# Region map, Pokegear, jukebox, phone and badge case of the older
	# Essentials: "X BACK" (and "C CALL") in white discs at the top right.
	# Only a picture that has a disc right there is changed.
	# "LLAMAR" (Opalo) is longer: its disc is further left.
	TOP_PICTURES = {
		%r{(\A|[/\\])Graphics[/\\](Pictures|UI)[/\\](mapbg|jukeboxbg|pokegearbgf?|Pokegear[/\\]bg(_f)?)(\.png)?\z}i => [[410, 2, 'B']],
		%r{(\A|[/\\])Graphics[/\\](Pictures|UI)[/\\]phonebg(\.png)?\z}i => [[290, 2, 'A'], [266, 2, 'A'], [410, 2, 'B']],
		%r{(\A|[/\\])Graphics[/\\](Pictures|UI)[/\\]Pokegear[/\\]badgebg(\.png)?\z}i => [[402, 18, 'B']],
	}

	def self.white?(c)
		c.red > 230 && c.green > 230 && c.blue > 230
	end

	# Left, right, top and bottom of the disc are white, the corners are not.
	def self.disc?(b, x, y)
		[[1, 12], [22, 12], [12, 1], [12, 22]].all? { |dx, dy| white?(b.get_pixel(x + dx, y + dy)) } &&
			[[0, 0], [23, 0], [0, 23], [23, 23]].none? { |dx, dy| white?(b.get_pixel(x + dx, y + dy)) }
	end

	def self.draw_top(b, discs)
		return if b.width != 512 || b.height != 384 || RetrodexControls.keyboard?
		discs.each do |x, y, button|
			next unless disc?(b, x, y)
			white = b.get_pixel(x + 1, y + 12)
			back = b.get_pixel(x - 2, y + 20)
			b.fill_rect(x + 2, y + 6, 20, 12, white)
			b.fill_rect(x + 4, y + 4, 16, 16, white)
			b.fill_rect(x + 6, y + 2, 12, 20, white)
			b.font.size = 22
			b.font.color = back
			b.draw_text(x, y + 1 + RetrodexControls.ink_offset(b, 22), 24, 22, button, 1)
		end
	end

	def self.run
		RetrodexControls.modify_picture(PICTURE) { |b| draw(b) }
		TOP_PICTURES.each { |re, discs| RetrodexControls.modify_picture(re) { |b| draw_top(b, discs) } }
	end
end
# <<< retrodex-slot-keys

# >>> retrodex-drawn-keys (tested by modules/retrodex-engine/test/retrodex_games_test.rb)
# Keys of a PC's keyboard drawn inside the pictures of the games: on the phone
# (and with a controller) the same place says the phone's button. On a keyboard
# the pictures are right and stay as they are. Letters are drawn dot by dot,
# doubled like the games' own, so no font is needed.
module RetrodexDrawnKeys
	BIG = {
		'A' => %w[.###. ##.## ##.## ##### ##.## ##.## ##.##],
		'B' => %w[####. ##.## ##.## ####. ##.## ##.## ####.],
		'L' => %w[##... ##... ##... ##... ##... ##... #####],
		'R' => %w[####. ##.## ##.## ####. ##.## ##.## ##.##],
		'X' => %w[##.## ##.## .###. ..#.. .###. ##.## ##.##],
		'Y' => %w[##.## ##.## ##.## .###. ..#.. ..#.. ..#..],
		'SEL' => %w[###.###.#.. #...#...#.. #...#...#.. ###.##..#.. ..#.#...#.. ..#.#...#.. ###.###.###],
	}
	SMALL = {
		'A' => %w[.##. #..# #### #..# #..#],
		'B' => %w[###. #..# ###. #..# ###.],
		'L' => %w[#... #... #... #... ####],
		'R' => %w[###. #..# ###. #.#. #..#],
		'X' => %w[#...# .#.#. ..#.. .#.#. #...#],
		'Y' => %w[#...# .#.#. ..#.. ..#.. ..#..],
		'SEL' => %w[###.###.#.. #...#...#.. ###.##..#.. ..#.#...#.. ###.###.###],
		'x' => %w[#.# #.# .#. #.# #.#],
	}
	WHITE = [248, 248, 248]
	BLACK = [0, 0, 0]

	# The box goes under the colours found at its left, row by row, and the
	# button is written in the middle of it. paper: one colour for all of it,
	# or the place of a dot that has it.
	def self.key(b, x, y, w, h, name, ink, edge = nil, letters = BIG, paper: nil)
		paper = color(b, *paper) if paper && paper.length == 2
		h.times { |row| b.fill_rect(x, y + row, w, 1, paper ? Color.new(*paper) : b.get_pixel(x - 2, y + row)) }
		rows = letters[name]
		left = x + (w - rows[0].length * 2) / 2
		top = y + (h - rows.length * 2) / 2
		write(b, left, top, rows, edge, 2) if edge
		write(b, left, top, rows, ink, 0)
	end

	def self.write(b, x, y, rows, ink, around)
		ink = Color.new(*ink)
		rows.each_with_index do |row, j|
			row.each_char.with_index do |dot, i|
				b.fill_rect(x + i * 2 - around, y + j * 2 - around, 2 + around * 2, 2 + around * 2, ink) if dot == '#'
			end
		end
	end

	# A round key 24 dots wide with its letter cut out: filled, then the button
	# in the colour around it. Only where there is one.
	def self.disc(b, x, y, name)
		fill = b.get_pixel(x + 2, y + 12)
		back = b.get_pixel(x - 4, y + 12)
		return if fill == back
		[[2, 6, 20, 12], [4, 4, 16, 16], [6, 2, 12, 20]].each { |dx, dy, w, h| b.fill_rect(x + dx, y + dy, w, h, fill) }
		write(b, x + 7, y + 5, BIG[name], [back.red, back.green, back.blue], 0)
	end

	# A small round key with a dark letter of 10 dots: x and y are the letter's.
	def self.small_disc(b, x, y, name = 'B')
		paper = b.get_pixel(x - 2, y)
		return unless paper.red > 190 && paper.green > 190 && paper.blue > 190
		key(b, x, y, 10, 10, name, [77, 69, 70], nil, SMALL)
	end

	# The black strip "PRESS ENTER" under the title.
	def self.strip(b)
		RetrodexTGOM.draw_strip(b) if b.width == 512 && b.height == 10
	end

	def self.white_key(x, y, w, h, name, states = [0])
		->(b) { states.each { |dy| key(b, x, y + dy, w, h, name, WHITE, BLACK) } }
	end

	# The notes' key (CTRL, or the wider ACTION), and "X:Quit" where it is.
	def self.flip(b, x = 48, w = 32, quit = 28)
		key(b, x, 219, w, 9, 'X', WHITE, nil, SMALL, paper: [64, 228])
		key(b, quit, 342, 14, 22, 'B', WHITE, [57, 57, 57]) if quit
	end

	TITLE = { 'Titles/start' => ->(b) { strip(b) } }
	TITLE_WORDS = { 'Titles/pokestart' => ->(b) { RetrodexGSVitro.draw_title(b) } }
	CLOSE = ->(b) { disc(b, 410, 2, 'B') }
	EXIT = ->(b) { small_disc(b, 472, 8) }
	EXIT_WIDE = ->(b) { small_disc(b, 474, 8) }
	SHUTDOWN = ->(b) { small_disc(b, 490, 364) }
	FLIP_ACTION = ->(b) { flip(b, 40, 48, nil) }
	# "ACTION" on the two states of a button of the battle.
	ACTION = white_key(58, 16, 76, 22, 'X', [0, 46])
	GREY = [23, 25, 26]

	OPALO = TITLE.merge(TITLE_WORDS).merge(
		'Pictures/pokedexbg' => lambda do |b|
			ink = [200, 208, 216]
			disc(b, 14, 346, 'B')
			key(b, 126, 350, 30, 16, 'SEL', ink, paper: BLACK)
			key(b, 282, 350, 56, 16, 'L', ink, paper: BLACK)
			key(b, 406, 350, 56, 16, 'R', ink, paper: BLACK)
		end,
		'Pictures/pokedexSearchbg' => CLOSE,
		'Pictures/pokedexEntry' => CLOSE,
		'Pictures/pokedexNest' => CLOSE,
		'Pictures/pokedexForm' => CLOSE,
		'Pictures/bagReg' => ->(b) { RetrodexGSVitro.draw_mark(b, 'SEL') },
		'Pictures/battleMegaEvo' => white_key(58, 16, 14, 22, 'X'),
		'Pictures/Voltorb Flip/boardbg' => ->(b) { flip(b) }
	)

	VITRO_INK = [26, 25, 32]
	UNOWN_PAD = lambda do |b|
		ink = [140, 123, 66]
		[[70, 'A'], [194, 'L'], [284, 'X'], [380, 'B']].each { |x, name| key(b, name == 'L' ? 190 : x, 364, name == 'L' ? 18 : 10, 10, name, ink, nil, SMALL) }
	end
	GSVITRO = {
		'Pictures/Battle/battleMegaEvo' => ->(b) { key(b, 46, 14, 18, 18, 'X', [161, 235, 255]) },
		'Pictures/Battle/battleZMove' => white_key(58, 16, 14, 22, 'X'),
		'Pictures/Battle/cursor_ultra' => white_key(58, 16, 14, 22, 'X'),
		'Pictures/Battle/battleDynamax' => ->(b) { key(b, 40, 6, 14, 20, 'X', WHITE, paper: BLACK) },
		'Pictures/Battle/infoButton' => ->(b) { key(b, 8, 10, 10, 10, 'L', [145, 145, 145], nil, SMALL) },
		'Pictures/Battle/shortBall' => ->(b) { key(b, 48, 10, 10, 10, 'R', [145, 145, 145], nil, SMALL) },
		'Pictures/Mining/miningbg' => ->(b) { key(b, 484, 2, 16, 18, 'X', WHITE, BLACK) },
		'Pictures/Storage/box' => lambda do |b|
			key(b, 24, 16, 16, 16, 'L', [240, 248, 248], paper: [30, 33])
			key(b, 280, 16, 16, 16, 'R', [240, 248, 248], paper: [286, 32])
		end,
		'Pictures/Pokedex/pokedexbg' => lambda do |b|
			key(b, 90, 356, 12, 16, 'B', VITRO_INK)
			key(b, 328, 356, 24, 16, 'SEL', VITRO_INK)
		end,
		'Pictures/Pokedex/pokedexbg_fr' => lambda do |b|
			key(b, 66, 354, 12, 18, 'B', VITRO_INK)
			key(b, 330, 354, 26, 18, 'SEL', VITRO_INK)
		end,
		'Pictures/Pokedex/pokedexSearchbg' => ->(b) { key(b, 344, 10, 12, 16, 'B', VITRO_INK) },
		'Pictures/Pokedex/pokedexSearchbg_fr' => ->(b) { key(b, 318, 8, 12, 18, 'B', VITRO_INK) },
		'Pictures/BlocUnown/bg' => UNOWN_PAD,
		'Pictures/BlocUnown/bg_fr' => UNOWN_PAD,
		'Pictures/Slot Machine/bg_fr' => ->(b) { disc(b, 242, 2, 'A'); disc(b, 378, 2, 'B') },
		'Pictures/Voltorb Flip/boardbg' => ->(b) { flip(b) },
		'Pictures/Voltorb Flip/boardbg_en' => ->(b) { flip(b) },
		'Pictures/Voltorb Flip/boardbg_fr' => ->(b) { flip(b, 48, 32, 17) },
	}

	TGOM = {
		'Pictures/Battle/cursor_mega' => white_key(58, 16, 14, 22, 'X', [0, 46]),
		'Pictures/Battle/cursor_shift' => white_key(96, 16, 26, 22, 'SEL'),
		'Pictures/Voltorb Flip/boardbg' => ->(b) { flip(b) },
	}
	RANKUP = TGOM.merge('Pictures/Battle/cursor_shift' => white_key(100, 16, 14, 22, 'Y'))

	FIREASH = TITLE.merge(
		'Pictures/Battle/cursor_mega' => ACTION,
		'Pictures/Battle/cursor_ultra' => ACTION,
		'Pictures/Battle/cursor_zmove' => ACTION,
		'Pictures/Battle/cursor_dynamax' => ACTION,
		'Pictures/Battle/cursor_shift' => white_key(94, 16, 84, 22, 'R'),
		'Pictures/Party/box_link' => ->(b) { key(b, 10, 9, 68, 18, 'R', WHITE, [16, 88, 208]) },
		'Pictures/Voltorb Flip/boardbg' => FLIP_ACTION
	)

	# The Pokedex of Unbreakable Ties: ESC at the bottom right of every page.
	ESC = ->(b) { key(b, 462, 358, 26, 14, 'B', [181, 181, 181]) }
	ENTER = lambda do |b|
		b.fill_rect(52, 298, 38, 22, Color.new(0, 0, 0, 0))
		key(b, 86, 298, 22, 22, 'A', [148, 239, 24], [49, 90, 16], paper: [0, 0, 0, 0])
	end
	UT = TITLE.merge(
		'Pictures/Battle/cursor_mega' => ACTION,
		'Pictures/Party/box_link' => FIREASH['Pictures/Party/box_link'],
		'Pictures/Voltorb Flip/boardbg' => FLIP_ACTION,
		'Pictures/Pokedex/list_overlay' => lambda do |b|
			ESC.call(b)
			ENTER.call(b)
			key(b, 322, 356, 46, 18, 'X', [181, 181, 181])
		end,
		'Pictures/Pokedex/listsearch_overlay' => ->(b) { ESC.call(b); ENTER.call(b) },
		'Pictures/Pokedex/info_overlay' => ESC,
		'Pictures/Pokedex/forms_overlay' => ESC,
		'Pictures/Pokedex/overlay_area' => ESC
	)
	4.times do |i|
		UT["Pictures/gameover_#{i}"] = lambda do |b|
			band = Bitmap.new(200, 10)
			RetrodexTGOM.draw_strip(band)
			b.blt(156, i == 3 ? 351 : 352, band, Rect.new(0, 0, 200, 10))
			band.dispose
		end
	end

	REUNION = TITLE.merge(
		'UI/Battle/cursor_mega' => ACTION,
		'UI/Battle/cursor_shift' => white_key(94, 16, 84, 22, 'Y'),
		'UI/Voltorb Flip/Voltorb Flip bg' => FLIP_ACTION
	)

	# Mega Evolution and Z-Moves, ">A<" beside the symbol.
	ARROWS = ->(b) { key(b, 52, 18, 40, 20, 'SEL', WHITE, GREY, SMALL) }
	DARK = [77, 69, 70]
	DESOLATION_DEX = lambda do |b|
		EXIT.call(b)
		key(b, 58, 343, 28, 11, 'L', DARK, nil, SMALL, paper: [70, 342])
		key(b, 107, 343, 29, 11, 'R', DARK, nil, SMALL, paper: [120, 342])
		key(b, 447, 343, 51, 11, 'X', DARK, nil, SMALL, paper: [470, 342])
	end
	DESOLATION = TITLE_WORDS.merge(
		'Pictures/Battle/battleMegaEvo' => ARROWS,
		'Pictures/Battle/battleZMove' => ARROWS,
		'Pictures/Voltorb Flip/boardbg' => ->(b) { flip(b) }
	)
	['Pictures/', 'Pictures/Pokedex/'].each do |folder|
		DESOLATION["#{folder}pokedexbg"] = DESOLATION_DEX
		DESOLATION["#{folder}pokedexSearchbg"] = CLOSE
		%w[AdvancedPokedex pokedexEntry pokedexForm pokedexNest].each { |name| DESOLATION[folder + name] = EXIT }
	end
	%w[navbg nav2 navbgFieldNotes Pokegear/TimeWeather/navbgtw].each { |name| DESOLATION["Pictures/#{name}"] = SHUTDOWN }
	%w[fieldapp jinxscentbg jukeboxbg mapbg pokegearbg].each { |name| DESOLATION["Pictures/#{name}"] = CLOSE }

	REBORN = TITLE.merge(
		'Pictures/Battle/battleMegaEvo' => ARROWS,
		'Pictures/Battle/battleZMove' => ARROWS,
		'Pictures/Battle/battleFieldApp' => ->(b) { key(b, 16, 6, 12, 16, 'X', WHITE, GREY, SMALL) },
		'Pictures/Battle/battlePulseDex' => ->(b) { key(b, 6, 6, 38, 16, 'SEL', WHITE, GREY, SMALL) },
		'Pictures/Pokedex/pokedexbg' => lambda do |b|
			EXIT_WIDE.call(b)
			key(b, 60, 344, 14, 10, 'L', DARK, nil, SMALL)
			key(b, 90, 344, 18, 10, 'R', DARK, nil, SMALL, paper: [100, 342])
			key(b, 488, 344, 12, 10, 'X', DARK, nil, SMALL)
		end,
		'Pictures/fieldapp' => CLOSE,
		'Pictures/Pokegear/pokegearbg' => CLOSE,
		'Pictures/mapbg' => ->(b) { small_disc(b, 490, 8) },
		'Pictures/Voltorb Flip/boardbg' => ->(b) { flip(b) }
	)
	%w[pokedexSearchbg pokedexEntry pokedexForm pokedexNest].each { |name| REBORN["Pictures/Pokedex/#{name}"] = EXIT_WIDE }
	%w[navbg jukeboxbg Pokegear/TimeWeather/navbgtw].each { |name| REBORN["Pictures/#{name}"] = SHUTDOWN }

	# Every species' page of Reborn's PULSE Dex.
	PULSE_PAGES = %r{(\A|[/\\])Graphics[/\\]Pictures[/\\]PulseDex[/\\][^/\\]+\z}i

	# "(A) MOVES" of a Pokemon's data: the word goes a little to the right, and
	# the button is written without its disc, which is too small for SELECT.
	def self.draw_moves(b)
		return unless b.width == 88 && b.height == 34
		ink = b.get_pixel(8, 16)
		word = copy(b, 24, 6, 56, 20)
		b.blt(28, 6, word, Rect.new(0, 0, 56, 20))
		word.dispose
		key(b, 4, 6, 24, 20, 'SEL', [ink.red, ink.green, ink.blue], nil, SMALL, paper: color(b, 4, 8))
	end

	# "SORT A:NAME / Z:TYPE" on the Bag's eight pictures.
	def self.draw_sort(b)
		return if b.width != 512 || b.get_pixel(60, 160) != Color.new(*WHITE)
		back = b.get_pixel(54, 164)
		word = copy(b, 14, 156, 34, 18)
		b.fill_rect(14, 156, 44, 18, back)
		b.blt(4, 156, word, Rect.new(0, 0, 34, 18))
		word.dispose
		key(b, 42, 158, 26, 14, 'SEL', WHITE, nil, SMALL, paper: BLACK)
		key(b, 122, 158, 10, 14, 'x', WHITE, nil, SMALL, paper: BLACK)
	end

	def self.copy(b, x, y, w, h)
		part = Bitmap.new(w, h)
		part.blt(0, 0, b, Rect.new(x, y, w, h))
		part
	end

	def self.color(b, x, y)
		c = b.get_pixel(x, y)
		[c.red, c.green, c.blue]
	end

	GAMES = {
		'RetrodexOpalo' => OPALO, 'RetrodexGSVitro' => GSVITRO, 'RetrodexTGOM' => TGOM, 'RetrodexTGOMRankUp' => RANKUP,
		'RetrodexFireAsh' => FIREASH, 'RetrodexUT' => UT, 'RetrodexReunion' => REUNION,
		'RetrodexDesolation' => DESOLATION, 'RetrodexReborn' => REBORN,
	}

	def self.change(re, &draw)
		RetrodexControls.modify_picture(re) { |b| draw.call(b) unless RetrodexControls.keyboard? }
	end

	def self.run
		game = GAMES.keys.find { |name| Object.const_get(name).game? }
		return unless game
		GAMES[game].each { |name, draw| change(RetrodexAfricanvs.picture(name), &draw) }
		return unless game == 'RetrodexReborn'
		change(PULSE_PAGES, &SHUTDOWN)
		%w[summary5movebtn summary5zmovebtn].each { |name| change(RetrodexAfricanvs.picture("Pictures/Summary/#{name}")) { |b| draw_moves(b) } }
		(1..8).each { |i| change(RetrodexAfricanvs.picture("Pictures/Bag/bagbg#{i}")) { |b| draw_sort(b) } }
	rescue Exception => e
		RetrodexSource.log("Keys in the pictures not changed: #{e.class}: #{e.message}")
	end
end
# <<< retrodex-drawn-keys

# >>> retrodex-autotile-strips (tested by modules/retrodex-engine/test/retrodex_autotile_strips_test.rb)
# Essentials 20 and 21 draw the 48 shapes of an animated tile a quarter at a
# time, for each frame of the animation: 192 copies a frame, up to 3840 for one
# tile, while the map changes. Here the frames are first put side by side, half
# rows that lie one below the other together (29 copies a frame), and then each
# shape is copied for all the frames at once (78 copies in all).
module RetrodexAutotileStrips
	TILE = 32
	HALF = 16
	FULL = [1, 2, 4, 8].freeze # shapes with a tile of their own in sheets 6 tiles high

	class << self
		def fix(src)
			return nil unless src.is_a?(String) && src.include?('  module AutotileExpander') && !src.include?('RetrodexAutotileStrips')
			nl = src.include?("\r\n") ? "\r\n" : "\n" # Rank Up's scripts have the first, Re:Union's the second
			return nil unless src.include?("        pattern = TileDrawingHelper::AUTOTILE_PATTERNS[id >> 3][id % TILESET_TILES_PER_ROW]#{nl}") &&
				src.include?("      expanded_format = (bitmap.height == SOURCE_TILE_HEIGHT * 6)#{nl}") &&
				src.include?("            new_bitmap.blt(dest_x, dest_y, bitmap, rect)#{nl}")
			first = "      return bitmap if bitmap.height == SOURCE_TILE_HEIGHT#{nl}"
			return nil unless src.scan(first).size == 1
			src.sub(first) { first + "      retrodex_drawn = RetrodexAutotileStrips.expand(bitmap) and return retrodex_drawn#{nl}" }
		end

		# The same picture the game would make, or nil: the game makes it.
		def expand(sheet)
			frames = [sheet.width / (3 * TILE), 1].max
			return nil if TilemapRenderer::SOURCE_TILE_WIDTH != TILE || TilemapRenderer::SOURCE_TILE_HEIGHT != TILE ||
				Bitmap.max_size < 4096 || frames * TILE > 4096 || sheet.width > Bitmap.max_size
			return nil if (sheet.respond_to?(:animated?) && sheet.animated?) || (sheet.respond_to?(:hires) && sheet.hires)
			pieces = shapes(sheet.height == 6 * TILE)
			rows = strips(pieces)
			strip = out = nil
			strip = Bitmap.new(frames * TILE, rows.values.sum { |r| r[:high] })
			rows.each do |(left, right, down), r|
				sides = right == left + 1 && down == 0 ? [[left, 0, r[:first], TILE]] : [[left, 0, r[:first], HALF], [right, HALF, r[:first] + down, HALF]]
				sides.each do |column, x, row, wide|
					rect = Rect.new(0, row * HALF, wide, r[:high])
					frames.times do |f|
						rect.x = f * 3 * TILE + column * HALF
						strip.blt(f * TILE + x, r[:at], sheet, rect)
					end
				end
			end
			out = Bitmap.new(frames * TILE, 48 * TILE)
			pieces.each { |y, key, row, high| out.blt(0, y, strip, Rect.new(0, rows[key][:at] + (row - rows[key][:first]) * HALF, frames * TILE, high)) }
			out
		rescue StandardError => e
			out.dispose if out
			out = nil
			System.puts("[Retrodex] animated tiles drawn as before: #{e.class}: #{e.message}") rescue nil
			nil
		ensure
			strip.dispose if strip
		end

		# [y in the result, [left column, right column, how much lower the right one is], row of the left, height]
		def shapes(tall)
			TileDrawingHelper::AUTOTILE_PATTERNS.flatten(1).each_with_index.flat_map do |quarters, id|
				if tall && FULL.include?(id)
					next [[id * TILE, id == 1 || id == 8 ? [0, 1, 0] : [2, 3, 0], id < 4 ? 8 : 10, TILE]]
				end
				a, b = quarters.map { |q| q - 1 }.each_slice(2).map { |l, r| [[l % 6, r % 6, r / 6 - l / 6], l / 6] }
				next [[id * TILE, a[0], a[1], TILE]] if a[0] == b[0] && b[1] == a[1] + 1
				[[id * TILE, a[0], a[1], HALF], [id * TILE + HALF, b[0], b[1], HALF]]
			end
		end

		# For each kind of half row, the rows of the sheet it needs and its place in the strip.
		def strips(pieces)
			at = 0
			pieces.group_by { |p| p[1] }.transform_values do |list|
				first = list.map { |p| p[2] }.min
				high = list.map { |p| p[2] * HALF + p[3] }.max - first * HALF
				r = { first: first, high: high, at: at }
				at += high
				r
			end
		end
	end
end
# <<< retrodex-autotile-strips

# >>> retrodex-bush (tested by modules/retrodex-engine/test/retrodex_bush_test.rb)
# Essentials draws a character in tall grass from a copy of its whole
# sheet, made with 12 copies of which 8 are see-through, and throws it away
# each time the character steps in or out or starts running. On a phone's
# graphics chip those are the most expensive copies there are. The copies of
# the last sheets are kept here and used again.
# A sheet is known by the object itself, which is held here: no other picture
# can be taken for it. Whatever draws on a sheet or on a kept copy ends its use.
module RetrodexBush
	MOST = 24
	Kept = Struct.new(:sheet, :depth, :copy, :users, :left_at, :over)
	@kept = []

	# Added to the sheets and copies held here only, not to the class Bitmap.
	module Watched
		%i[blt stretch_blt fill_rect gradient_fill_rect clear clear_rect set_pixel hue_change
		   draw_text blur radial_blur raw_data= replace_raw mask play goto_and_play goto_and_stop
		   add_frame remove_frame next_frame previous_frame hires=].each do |m|
			next unless Bitmap.method_defined?(m)
			define_method(m) do |*a, **k, &b|
				RetrodexBush.changed(self)
				k.empty? ? super(*a, &b) : super(*a, **k, &b)
			end
		end
	end

	class << self
		attr_reader :kept

		# The same class, worded in three ways: Essentials 16 to 18, 19, and 20 to 21.
		def fix(src)
			return nil if !src.is_a?(String) || !src.include?('class BushBitmap') || src.include?('RetrodexBush')
			body = src[/^class BushBitmap\b.*?^end\b/m] or return nil
			return nil unless body =~ /^\s*def bitmap\s*$/ && body =~ /@bitmaps\.each|for b in @bitmaps/ &&
				body =~ /current\s*=\s*\(?@isBitmap\)?\s*\?\s*0\s*:\s*@bitmap\.currentIndex/ &&
				body =~ /@bitmaps\[current\]\s*=\s*(?:Sprite_Character\.)?pbBushDepthBitmap\(thisBitmap\s*,\s*(?:@depth|\d+)\)/
			src.sub(/^class BushBitmap\b/, 'class BushBitmap; prepend RetrodexBush;')
		end

		# The kept copy for this sheet, or the one the block makes. A copy that
		# is not kept belongs to the game, as before.
		def copy(sheet, depth)
			drop_dead
			i = @kept.index { |k| !k.over && k.depth == depth && k.sheet.equal?(sheet) }
			if i
				@kept.push(k = @kept.delete_at(i))
			else
				made = yield
				return made unless room?
				[sheet, made].each { |b| b.extend(Watched) unless b.singleton_class.include?(Watched) }
				@kept.push(k = Kept.new(sheet, depth, made, 0, 0, false))
			end
			k.users += 1
			k.copy
		end

		# True if the copy is one of these: it is not the game's to free.
		def let_go(copy)
			k = @kept.find { |x| x.copy.equal?(copy) } or return false
			k.users -= 1 if k.users > 0
			k.left_at = Graphics.frame_count
			true
		end

		def changed(bitmap)
			@kept.each { |k| k.over = true if k.sheet.equal?(bitmap) || k.copy.equal?(bitmap) }
		end

		# Copies nobody shows that cannot be used again.
		def drop_dead
			@kept.each { |k| k.over = true if k.sheet.disposed? || k.copy.disposed? }
			@kept.reject! { |k| k.over && free(k) }
		end

		def room?
			return true if @kept.size < MOST
			i = @kept.index { |k| free(k) } or return false
			@kept.delete_at(i)
			true
		end

		# A shadow or a reflection may show it for one more frame.
		def free(k)
			return false if k.users > 0 || (Graphics.frame_count - k.left_at).between?(0, 1)
			k.copy.dispose unless k.copy.disposed?
			true
		end
	end

	def bitmap
		return super if @isTile || @isBitmap || !@bitmap.respond_to?(:length) || @bitmap.length != 1 || @bitmaps[0]
		sheet = @bitmap.bitmap
		return super if !sheet || sheet.disposed? || (sheet.respond_to?(:animated?) && sheet.animated?) ||
			(sheet.respond_to?(:hires) && sheet.hires)
		@bitmaps[0] = RetrodexBush.copy(sheet, @depth) { super }
	end

	def dispose
		@bitmaps.map! { |b| b && RetrodexBush.let_go(b) ? nil : b }
		super
	end
end
# <<< retrodex-bush

# >>> retrodex-empty-tiles (tested by modules/retrodex-engine/test/retrodex_bush_test.rb)
# Essentials 21 empties every tile of the screen that is past the edge of the
# map, 3 a cell, at every frame, also when it is empty already: six calls to
# the engine for each. In a small room that is up to 47% of the scripts' time.
module RetrodexEmptyTiles
	def self.fix(src)
		return nil if !src.is_a?(String) || !src.include?('class TilemapRenderer') || src.include?('RetrodexEmptyTiles')
		nl = src.include?("\r\n") ? "\r\n" : "\n" # Rank Up's scripts have the first, Re:Union's the second
		return nil unless src.include?("class TilemapRenderer#{nl}") && src.include?("  class TileSprite < Sprite#{nl}") &&
			src.include?("          tile.set_bitmap(\"\", 0, false, false, 0, nil)#{nl}") &&
			src.include?("      @need_refresh     = true#{nl}")
		src.sub('  class TileSprite < Sprite') { "  class TileSprite < Sprite; prepend RetrodexEmptyTiles" }
	end

	# What this leaves alone is a tile emptied by this same call and not touched since.
	def set_bitmap(filename, tile_id, autotile, animated, priority, bitmap)
		empty = bitmap.nil? && filename == '' && tile_id == 0 && !autotile && !animated && priority == 0
		return if empty && @retrodex_empty && @need_refresh && @filename == '' && @tile_id == 0 &&
			!@is_autotile && !@animated && @priority == 0 && !@shows_reflection && !@bridge && !visible && self.bitmap.nil?
		super
		@retrodex_empty = empty
	end
end
# <<< retrodex-empty-tiles

# >>> retrodex-battle-pictures (tested by modules/retrodex-engine/test/retrodex_battle_pictures_test.rb)
# The Pokemon of the Elite Battle scripts (Re:Union, Sevii, Xenoverse and
# others): on every frame the game drew the current step of the animation on a
# bitmap again and made two new copies of it, one for the Pokemon and one for
# its shadow, also when the step was the same. Four new textures a frame, left
# to Ruby to free. Now a step already on the bitmap is not drawn again, and
# each sprite keeps its copy of every step.
# What draws on a source, on that bitmap or on a copy is counted there: a
# picture changed by a move's animation is never taken for the game's.
module RetrodexBattlePictures
	# Points kept by one sprite (6 MB); past them only the last step is kept.
	ROOM = 1_500_000
	Made = Struct.new(:from, :from_count, :how, :count)
	Kept = Struct.new(:from, :from_count, :how, :copy, :count)
	Set = Struct.new(:buffer, :list, :full)

	# Added to the bitmaps used here only, not to the class Bitmap.
	module Counted
		attr_accessor :retrodex_made

		def retrodex_count
			@retrodex_count ||= 0
		end

		%i[blt stretch_blt fill_rect gradient_fill_rect clear clear_rect set_pixel hue_change
		   draw_text blur radial_blur raw_data= replace_raw mask play goto_and_play goto_and_stop
		   add_frame remove_frame next_frame previous_frame hires=].each do |m|
			next unless Bitmap.method_defined?(m)
			define_method(m) do |*a, **k, &b|
				@retrodex_count = retrodex_count + 1
				k.empty? ? super(*a, &b) : super(*a, **k, &b)
			end
		end
	end

	REDRAW = /^([ \t]*)(@tempBmp|@actualBitmap)\.clear[ \t]*(\r?\n)((?:[ \t]*(?:#[^\n]*|x, y, w, h = self\.box[ \t]*\r?)\n)*)([ \t]*)\2\.(blt|stretch_blt)\(([^\n]*)\)[ \t]*(?=\r?$)/
	COPY = /(?<![\w@])(@sprite|@shadow|self)\.bitmap[ \t]*=[ \t]*(@bitmap|@substitute|@animatedBitmap)\.bitmap\.clone\b/

	class << self
		def fix(src)
			return nil if !src.is_a?(String) || src.include?('RetrodexBattlePictures')
			out = src.gsub(REDRAW) { "#{$3}#{$4}#{$5}RetrodexBattlePictures.redraw(#{$2}, :#{$6}, #{$7})" }
			out = out.gsub(COPY) { "#{$1}.bitmap = RetrodexBattlePictures.copy(#{$2}.bitmap, #{$1})" }
			out == src ? nil : out
		end

		# The bitmap emptied and drawn, unless that is what it already shows.
		def redraw(buffer, how, *args)
			from = args.find { |a| a.is_a?(Bitmap) }
			known = plain?(buffer) && plain?(from) && !from.equal?(buffer)
			if known
				count(buffer)
				count(from)
				note = [how] + args.map { |a| a.equal?(from) ? nil : a.is_a?(Rect) ? [a.x, a.y, a.width, a.height] : a }
				made = made(buffer)
				return if made && made.from.equal?(from) && made.how == note
			end
			buffer.clear
			buffer.__send__(how, *args)
			buffer.retrodex_made = Made.new(from, from.retrodex_count, note, buffer.retrodex_count) if known
		end

		# The sprite's own copy of what the bitmap shows now.
		def copy(buffer, sprite)
			return buffer.clone unless plain?(buffer) && sprite
			count(buffer)
			made = made(buffer) || Made.new(buffer, buffer.retrodex_count, nil, 0)
			set = sprite.instance_variable_get(:@retrodex_pictures)
			set = sprite.instance_variable_set(:@retrodex_pictures, Set.new(buffer, [], false)) unless set && set.buffer.equal?(buffer)
			set.list.reject! { |k| !good?(k) }
			kept = set.list.find { |k| k.from.equal?(made.from) && k.how == made.how }
			unless kept
				copy = buffer.clone
				count(copy)
				kept = Kept.new(made.from, made.from_count, made.how, copy, copy.retrodex_count)
				# The copies dropped are left to Ruby, as the game does: something else may show them.
				set.list.pop if set.full
				set.full = (set.list.size + 1) * buffer.width * buffer.height > ROOM
				set.list.push(kept)
			end
			# The engine does nothing when given the bitmap it has; a new one shows all of itself.
			sprite.src_rect.set(0, 0, kept.copy.width, kept.copy.height) if sprite.bitmap.equal?(kept.copy)
			kept.copy
		end

		private

		def plain?(bitmap)
			bitmap.is_a?(Bitmap) && !bitmap.disposed? && !(bitmap.respond_to?(:animated?) && bitmap.animated?) &&
				!(bitmap.respond_to?(:hires) && bitmap.hires)
		end

		def count(bitmap)
			bitmap.extend(Counted) unless bitmap.is_a?(Counted)
		end

		# How the bitmap was drawn, if nothing touched it or its source since.
		def made(buffer)
			made = buffer.retrodex_made
			made if made && made.count == buffer.retrodex_count && !made.from.disposed? && made.from_count == made.from.retrodex_count
		end

		def good?(kept)
			!kept.copy.disposed? && kept.count == kept.copy.retrodex_count &&
				!kept.from.disposed? && kept.from_count == kept.from.retrodex_count
		end
	end
end
# <<< retrodex-battle-pictures

# >>> retrodex-outline (tested by modules/retrodex-engine/test/retrodex_outline_test.rb)
# Pokemon Xenoverse draws a white outline around the Pokemon chosen in the party
# and in the boxes: five copies, then every point of the picture asked to the
# engine, 8100 of them for 90x90, once for each step of its animation. Here the
# points are read together, changed and given back together: the same picture.
module RetrodexOutline
	SCAN = /^([ \t]*)for y in 0\.\.\.bmp\.height[ \t]*\r?\n[ \t]*for x in 0\.\.\.bmp\.width[ \t]*\r?\n[ \t]*pixel[ \t]*=[ \t]*self\.bitmap\.get_pixel\(x,[ \t]*y\)[ \t]*\r?\n[ \t]*if pixel\.alpha[ \t]*>[ \t]*0 && pixel\.alpha[ \t]*<[ \t]*255[ \t]*\r?\n[ \t]*self\.bitmap\.set_pixel\(x,[ \t]*y,[ \t]*c1\)[ \t]*\r?\n[ \t]*end[ \t]*\r?\n[ \t]*end[ \t]*\r?\n[ \t]*end[ \t]*(?=\r?$)/

	class << self
		def fix(src)
			return nil if !src.is_a?(String) || src.include?('RetrodexOutline')
			out = src.gsub(SCAN) { "#{$1}RetrodexOutline.solid(self.bitmap, c1)" }
			out == src ? nil : out
		end

		# Every point neither empty nor full takes the color.
		def solid(bitmap, color)
			return one_by_one(bitmap, color) unless whole?(bitmap)
			point = [color.red, color.green, color.blue, color.alpha].map { |v| v.to_i.clamp(0, 255) }.pack('C4').unpack1('V')
			changed = false
			points = bitmap.raw_data.unpack('V*')
			points.map! do |v|
				alpha = v >> 24
				next v if alpha == 0 || alpha == 255
				changed = true
				point
			end
			bitmap.raw_data = points.pack('V*') if changed
		end

		private

		def whole?(bitmap)
			bitmap.respond_to?(:raw_data) && bitmap.respond_to?(:raw_data=) &&
				!(bitmap.respond_to?(:animated?) && bitmap.animated?) && !(bitmap.respond_to?(:hires) && bitmap.hires)
		end

		def one_by_one(bitmap, color)
			bitmap.height.times do |y|
				bitmap.width.times do |x|
					alpha = bitmap.get_pixel(x, y).alpha
					bitmap.set_pixel(x, y, color) if alpha > 0 && alpha < 255
				end
			end
		end
	end
end
# <<< retrodex-outline

# >>> retrodex-saved-language (tested by modules/retrodex-engine/test/retrodex_saved_language_test.rb)
# Essentials keeps the chosen language as a number, its place in the game's
# LANGUAGES. A translation adds its own at the end: with the original game put
# back in the same folder (or a translation with fewer languages), that place is
# empty and the game closes before its title, every time ("undefined method []
# for nil" in pbSetUpSystem, Uranium). The game's first language is used then;
# the saved number stays, so the translation put back is found again.
module RetrodexSavedLanguage
	USE = /((?:\b\w+::)*\bLANGUAGES)\[\s*([$@]?\w+(?:\.\w+|\[:\w+\])*\.language)\s*\](?!\s*=[^=~>])/
	# GS Vitro's saves: the number is put in a variable first.
	LOAD = /^([^#\n]*\b(?:pbLoadMessages|load_message_files)\b[^\n]*?)((?:\b\w+::)*\bLANGUAGES)\[\s*([a-z_]\w*)\s*\](?=\[1\])/

	def self.fix(src)
		return nil unless src.is_a?(String) && src.include?('LANGUAGES[')
		out = src.gsub(USE) { "RetrodexSavedLanguage.entry(#{$1}, #{$2})" }
		out = out.gsub(LOAD) { "#{$1}RetrodexSavedLanguage.entry(#{$2}, #{$3})" }
		out == src ? nil : out
	end

	def self.entry(list, number)
		found = list[number]
		return found unless found.nil?
		unless @told
			@told = true
			System.puts("[Retrodex] language #{number} is not in this game (it has #{list.length}): the first one is used") rescue nil
		end
		list[0]
	end
end
# <<< retrodex-saved-language

# >>> retrodex-read-pictures (tested by modules/retrodex-engine/test/retrodex_read_pictures_test.rb)
# A picture whose points were read (get_pixel) keeps a copy of itself in the
# engine, and when it goes the engine frees the copy and forgets the picture's
# texture: it stays in the graphics memory until the game closes. Elite Battle
# reads its background and the buttons of its two menus: 3 MB more at every
# battle, 300 after a hundred. A change of the picture makes the engine throw the
# copy away: its first point painted with its own colour, just before the picture
# is disposed, or when nobody has read it for a second or two (many are never
# disposed: Ruby collects them).
module RetrodexReadPictures
	FILL = Bitmap.instance_method(:fill_rect) unless const_defined?(:FILL, false)
	POINT = Bitmap.instance_method(:get_pixel) unless const_defined?(:POINT, false)
	EVERY = 60 # frames

	class << self
		def read
			@read ||= []
		end

		def let_go(bitmap)
			FILL.bind_call(bitmap, 0, 0, 1, 1, POINT.bind_call(bitmap, 0, 0)) unless bitmap.disposed?
		rescue StandardError
			# Moving pictures and those too large for the graphics have no texture to forget.
		end

		def frame
			@frames = @frames.to_i + 1
			return if @frames < EVERY
			@frames = 0
			read.select! { |bitmap| still_read?(bitmap) } unless read.empty?
		end

		def done_with(bitmap)
			bitmap.retrodex_read = nil
			let_go(bitmap)
		end

		# Read since the last look? If not, its copy goes.
		def still_read?(bitmap)
			return false unless bitmap.retrodex_read
			return done_with(bitmap) && false unless bitmap.retrodex_read == :now
			bitmap.retrodex_read = :before
			true
		end
	end

	# Aliases, not prepended modules: games wrap these methods the same way, and
	# would come back here for ever. Once only, also when the game restarts.
	def self.run
		Bitmap.class_eval do
			attr_accessor :retrodex_read
			unless method_defined?(:retrodex_read_pixel)
				alias_method :retrodex_read_pixel, :get_pixel
				def get_pixel(x, y)
					RetrodexReadPictures.read << self unless @retrodex_read
					@retrodex_read = :now
					retrodex_read_pixel(x, y)
				end

				alias_method :retrodex_read_dispose, :dispose
				def dispose
					RetrodexReadPictures.done_with(self) if @retrodex_read
					retrodex_read_dispose
				end
			end
		end
		class << Graphics
			unless method_defined?(:retrodex_read_update)
				alias_method :retrodex_read_update, :update
				def update(*args)
					RetrodexReadPictures.frame
					retrodex_read_update(*args)
				end
			end
		end
	end
end
RetrodexReadPictures.run
# <<< retrodex-read-pictures

# >>> retrodex-adreno-710 (tested by modules/retrodex-engine/test/retrodex_adreno_710_test.rb)
# On the one phone known with this graphics chip (reports 309 and 311: OPPO
# CPH2801, driver V@0800.64) a picture that is emptied keeps what was on it, and
# a copy from picture to picture does not arrive: the pages of a Pokemon's data
# are drawn over each other, each text on a patch of old colours. What is drawn
# does arrive. So there, and only there, pictures are emptied and filled by
# drawing (gradient_fill_rect: one quad) and the engine copies by drawing too,
# as it always does on Windows ("enableBlitting": false in the mkxp.json of the
# game's save folder, read at the next start; until then a smooth_scaling that
# the chip's own copy does not know). The log says what a small trial finds.
module RetrodexAdreno710
	CHIP = /\AAdreno \(TM\) 710\b/
	GL_RENDERER = 0x1F01
	BICUBIC = 2
	OPTION = '"enableBlitting"'
	OLD = {}

	def self.chip
		return '' unless System.respond_to?(:is_android?) && System.is_android?
		# The engine's own way: the Win32API above takes the library's name for a
		# constant of ours, and "libGLESv2.so" cannot be one (NameError).
		gl = MiniFFI.allocate
		gl.send(:mkxp_native_initialize, 'libGLESv2.so', 'glGetString', ['i'], 'p')
		gl.send(:mkxp_native_call, GL_RENDERER).to_s
	rescue StandardError, LoadError => e
		System.puts("[Retrodex] graphics chip not known: #{e.class}: #{e.message}") rescue nil
		''
	end

	# True when the engine started with the option already there.
	def self.keep_option(dir)
		return false if dir.to_s.empty?
		file = File.join(dir, 'mkxp.json')
		text = File.exist?(file) ? File.binread(file) : ''
		return true if text.include?(OPTION)
		if text.strip.empty?
			text = "{#{OPTION}: false}"
		else
			return false unless text =~ /\A\s*\{/
			rest = $'
			text = "{#{OPTION}: false#{rest =~ /\A\s*\}/ ? '' : ','}#{rest}"
		end
		File.binwrite(file, text)
		false
	rescue SystemCallError, IOError => e
		System.puts("[Retrodex] Adreno 710: option not kept: #{e.message}") rescue nil
		false
	end

	def self.fill(bitmap, x, y, w, h, color)
		x, w = x + w, -w if w < 0
		y, h = y + h, -h if h < 0
		OLD[:gradient].bind_call(bitmap, x, y, w, h, color, color)
	end

	def self.nothing
		@nothing ||= Color.new(0, 0, 0, 0)
	end

	def self.wrap(klass)
		return if klass.method_defined?(:retrodex_adreno_clear)
		OLD[:gradient] = klass.instance_method(:gradient_fill_rect)
		klass.class_eval do
			alias_method :retrodex_adreno_initialize, :initialize
			private :retrodex_adreno_initialize
			def initialize(*args)
				retrodex_adreno_initialize(*args)
				# The engine gives out textures used before, emptied.
				RetrodexAdreno710.fill(self, 0, 0, width, height, RetrodexAdreno710.nothing) if args.length == 2 && args.all? { |a| a.is_a?(Numeric) }
			end

			alias_method :retrodex_adreno_clear, :clear
			def clear
				RetrodexAdreno710.fill(self, 0, 0, width, height, RetrodexAdreno710.nothing)
				self
			end

			alias_method :retrodex_adreno_clear_rect, :clear_rect
			def clear_rect(*args)
				x, y, w, h = args.length == 1 ? [args[0].x, args[0].y, args[0].width, args[0].height] : args
				return retrodex_adreno_clear_rect(*args) unless h
				RetrodexAdreno710.fill(self, x, y, w, h, RetrodexAdreno710.nothing)
				self
			end

			alias_method :retrodex_adreno_fill_rect, :fill_rect
			def fill_rect(*args)
				x, y, w, h, color = args.length == 2 ? [args[0].x, args[0].y, args[0].width, args[0].height, args[1]] : args
				return retrodex_adreno_fill_rect(*args) unless color
				RetrodexAdreno710.fill(self, x, y, w, h, color)
				self
			end
		end
	end

	# The chip's own way and ours, on pictures of 8x8 that have been on the screen
	# as the game's have: nearly transparent, for a few frames.
	module Trial
		SIDE = 8

		class << self
			def start(before, after)
				@before = before
				@after = after
				@frames = 0
			end

			def frame
				return unless @frames
				@frames += 1
				show if @frames == 120
				finish if @frames == 124
			rescue StandardError => e
				@frames = nil
				put_away
				System.puts("[Retrodex] Adreno 710 trial: #{e.class}: #{e.message}") rescue nil
			end

			def show
				@things = Array.new(4) do |i|
					b = Bitmap.new(SIDE, SIDE)
					RetrodexAdreno710.fill(b, 0, 0, SIDE, SIDE, Color.new(200, 40, 40, 255))
					s = Sprite.new
					s.bitmap = b
					s.x = i * SIDE
					s.z = 999_999
					s.opacity = 1
					s
				end
			end

			def finish
				@frames = nil
				pictures = @things.map(&:bitmap)
				pictures[0].retrodex_adreno_clear
				pictures[1].clear
				own = empty?(pictures[0])
				ours = empty?(pictures[1])
				now = Graphics.smooth_scaling
				Graphics.smooth_scaling = @before
				copied = copied?(pictures[2])
				Graphics.smooth_scaling = @after
				drawn = copied?(pictures[3])
				Graphics.smooth_scaling = now
				word = ->(ok) { ok ? 'works' : 'FAILS' }
				System.puts("[Retrodex] Adreno 710 trial: emptied by the chip #{word[own]}, by drawing #{word[ours]}; " \
				            "copied as before #{word[copied]}, now #{word[drawn]}")
			ensure
				put_away
			end

			def empty?(bitmap)
				bitmap.get_pixel(4, 4).alpha.to_i == 0
			end

			# Nothing drawn over red leaves red, if the red under it was copied first.
			def copied?(bitmap)
				clear = Bitmap.new(SIDE, SIDE)
				bitmap.blt(0, 0, clear, Rect.new(0, 0, SIDE, SIDE), 128)
				c = bitmap.get_pixel(4, 4)
				(c.red - 200).abs < 4 && (c.green - 40).abs < 4 && c.alpha > 250
			ensure
				clear.dispose if clear
			end

			def put_away
				(@things || []).each do |s|
					s.bitmap.dispose if s.bitmap && !s.bitmap.disposed?
					s.dispose unless s.disposed?
				end
				@things = nil
			rescue StandardError
				@things = nil
			end
		end
	end

	def self.run(name = chip)
		return unless name =~ CHIP
		started = keep_option(ENV['RETRODEX_SAVE_DIR'])
		before = Graphics.smooth_scaling
		Graphics.smooth_scaling = BICUBIC unless started
		wrap(Bitmap)
		# The small clears of retrodex-read-pictures are the chip's own: not here.
		RetrodexReadPictures.define_singleton_method(:let_go) { |_bitmap| nil }
		Trial.start(before, Graphics.smooth_scaling)
		class << Graphics
			unless method_defined?(:retrodex_adreno_update)
				alias_method :retrodex_adreno_update, :update
				def update(*args)
					RetrodexAdreno710::Trial.frame
					retrodex_adreno_update(*args)
				end
			end
		end
		System.puts("[Retrodex] #{name}: pictures emptied and copied by drawing (option #{started ? 'on' : 'from the next start'})")
	rescue StandardError => e
		System.puts("[Retrodex] Adreno 710: #{e.class}: #{e.message}") rescue nil
	end
end
RetrodexAdreno710.run if defined?(Bitmap) && defined?(MiniFFI)
# <<< retrodex-adreno-710

# >>> retrodex-circle (tested by modules/retrodex-engine/test/retrodex_circle_test.rb)
# Luka S.J.'s utilities and Elite Battle draw a filled circle one point at a
# time: each point is a texture upload of its own on the phone. Sevii's Mega
# Evolution circle (222x222) is 38,668 of them before its animation starts,
# seconds of a still picture on a slow phone (report 217). Elite Battle uses the
# same for balls' shadows and move animations (Uranium, Xenoverse). Here the
# points are put in the picture's memory and given to the engine together, with
# the same rule for which points are drawn: the same picture.
module RetrodexCircle
	DEF = /^([ \t]*)def drawCircle\(color=Color\.new\(255,255,255\),r=\(self\.width\/2\),tx=\(self\.width\/2\),ty=\(self\.height\/2\),hollow=false\)[ \t]*\r?$.*?^\1end\b/m
	# The method without spaces and remarks: Luka's (a point is skipped where the
	# circle does not reach that column) and Elite Battle's (cleared first).
	KNOWN = { 0x49c69450 => :luka, 0xe5b84ee7 => :clear }

	class << self
		def fix(src)
			return nil if !src.is_a?(String) || !src.include?('def drawCircle(') || src.include?('RetrodexCircle')
			require 'zlib' unless defined?(Zlib)
			out = src.gsub(DEF) do |code|
				kind = KNOWN[Zlib.crc32(code.b.gsub(/#[^\n]*/n, '').gsub(/\s+/n, ''))]
				next code unless kind
				lines = code.split("\n", -1)
				# As many lines as before: line numbers in errors stay the game's.
				([lines[0], "#{$1}  RetrodexCircle.draw(self, color, r, tx, ty, hollow, :#{kind})"] +
					[''] * (lines.size - 3) + ["#{$1}end"]).join("\n")
			end
			out == src ? nil : out
		end

		def draw(bitmap, color, r, tx, ty, hollow, kind)
			w, h = bitmap.width, bitmap.height
			return one_by_one(bitmap, color, r, tx, ty, hollow, kind) unless [r, tx, ty, w, h].all? { |v| v.is_a?(Integer) } && whole?(bitmap)
			# Elite Battle's takes the root of a negative number where the circle
			# misses a column, an error: the game's own lines give it.
			return one_by_one(bitmap, color, r, tx, ty, hollow, kind) if kind == :clear && (0...w).any? { |x| r**2 - (x - tx)**2 < 0 }
			point = [color.red, color.green, color.blue, color.alpha].map { |v| v.to_f.clamp(0, 255).to_i }.pack('C4')
			# Cleared first: nothing to read.
			raw = kind == :clear ? ("\0" * (w * h * 4)).b : bitmap.raw_data.b
			w.times do |x|
				f = r**2 - (x - tx)**2
				next if f < 0
				y1 = -Math.sqrt(f).to_i + ty
				y2 = Math.sqrt(f).to_i + ty
				# A point past the edge changes nothing in the engine either.
				(hollow ? [y1, y2] : (y1..y2)).each { |y| raw[(y * w + x) * 4, 4] = point if y >= 0 && y < h }
			end
			bitmap.raw_data = raw
			0...w
		end

		private

		def whole?(bitmap)
			bitmap.respond_to?(:raw_data) && bitmap.respond_to?(:raw_data=) && !(bitmap.respond_to?(:mega?) && bitmap.mega?) &&
				!(bitmap.respond_to?(:animated?) && bitmap.animated?) && !(bitmap.respond_to?(:hires) && bitmap.hires)
		end

		# The game's own way, point by point.
		def one_by_one(bitmap, color, r, tx, ty, hollow, kind)
			bitmap.clear if kind == :clear
			for x in 0...bitmap.width
				f = (r**2 - (x - tx)**2)
				next if f < 0 && kind == :luka
				y1 = -Math.sqrt(f).to_i + ty
				y2 = Math.sqrt(f).to_i + ty
				if hollow
					bitmap.set_pixel(x, y1, color)
					bitmap.set_pixel(x, y2, color)
				else
					for y in y1..y2
						bitmap.set_pixel(x, y, color)
					end
				end
			end
			0...bitmap.width
		end
	end
end
# <<< retrodex-circle

# >>> retrodex-badge (tested by modules/retrodex-engine/test/retrodex_badge_test.rb)
# "Fancy Badges" by Luka S.J. (Xenoverse, Opalo, Pokemon Z, Gadir and others)
# turns a badge around when the player gets it. For each frame it asks the
# engine for some 670 copies one point wide: a frame every half a second on an
# iPhone. Here the two pictures of a frame are put together in memory, with the
# engine's own rules for stretching, cutting and mixing, and given to it whole.
module RetrodexBadge
	FRAME = /^[ \t]*badge_f\.bitmap\.clear[ \t]*\r?\n.*?(?=^[ \t]*zoom_x -= 0\.050\*k\*speed)/m
	CLEARS = /\A(?:[ \t]*(?:badge_f\.bitmap|badge_s\.bitmap|temp|side_temp)\.clear[ \t]*\r?\n){4}/
	SETUP = /\A[ \t]*points = [^\n]*\n[ \t]*ratio1 = [^\n]*\n[ \t]*ratio2 = [^\n]*\n/
	# The lines of a frame without spaces and remarks: only this very code.
	KNOWN = 0xa990f579

	class << self
		def fix(src)
			return nil if !src.is_a?(String) || !src.include?('badge_s.bitmap.stretch_blt') || src.include?('RetrodexBadge')
			require 'zlib' unless defined?(Zlib)
			out = src.gsub(FRAME) do |code|
				next code unless Zlib.crc32(code.b.gsub(/#[^\n]*/n, '').gsub(/\s+/n, '')) == KNOWN
				clears = code[CLEARS]
				rest = code[clears.size..-1]
				setup = rest[SETUP]
				"#{setup}    unless RetrodexBadge.draw([front, back, side], width_side, badge_f.bitmap, badge_s.bitmap, points, ratio1, ratio2, zoom_x, isBack, reverse, offset)\n" \
					"#{clears}#{rest[setup.size..-1]}    end\n"
			end
			out == src ? nil : out
		end

		# The front (or back) and the edge of the badge, at this point of its turn.
		# false: not drawn, the game does it. An error never stops the scene: from
		# then on the game draws all of it.
		def draw(panels, side, face, edge, points, tall, tall2, zoom, is_back, reverse, offset)
			return false if @failed
			return false unless [*panels, face, edge].all? { |b| whole?(b) }
			read(panels) unless @panels && @panels.zip(panels).all? { |a, b| a.equal?(b) }
			full = face.height
			@side = side
			return false unless face.width == @w && edge.width == @w && edge.height == full && offset >= 0 && @h + offset.to_i <= full
			face.raw_data = face_points(@rows[is_back ? 1 : 0], full, tall, zoom, reverse, offset.to_i)
			edge.raw_data = edge_points(full, points, tall, tall2, zoom, reverse, offset)
			true
		rescue StandardError => e
			@failed = true
			System.puts("[Retrodex] badge left to the game: #{e.class}: #{e.message}") rescue nil
			false
		end

		private

		def whole?(bitmap)
			bitmap.respond_to?(:raw_data) && bitmap.respond_to?(:raw_data=) && !(bitmap.respond_to?(:mega?) && bitmap.mega?) &&
				!(bitmap.respond_to?(:animated?) && bitmap.animated?) && !(bitmap.respond_to?(:hires) && bitmap.hires)
		end

		def read(panels)
			@w, @h = panels[0].width, panels[0].height
			@rows = panels.map { |b| b.raw_data.unpack('V*').each_slice(b.width).to_a }
			@blank = ("\0" * (@w * 4)).b
			@strips = {}
			@spans = {}
			@panels = panels
		end

		def single(value)
			[value].pack('e').unpack1('e')
		end

		# Where a stretched copy lands once the engine has cut what falls outside:
		# [first point, the source's point for each of them]. nil: nowhere.
		# A negative length is a copy seen in a mirror (the badge edge-on).
		def span(from, to, size, room)
			if to < 0
				start, map = span(from + to, -to, size, room)
				return map && [start, map.map { |i| size - 1 - i }]
			end
			key = [from, to, size, room]
			return @spans[key] if @spans.key?(key)
			@spans[key] = begin
				first, count, start, length = 0, size, from, to
				gone = to == 0
				if !gone && !(from >= 0 && from + to < room)
					if from >= room || from + to < 0
						gone = true
					else
						s, s_len, d, d_len = from, to, 0.0, size.to_f
						over = from + to - room
						if over > 0
							cut = single(single(over / s_len.to_f) * d_len)
							s_len -= over
							d_len = single(d_len - cut)
						end
						if s < 0
							cut = single(single(s / s_len.to_f) * d_len)
							s_len += s
							s = 0
							d = single(d - cut)
							d_len = single(d_len + cut)
						end
						start, length, first, count = s, s_len, d.round, d_len.round
						gone = length == 0 || count == 0
					end
				end
				gone ? nil : [start, Array.new(length) { |i| first + (2 * i + 1) * count / (2 * length) }]
			end
		end

		# Columns next to each other that are stretched alike, stretched together.
		def columns(rows, full, first, last)
			runs = []
			(first...last).each do |x|
				at = yield(x)
				runs.last && runs.last[2] == at ? runs.last[1] += 1 : runs << [x, 1, at]
			end
			lines = Array.new(full) { @blank[0, first * 4] }
			runs.each do |x, n, (y, height)|
				start, map = span(y, height, rows.size, full)
				none = @blank[0, n * 4]
				lines.each_with_index do |line, i|
					source = map && i >= start && map[i - start]
					row = source && rows[source]
					line << (row ? row.byteslice(x * 4, n * 4) : none)
				end
			end
			tail = @blank[0, (@w - last) * 4]
			lines.each { |line| line << tail }
			lines.join
		end

		def face_points(panel, full, tall, zoom, reverse, offset)
			w = @w * zoom
			x = (@w - w) * 0.5 - (reverse ? @side * (1.0 - zoom) : 0).floor
			start, map = span((reverse ? x.ceil : x.floor).to_i, w.to_i, @w, @w)
			return @blank * full unless map
			left = @blank[0, start * 4]
			right = @blank[0, (@w - start - map.size) * 4]
			rows = Array.new(full)
			panel.each_with_index { |row, y| rows[y + offset] = left + row.values_at(*map).pack('V*') + right }
			columns(rows, full, start, start + map.size) do |c|
				h = full * tall[c]
				[((full - h) * 0.5).floor, h.to_i]
			end
		end

		def edge_points(full, points, tall, tall2, zoom, reverse, offset)
			rows = Array.new(@h)
			x = ((@w - @w * zoom) * 0.5).floor
			width = (@side * (1.0 - zoom)).ceil
			first, last = @w, 0
			y2 = -1
			@h.times do |y|
				next unless (ends = points[y])
				y2 += 1
				done = []
				ends.each do |at|
					o = reverse ? (at * zoom).floor : (at * zoom).ceil
					start, map = span(x + o - width + (reverse ? 0 : 2), width, @side, @w)
					next unless map
					finish = start + map.size
					strip = (@strips[[map, y2]] ||= @rows[2][y2].values_at(*map).pack('V*'))
					row = (rows[y] ||= @blank.dup)
					strip = mixed(strip, row.byteslice(start * 4, strip.bytesize)) if done.any? { |a, b| a < finish && start < b }
					row[start * 4, strip.bytesize] = strip
					done << [start, finish]
					first = start if start < first
					last = finish if finish > last
				end
			end
			return @blank * full if first >= last
			columns(rows, full, first, last) do |c|
				at = (((reverse ? @w - 1 - c : c) / @w.to_f) * @side).floor
				h = (@h * tall[c] * tall2[at]).ceil
				[(((@h - h) * 0.5).floor + offset).to_i, h]
			end
		end

		# A copy over points already drawn, as the engine's shader mixes them.
		def mixed(over, under)
			over.unpack('V*').zip(under.unpack('V*')).map do |s, d|
				a, b = s >> 24, d >> 24
				next s if a == 255 || b == 0
				next d if a == 0
				rest = b * (255 - a) / 255.0
				sum = a + rest
				[0, 8, 16].inject(sum.round << 24) { |v, k| v | ((((s >> k & 255) * a + (d >> k & 255) * rest) / sum).round << k) }
			end.pack('V*')
		end
	end
end
# <<< retrodex-badge

# >>> retrodex-essentials-fixes (tested by modules/retrodex-engine/test/retrodex_games_test.rb)
# >>> retrodex-steady-waiter (tested by modules/retrodex-engine/test/retrodex_steady_waiter_test.rb)
# Elite Battle: DX (Re:Union and others) paces its battle animations by the
# clock, and draws only when it is ahead of it. A phone that needs more than
# 25 ms for a step never gets ahead: the animation went on, with the picture
# standing still for seconds. Now lost time is not run after, and a late step
# shows its picture too.
module RetrodexSteadyWaiter
	LATE = 0.1 # seconds behind the clock that are still caught up
	OLD = 0.05 # a picture older than this is drawn again, late or not

	def self.fix(src)
		return nil unless src.is_a?(String) && src.include?('class EbdxWaiter') && src.include?('@timer_end')
		return nil if src.include?('RetrodexSteadyWaiter')
		out = src.sub(/^([ \t]*class EbdxWaiter)([ \t]*(?:#[^\n]*)?\r?\n)/) { "#{$1}; prepend RetrodexSteadyWaiter#{$2}" }
		out == src ? nil : out
	end

	def wait(frames = 1, accept_input = true, intro_anim = true)
		retrodex_steady(frames) do
			Graphics.update
			Input.update if accept_input
			pbUpdateSceneMap if intro_anim
		end
		super
		retrodex_drawn?
	end

	def graphics_update(frames = 1)
		retrodex_steady(frames) { Graphics.update }
		super
		retrodex_drawn?
	end

	# Before the game's own wait, which adds the step's time to @timer_end and
	# draws until then.
	def retrodex_steady(frames)
		return unless @timer_end.is_a?(Numeric) && @each_duration.is_a?(Numeric)
		retrodex_drawn?
		step = frames * @each_duration
		late = System.uptime - (@timer_end + step)
		return if late < 0
		@timer_end += late if late > LATE
		yield if System.uptime - @retrodex_drawn_at > OLD
	end

	# Remembers when the last picture was drawn, by whoever asked for it.
	def retrodex_drawn?
		return if @retrodex_count == Graphics.frame_count
		@retrodex_count = Graphics.frame_count
		@retrodex_drawn_at = System.uptime
	end
end
# <<< retrodex-steady-waiter

# The leaning shadows of the battles made with the Elite Battle scripts
# (Xenoverse, Opalo and others): on every picture the game copied both Pokemon
# twice and drew each shadow again one row of pixels at a time, hundreds of
# copies even when nothing had changed. An iPhone's graphics pay for each one:
# Xenoverse's battles showed 5 or 6 pictures a second there. The shadow is the
# same, but made only when the Pokemon's picture or the angle changes, and the
# rows that move by the same number of pixels are copied together.
module RetrodexLeanShadow
	SKEW_ROWS = /for i in 0\.\.\.rect\.height\s+y\s*=\s*rect\.height-i\s+x\s*=\s*(\(angle\s*==\s*90\)\s*\?\s*0\s*:\s*)?i\/Math\.tan\(angle\)\s+self\.bitmap\.blt\(x\+rect\.x,\s*y\+rect\.y,\s*bitmap,\s*Rect\.new\(0,\s*y,\s*rect\.width,\s*1\)\)\s+end\b/
	UPDATE = /^[ \t]*def update\(angle\s*=\s*\d+\)/
	COPIES = /@sprite\.bitmap\s*=\s*(@bitmap|@substitute)\.bitmap\.clone\s+@shadow\.bitmap\s*=\s*\1\.bitmap\.clone\b/
	SKEW = /@shadow\.skew\(angle\)/
	# Elite Battle: DX (Re:Union): the grass and trees of a battle's background
	# sway in the wind, each made again a row at a time on every picture while
	# the wind turns. An iPad stood still for most of a second at each.
	SWAY = /self\.bitmap\s*=\s*Bitmap\.new\(width,\s*bmp\.height\)\s+for i in 0\.\.\.bmp\.height\s+y\s*=\s*bmp\.height\s*-\s*i\s+x\s*=\s*\(angle\s*==\s*90\)\s*\?\s*0\s*:\s*i\/Math\.tan\(piangle\)\s+self\.bitmap\.blt\(x,\s*y,\s*bmp,\s*Rect\.new\(0,\s*y,\s*bmp\.width,\s*1\)\)\s+end\b/
	# Pictures of one sprite kept, one for each angle the wind gave it.
	SWAYS = 24
	# Made again at least this often, whatever a move's animation did to it.
	KEEP = 12

	class << self
		# For the speed test: as the game did it.
		attr_accessor :off

		def fix(src)
			return nil if !src.is_a?(String) || src.include?('RetrodexLeanShadow')
			# Sevii Islands and Africanvs: "x = (angle == 90) ? 0 : ...".
			out = src.sub(SKEW_ROWS) do
				($1 ? 'RetrodexLeanShadow.rows(self.bitmap,bitmap,(angle == 90) ? nil : Math.tan(angle))' : 'RetrodexLeanShadow.draw(self.bitmap,bitmap,angle)') + "\n" * $&.count("\n")
			end
			out = out.sub(SWAY) do
				'self.bitmap = RetrodexLeanShadow.swayed(self, bmp, angle) { retrodex_b = Bitmap.new(width, bmp.height); ' \
				'RetrodexLeanShadow.rows(retrodex_b, bmp, (angle == 90) ? nil : Math.tan(piangle)); retrodex_b }' + "\n" * $&.count("\n")
			end
			if (i = out =~ UPDATE)
				j = out.index(/^[ \t]*def[ \t]/, i + $&.length) || out.length
				body = out[i...j]
				if body.scan(SKEW).length == 1 && body =~ COPIES
					body = body.gsub(COPIES) { "if (retrodex_new=RetrodexLeanShadow.new?(self,#{$1},angle)); #{$&}; end" }
					body = body.sub(SKEW) { "(#{$&} if retrodex_new)" }
					out = out[0...i] + body + out[j..-1]
				end
			end
			out == src ? nil : out
		end

		# Whether the pictures of this sprite have to be made again.
		def new?(sprite, source, angle)
			index = source.respond_to?(:currentIndex) ? source.currentIndex : nil
			now = [source.object_id, source.bitmap.object_id, index, angle.round]
			last, count = sprite.instance_variable_get(:@retrodex_shadow)
			fresh = off || index.nil? || now != last || count >= KEEP
			sprite.instance_variable_set(:@retrodex_shadow, [now, fresh ? 1 : count + 1])
			fresh
		end

		# Each row moves right by its height above the lowest one / tan(angle),
		# in whole pixels; as in the game, the top row is left out.
		def draw(to, from, angle)
			rows(to, from, Math.tan(angle))
		end

		# tan nil: straight up, no row moves.
		def rows(to, from, tan)
			w, h = from.width, from.height
			i = 1
			while i < h
				x = tan ? (i / tan).to_i : 0
				j = i
				j += 1 while !off && j + 1 < h && (tan ? ((j + 1) / tan).to_i : 0) == x
				to.blt(x, h - j, from, Rect.new(0, h - j, w, j - i + 1))
				i = j + 1
			end
		end

		# The picture this sprite had at this angle, while it is made from the
		# same stored one; or the one the block makes.
		def swayed(sprite, from, angle)
			stored = sprite.respond_to?(:storedBitmap) ? sprite.storedBitmap : nil
			return yield if off || !stored || !stored.equal?(from)
			kept = sprite.instance_variable_get(:@retrodex_sway)
			kept = sprite.instance_variable_set(:@retrodex_sway, [from, {}]) unless kept && kept[0].equal?(from)
			found = kept[1][angle]
			return found if found && !found.disposed?
			# Not disposed here: one of them is on the screen, and the game
			# leaves them to Ruby too.
			kept[1].clear if kept[1].size >= SWAYS
			kept[1][angle] = yield
		end
	end
end

# Bugs of Pokemon Essentials itself, in every game built on it, fixed in the
# game's scripts as loaded (files untouched).
# - Kernel.pbShowCommandsWithHelp(nil, ...) makes its own window with
#   pbCreateMessageWindow ($game_temp.message_window_showing = true) and closes
#   it with msgwin.dispose, which leaves the flag on: back on the map the
#   player cannot move or open the menu, only A works (GS Vitro after the room
#   PC's Items menu; Opalo has the same code). It now closes the window with
#   pbDisposeMessageWindow, as the rest of Messages does.
# And keys a phone does not have, in code every game shares (each game's own
# changes come first and are left alone):
# - typed names and texts (pbFreeText, pbEntry1) end only with Enter/Esc:
#   A confirms and B cancels too;
# - Voltorb Flip's notes open with Ctrl: X/START too;
# - the title screen's "delete save data" (Down + B + Ctrl): L instead of Ctrl.
module RetrodexEssentialsFixes
	COMMANDS_HELP = /^[ \t]*def[ \t]+(?:Kernel\.|self\.)?pbShowCommandsWithHelp\b/
	NEXT_DEF = /^[ \t]*def[ \t]/

	def self.fix_commands_with_help(src)
		return nil unless src.is_a?(String) && (i = src =~ COMMANDS_HELP)
		return nil unless src =~ /def[ \t]+(?:Kernel\.|self\.)?pbDisposeMessageWindow\b/
		start = src.index("\n", i) || src.length
		j = src.index(NEXT_DEF, start) || src.length
		body = src[i...j]
		return nil unless body.include?('msgwin.dispose')
		src[0...i] + body.sub('msgwin.dispose', 'Kernel.pbDisposeMessageWindow(msgwin)') + src[j..-1]
	end

	# pbEnterText: the Cable Club plugin. handle_input: Pokemon Z's Bag search (DP Scripting Utilities).
	TEXT_DEFS = /^[ \t]*def[ \t]+(?:Kernel\.|self\.)?(?:pbFreeText|pbEntry1|pbEnterText|handle_input)\b/
	# trigger?(Input::ESC / ENTER): This Gym of Mine's own Input module;
	# events.any?{...VK_ESCAPE}: GS Vitro's KeyboardText.
	# A key a game's own change already pairs with a phone button
	# ("|| RetrodexControls...") is left as it is.
	DONE = /(?![ \t]*\|\|[ \t]*Retrodex\w*\.)/
	ESC_KEY = /(?:Input\.(?:triggerex\?\((?::ESCAPE|0x1[bB]|27|Input::KEY_ESCAPE|ESCAPE)\)|trigger\?\(Input::ESC\))|events\.any\?\{\|e\| e\[0\]==KeyboardText::VK_ESCAPE\})#{DONE}/
	ENTER_KEY = /(?:Input\.(?:triggerex\?\((?::RETURN|0x0[dD]|13|Input::KEY_RETURN|RETURN)\)|trigger\?\(Input::ENTER\))|events\.any\?\{\|e\| e\[0\]==KeyboardText::VK_RETURN\})#{DONE}/

	# Text typed with the keyboard: A confirms, B cancels (keys a game's own
	# change already handles are left as they are).
	def self.fix_text_entry(src)
		return nil unless src.is_a?(String) && src =~ TEXT_DEFS
		out = +''
		rest = src
		changed = false
		while (i = rest =~ TEXT_DEFS)
			start = rest.index("\n", i) || rest.length
			j = rest.index(NEXT_DEF, start) || rest.length
			body = rest[i...j]
			fixed = body.gsub(ESC_KEY) { "(#{$&} || RetrodexControls.cancel_text?)" }
			fixed = fixed.gsub(ENTER_KEY) { "(#{$&} || RetrodexControls.confirm_text?)" }
			changed ||= fixed != body
			body = fixed
			out << rest[0...i] << body
			rest = rest[j..-1]
		end
		changed ? out << rest : nil
	end

	VOLTORB_NOTES = /Input\.(trigger|press)\?\(Input::CTRL\)/

	# Voltorb Flip: the notes (Ctrl) on X/START too, if the game uses it for
	# nothing else there.
	def self.fix_voltorb(src)
		return nil unless src.is_a?(String) && src.include?('class VoltorbFlip') && src =~ VOLTORB_NOTES
		return nil if src.include?('Input::A)')
		src.gsub(VOLTORB_NOTES) { "(#{$&} || Input.#{$1}?(Input::A))" }
	end

	DELETE_COMBO = /(Input\.press\?\(Input::(?:B|BACK)\)[ \t]*&&\s*)Input\.press\?\(Input::CTRL\)/

	# Title screen: Down + B + Ctrl asks to delete the save data; L for Ctrl.
	def self.fix_delete_combo(src)
		return nil unless src.is_a?(String) && src =~ DELETE_COMBO
		src.gsub(DELETE_COMBO) { "#{$1}(Input.press?(Input::CTRL) || Input.press?(Input::L))" }
	end

	def self.fix_fonts(src)
		RetrodexRuby18.fix_fonts(src)
	end

	# Damage formula "... * atk / defense": a defense of 0 (an empty battler
	# of a double battle the AI looks at, or a stat of 1-3 at -6 stages)
	# raised ZeroDivisionError in battle (Opalo report 66, PokeBattle_AI
	# pbRoughDamage; the same line in Pokemon Z, GS Vitro, Fire Ash, This
	# Gym of Mine and in the real damage of PokeBattle_Move): at least 1.
	ZERO_DEFENSE = /(\*[ \t]*atk[ \t]*\/[ \t]*)defense\b(?![ \t]*\]|\.)/

	def self.fix_zero_defense(src)
		return nil unless src.is_a?(String) && src.include?('defense') && src =~ ZERO_DEFENSE
		src.gsub(ZERO_DEFENSE) { "#{$1}[defense, 1].max" }
	end

	# The Lure Ball asks how the Pokemon was met. A battle that starts another way
	# (a Max Raid, an event) has no answer, and the throw ended in an error (Fire Ash
	# report 236; the same line in This Gym of Mine RankUp). It is not fishing
	# then: the later Essentials check it with these same words.
	LURE_BALL = /\bif (GameData::EncounterType\.get\((\$(?:PokemonTemp\.encounterType|game_temp\.encounter_type))\)\.type == :fishing)/

	def self.fix_lure_ball(src)
		return nil unless src.is_a?(String) && src =~ LURE_BALL
		src.gsub(LURE_BALL) { "if #{$2} && #{$1}" }
	end

	def self.fix_battle_shadow(src)
		RetrodexLeanShadow.fix(src)
	end

	def self.fix_autotile_strips(src); RetrodexAutotileStrips.fix(src); end
	def self.fix_bush(src); RetrodexBush.fix(src); end
	def self.fix_empty_tiles(src); RetrodexEmptyTiles.fix(src); end

	def self.fix_battle_pictures(src)
		RetrodexBattlePictures.fix(src)
	end

	def self.fix_outline(src)
		RetrodexOutline.fix(src)
	end

	def self.fix_saved_language(src)
		RetrodexSavedLanguage.fix(src)
	end

	def self.fix_circle(src)
		RetrodexCircle.fix(src)
	end

	def self.fix_comment_list(src)
		RetrodexQuietEvents.fix(src)
	end

	def self.fix_battle_waiter(src)
		RetrodexSteadyWaiter.fix(src)
	end

	def self.fix_badge(src)
		RetrodexBadge.fix(src)
	end

	def self.fix_map_ground(src)
		RetrodexMapLayer.fix(src)
	end

	def self.fix_darkness(src)
		RetrodexDarkness.fix(src)
	end

	# Rejuvenation 14: after the window of an error the game only draws the last
	# picture for ever, and just F12 gets out of it. OK brings back the title, as
	# the game itself does for a script that takes too long. An error that comes
	# back within a minute stays there: no window after window.
	def self.fix_after_error(src)
		return unless src.include?('def pbCriticalCode')
		out = src.sub(/(logError\(e, display: true\)\s*\n\s*)if e\.is_a\?\(Hangup\)(\s*\n\s*ret = 2\s*\n\s*raise Reset\.new)/) { "#{$1}if e.is_a?(Hangup) || RetrodexAfterError.title?#{$2}" }
		out unless out == src
	end

	def self.fix_file_char(src)
		RetrodexFileChar.fix(src)
	end

	def self.fix_old_names(src)
		RetrodexOldNames.fix(src)
	end

	FIXES = [
		[:fix_battle_waiter, 'battle animations drawn on slow phones too'],
		[:fix_autotile_strips, 'animated tiles drawn a strip at a time'],
		[:fix_bush, 'characters in tall grass drawn once'],
		[:fix_empty_tiles, 'empty tiles past the edge of the map left alone'],
		[:fix_battle_shadow, 'battle shadows drawn only when they change'],
		[:fix_map_ground, 'map ground ready to be drawn a row at a time'],
		[:fix_darkness, 'dark of the caves ready to be painted only when it changes'],
		[:fix_battle_pictures, 'battle pictures copied once for each step'],
		[:fix_outline, 'outline of the chosen Pokemon drawn in one go'],
		[:fix_circle, 'circles drawn in one go'],
		[:fix_comment_list, 'event comments read without copying the list'],
		[:fix_after_error, 'back to the title after an error'],
		[:fix_file_char, 'missing pictures known at once'],
		[:fix_old_names, 'the engine\'s own methods kept after F12'],
		[:fix_saved_language, 'a saved language the game does not have is left out'],
		[:fix_badge, 'badge turned around in one go'],
		[:fix_commands_with_help, 'command window closes its message state'],
		[:fix_zero_defense, 'damage with a defense of 0'],
		[:fix_lure_ball, 'Lure Ball in a battle met another way'],
		[:fix_text_entry, 'A confirms and B cancels typed text'],
		[:fix_voltorb, 'Voltorb Flip notes on X/START'],
		[:fix_delete_combo, 'delete save data with Down + B + L'],
		[:fix_fonts, 'game fonts come from its Fonts folder'],
	]

	# All the fixes on one script's code: the new code, or nil if unchanged.
	# Also used on scripts loaded from files (RetrodexSource.patched: Reborn,
	# Xenoverse's Data/Scripts/*.rb and its Scripts.xvd).
	def self.fix_script(src, name)
		out = nil
		FIXES.each do |fix, what|
			fixed = send(fix, out || src)
			next unless fixed
			out = fixed
			System.puts("[Retrodex] #{name}: #{what}") rescue nil
		end
		out
	rescue Exception => e
		System.puts("[Retrodex] Essentials fixes not applied to #{name}: #{e.class}: #{e.message}") rescue nil
		nil
	end

	# Plugins (Data/PluginScripts.rxdata), changed only where the code is
	# exactly this. Universe map (Re:Union's Story Line): zoom was Ctrl held
	# with Up/Down (reset: Ctrl + phone Y); R held too.
	PLUGINS = [
		['Universe map: hold R to zoom', [
			["      if Input.press?(Input::CTRL)\n        if Input.trigger?(Input::UP)\n          @sprites['principal'].zoom_x += 0.1\n",
			 "      if Input.press?(Input::CTRL) || Input.press?(Input::R)\n        if Input.trigger?(Input::UP)\n          @sprites['principal'].zoom_x += 0.1\n"],
		]],
		# Its legend (:FR holds the Italian): Shift is X/START, Enter A.
		['Universe map: phone keys in the legend', [
			["'Ctrl +/-: Zoom'", "RetrodexControls.keys_or('R +/-: Zoom', \"Ctrl +/-: Zoom\")"],
			["'Ctrl +/-: Zoom'", "RetrodexControls.keys_or('R +/-: Zoom', \"Ctrl +/-: Zoom\")"],
			["'Shift: Lista'", "RetrodexControls.keys_or('X: Lista', \"Shift: Lista\")"],
			["'Shift: List'", "RetrodexControls.keys_or('X: List', \"Shift: List\")"],
			["'Invio/Clic: Dettagli'", "RetrodexControls.keys_or('A: Dettagli', \"Invio/Clic: Dettagli\")"],
			["'Enter/Clic: Detail'", "RetrodexControls.keys_or('A: Detail', \"Enter/Clic: Detail\")"],
		]],
	]

	# The same fixes on the plugins (Data/PluginScripts.rxdata), after the
	# games' own changes to them (Unbreakable Ties: its title screen plugin,
	# BW_TextEntry).
	def self.fix_plugins(data)
		require 'zlib' unless defined?(Zlib)
		data.each do |plugin|
			next unless plugin.is_a?(Array) && plugin[2].is_a?(Array)
			plugin[2].each do |scr|
				next unless scr.is_a?(Array) && scr[1].is_a?(String)
				code = Zlib::Inflate.inflate(scr[1]).force_encoding(Encoding::UTF_8) rescue next
				out = fix_script(code, "#{plugin[0]}/#{scr[0]}")
				scr[1] = Zlib::Deflate.deflate(out) if out
			end
		end
		data
	end

	def self.run
		($RGSS_SCRIPTS || []).each do |s|
			next unless s.is_a?(Array) && s[3].is_a?(String)
			out = fix_script(s[3], s[1])
			s[3] = out if out
		end
		RetrodexSource.on_load_data(/PluginScripts\.rxdata\z/i) do |data|
			RetrodexSource.patch_plugins(data, PLUGINS)
			fix_plugins(data)
		end
	rescue Exception => e
		System.puts("[Retrodex] Essentials fixes not applied: #{e.class}: #{e.message}") rescue nil
	end
end

# Events written for old Essentials left in games made with Essentials 20/21
# (Re:Union: the Markets check "$player.numbadges>=8", item balls use
# PBItems::RARECANDY, trades PBSpecies/PokeBattle_Pokemon). Those names are
# gone since Essentials 20, so the event stops with "Script error in event"
# and the game closes, in the original game too. Only for games with the new
# Player (badge_count), and only names the game does not define itself; added
# when the first event script runs, once every script is loaded.
module RetrodexOldApi
	# Items renamed by Essentials 20 that old shop lists still use
	# (Re:Union's Markets from 3 badges: "Unknown ID PARLYZHEAL").
	ITEM_RENAMES = { PARLYZHEAL: :PARALYZEHEAL, XSPECIAL: :XSPATK, ELIXER: :ELIXIR, MAXELIXER: :MAXELIXIR }

	module Names
		def const_missing(name)
			self::DATA == :Item ? ITEM_RENAMES.fetch(name, name) : name
		end

		def getName(id)
			data = Object.const_get(:GameData).const_get(self::DATA)
			data.get(id).name
		rescue Exception
			id.to_s
		end
	end

	OLD_NAMES = { PBItems: :Item, PBSpecies: :Species, PBMoves: :Move, PBNatures: :Nature, PBAbilities: :Ability, PBTypes: :Type }
	GLOBALS = { '$Trainer' => '$player', '$PokemonBag' => '$bag' }

	def self.new_essentials?
		defined?(::Player) && ::Player.is_a?(Class) && ::Player.method_defined?(:badge_count)
	end

	def self.install
		return if @installed
		@installed = true
		return unless new_essentials?
		added = []
		unless ::Player.method_defined?(:numbadges)
			::Player.send(:define_method, :numbadges) { badge_count }
			added << 'numbadges'
		end
		OLD_NAMES.each do |name, data|
			next if Object.const_defined?(name)
			mod = Module.new
			mod.const_set(:DATA, data)
			mod.extend(Names)
			Object.const_set(name, mod)
			added << name.to_s
		end
		if !Object.const_defined?(:PokeBattle_Pokemon) && Object.const_defined?(:Pokemon) && ::Pokemon.is_a?(Class)
			Object.const_set(:PokeBattle_Pokemon, ::Pokemon)
			added << 'PokeBattle_Pokemon'
		end
		if Object.private_method_defined?(:pbPokemonMart) && !Object.private_method_defined?(:retrodex_mart)
			Object.class_eval do
				alias_method :retrodex_mart, :pbPokemonMart
				def pbPokemonMart(stock, *args, **more, &block)
					retrodex_mart(RetrodexOldApi.shop_items(stock), *args, **more, &block)
				end
				private :pbPokemonMart, :retrodex_mart
			end
			added << 'shop lists'
		end
		GLOBALS.each do |old, now|
			next unless eval(old, TOPLEVEL_BINDING).nil?
			eval("alias #{old} #{now}", TOPLEVEL_BINDING)
			added << old
		end
		System.puts("[Retrodex] old Essentials names for events: #{added.join(', ')}") rescue nil unless added.empty?
	rescue Exception => e
		System.puts("[Retrodex] old Essentials names not added: #{e.class}: #{e.message}") rescue nil
	end

	# A shop list with an old name or an item the game does not have: the
	# renamed item, and the unknown ones left out instead of closing the game.
	def self.shop_items(stock)
		return stock unless stock.is_a?(Array) && defined?(::GameData::Item)
		stock.filter_map do |item|
			next item unless item.is_a?(Symbol)
			item = ITEM_RENAMES.fetch(item, item)
			next item if ::GameData::Item.exists?(item)
			System.puts("[Retrodex] shop: unknown item #{item} left out") rescue nil
			nil
		end
	rescue Exception
		stock
	end

	module Script
		def execute_script(*args)
			RetrodexOldApi.install
			super
		end
	end

	def self.watch
		@tp = TracePoint.new(:end) do |tp|
			klass = tp.self
			next unless klass.is_a?(Class) && klass.name == 'Interpreter' && klass.method_defined?(:execute_script)
			klass.prepend(Script) unless klass.ancestors.include?(Script)
			@tp.disable
		end
		@tp.enable
	end
end
# Texts of the games that name PC keys, rewritten with the phone buttons as
# the game looks them up (MessageTypes: _INTL texts of the scripts and the
# texts of map events, in every language file), so what the game says
# matches the keys Retrodex gives it. Help of typed text (all games):
# Enter is A, Esc is B. Then the lines of each game.
module RetrodexKeyTexts
	KEYBOARD = /keyboard|tastiera|teclado|clavier|Tastatur/
	TYPED = [
		[/\b(?:ENTER|INVIO|Invio|INTRO|Intro)\b/, 'A'],
		[/\bEnter(?=\s+(?:to|zum|para|pour|per|for)\b)/, 'A'],
		[/\b(?:ESC|Esc)\b/, 'B'],
	]
	# Every game: the roulette (Reborn, Desolation) bets with C, phone A.
	COMMON = [
		[/then press the C key\./, 'then press A.'],
	]
	GAMES = {
		# Field Notes on X/START, PULSE Dex on SELECT, inspecting on L/R.
		'RetrodexReborn' => [
			[/pressing Q or(\s+)W in battle/, 'pressing L or\1R in battle'],
			[/Controls can be reconfigured from the menu or by(\s+)pressing F1\./, 'The controls are in the menu, under\1Controls.'],
			[/in battle by pressing S\./, 'in battle by pressing X.'],
			[/press D in battle to access/, 'press SELECT in battle to access'],
			[/you can press Control in battle to toggle/, 'you can press Y in battle to toggle'],
			# Online connection and sign-in: C is phone A.
			[/\(Press C \/ Enter \/ Space\)/, '(Press A)'],
		],
		# Speed on Y, quick save on L.
		'RetrodexFireAsh' => [
			[/Press Enter for more details\./, 'Press A for more details.'],
			[/Pulsa Enter para m\u00e1s detalles\./, "Pulsa A para m\u00e1s detalles."],
			[/Press the 'F' or 'F7' key\./, 'Press Y.'],
			[/utilise la touche 'F' ou 'F7'\./, 'appuie sur Y.'],
			[/Pulsa la tecla 'F' o 'F7'\./, 'Pulsa Y.'],
			[/Press the left 'Alt' key\./, 'Press L.'],
			[/Appuie sur la touche 'Alt' gauche\./, 'Appuie sur L.'],
			[/Pulsa la tecla 'Alt' izquierda\./, 'Pulsa L.'],
			# The Italian translation is a separate file made by fans, italian.dat.
			[/Premi Invio per altri dettagli\./, 'Premi A per altri dettagli.'],
			[/Premi il tasto 'F' o 'F7'\./, 'Premi Y.'],
			[/Premi il tasto 'Alt' sinistro\./, 'Premi L.'],
			# Any other translation: the key names stay between quotes.
			[/'F'\s+\S+\s+'F7'/, 'Y'],
			[/'Alt'/, 'L'],
			# The passive's page opens with USE, phone A.
			[%r{Press Use/Interact\.}, 'Press A.'],
			[%r{Pulsa Usar/Interactuar\.}, 'Pulsa A.'],
			[%r{Premi Usa/Interagisci\.}, 'Premi A.'],
			# F12 restarts the game on a PC.
			[/if you don't hit F12 because/, "if you don't close the game because"],
			[/siempre que no pulses F12 porque/, 'siempre que no cierres el juego porque'],
			[/che tu non prema F12/, 'che tu non chiuda il gioco'],
		],
		# Turbo on Y, fishing with A.
		'RetrodexOpalo' => [
			[/pulsando Alt\./, 'pulsando Y.'],
			[/premendo Alt\./, 'premendo Y.'],
			[/aprietas la(\s+)tecla C\./, "aprietas el\\1bot\u00f3n A."],
			[/premi il tasto C\./, 'premi A.'],
		],
		# The punching bag, and the Poke Pod's Communicator.
		'RetrodexUranium' => [
			[/presiona C(?= cuando el indicador)/, 'presiona A'],
			[/\AUse the Action button on/, 'Press A on'],
			[/\APremi il tasto Azione su/, 'Premi A su'],
		],
		# Turbo on L, details on Y, related entries on A.
		'RetrodexAnil' => [
			[/pulsando la tecla ALT/, 'pulsando L'],
			[/by pressing the ALT key/, 'by pressing L'],
			[/\[D\]/, '[Y]'], [/\[C\]/, '[A]'],
			[/\[Z\](?= View|\.)/, '[X]'],
			[/\(Press X to exit/, '(Press B to exit'],
			[/\(pulsa X para salir/, '(pulsa B para salir'],
			[/\[Z\](?= Ver Datos)/, '[X]'],
			[/\AZ: (?=Ordenar|Sort|Esconder|Hide|Detalles|Details)/, 'X: '],
			[/\AD: (?=Buscar|Search)/, 'Y: '],
			[/\AC: (?=Usar\z|Use\z)/, 'A: '],
			[/\AX: (?=Salir\z|Exit\z)/, 'B: '],
			[/pulsa Enter para ver/, 'pulsa A para ver'],
			[/press Enter to see/, 'press A to see'],
			[/toggled by pressing A in the overworld/, 'toggled by pressing SELECT in the overworld'],
			[/ y las capturas de pantalla que hagas al pulsar F8 en el acceso directo.*\z/m, " en los ajustes del juego, en Retrodex."],
			[/ and the screenshots you take by pressing F8 in the shortcut.*\z/m, " in the game's settings, in Retrodex."],
			[/\AEn la carpeta del juego tienes un acceso directo.*\z/m, "Tu partida guardada est\u00e1 en los ajustes del juego, en Retrodex, por si quieres llevarla a otro dispositivo."],
			[/\AIn the game folder you have a shortcut.*\z/m, "Your saved game is in the game's settings, in Retrodex, in case you want to take it to another device."],
		],
		'RetrodexSolar' => [
			[/register a rod to the F5 key/, 'register a rod to the Y button'],
			[/turn down and press enter!/, 'turn down and press A!'],
			[/\bPress ESC to\b/, 'Press B to'],
		],
		# Who follows you on R, the minigames' C is A, achievements scroll with SELECT.
		'RetrodexAfricanvs' => [
			[/a la tecla CTRL(?=\s)/, "al bot\u00f3n R"],
			[/(?<=hit |ressing )the CTRL key/, 'the R button'],
			[/Pulsa la tecla C para detener/, 'Pulsa A para detener'],
			[/Press the C key to stop/, 'Press A to stop'],
			[/Presiona A para hacer scroll/, 'Presiona SELECT para hacer scroll'],
			[/Press A to do scroll/, 'Press SELECT to do scroll'],
			[/PULSA A(?=\s+PARA VOLVER)/, 'PULSA SELECT'],
			[/PRESS A(?=\s+TO RETURN)/, 'PRESS SELECT'],
			# The Italian translation, a separate file made by fans (italian.dat).
			[/premi il tasto CTRL(?=\s)/, 'premi R'],
			[/Premi il tasto C per fermare/, 'Premi A per fermare'],
			[/Premi A per scorrere la descrizione/, 'Premi SELECT per scorrere la descrizione'],
			[/PREMI A(?=\s+PER (?:RI)?TORNARE)/, 'PREMI SELECT'],
			[/(?<=Presione |Press |Premi )ESC(?= (?:para cancelar|to cancel|per annullare))/, 'B'],
		],
		# The pause menu's shortcuts: Mounts on X, Agenda on Y. B runs, Y turbo.
		'RetrodexGadir' => [
			[/the <b>Z key<\/b> to run/, 'the <b>B button</b> to run'],
			[/la <b>tecla Z<\/b> para correr/, "el <b>bot\u00f3n B</b> para correr"],
			[/press the P key in the menu/, 'press Y in the menu'],
			[/pulsas la tecla P en el men\u00fa/, "pulsas Y en el men\u00fa"],
			[/the <b>F5 key<\/b>/, 'the <b>SELECT button</b>'],
			[/a la <b>tecla F5<\/b>/, "al <b>bot\u00f3n SELECT</b>"],
			[/press Z to access/, 'press X to access'],
			[/pulsando la Z puedes/, 'pulsando la X puedes'],
			[/Press ALT to activate/, 'Press Y to activate'],
			[%r{C / Enter / Space(?= [-\u2013] Confirm)}, 'A'],
			[/\bX ([-\u2013]) Cancel, open the main menu\./, 'B \1 Cancel. X \1 Open the main menu.'],
			[/\bZ(?= [-\u2013] Run\.)/, 'B'],
			[/\bF5(?= [-\u2013] Use Key Item)/, 'SELECT'],
			[/\ABadges: Press C\z/, 'Badges: Press A'],
			[/\AMedallas: Pulsar C\z/, 'Medallas: Pulsar A'],
		],
		# Speed on L, the menu and Mega Evolution on X, the Boxes from the party on Y.
		'RetrodexCopper' => [
			[/you can click 'Q' to speed/, 'you can press L to speed'],
			[/(?<=[Pp]ress |[Cc]lick )SHIFT(?=(?:,|\s+to)\s)/, 'X'],
			[/press D to access your(\s+)PC/, 'press Y to access your\1PC'],
			[/(?<=hold )ESC\b|\bESC(?=\s+to close)/, 'B'],
		],
		'RetrodexVoid' => [
			[/hitting the enter button/, 'pressing A'],
		],
		'RetrodexOrre' => [
			[/Press Enter(?= to continue)/, 'Press A'],
			[/(?<=[Pp]ress )Back(?= whenever|\.| to stop)/, 'B'],
			[/Back(?= to stop|: confirm)/, 'B'],
			[/the USE button/, 'A'],
			[/Hold Back(?= while moving)/, 'Hold B'],
		],
		# The mining game and the tile puzzles.
		'RetrodexSevii' => [
			[/Press Z(?= to toggle between)/, 'Press X'],
			[/'Z' - rotate; arrows - move around; 'Enter' - lock onto tile\/finish; 'Esc' - give up\./, 'X - rotate; arrows - move around; A - lock onto tile/finish; B - give up.'],
		],
		# The game's A is SELECT, C is A, S (the log) Y held, D and Shift have
		# no button; the same in the Italian patch.
		'RetrodexRejuv' => [
			[/the Q and W keys/, 'L and R'], [/\bi tasti Q e W\b/, 'L e R'],
			[/(?<=Press |press )C(?= to )/, 'A'], [/(?<=Premi )C(?= per )/, 'A'],
			[/press the C key\./, 'press A.'], [/premi il tasto C\./, 'premi A.'],
			[/Press A(?= to toggle Z-Moves| to switch to )/, 'Press SELECT'], [/Premi A(?= per (?:attivare\/disattivare|passare a) )/, 'Premi SELECT'],
			[/Press A(?= for hints)/, 'Press X'], [/Premi A(?= per gli indizi)/, 'Premi X'],
			[/\(Press W(?= to edit)/, '(Press R'], [/\(Premi W(?= per modificare)/, '(Premi R'],
			[/press S during any dialogue or in battle, or hold S anywhere in the overworld/, 'hold Y'],
			[/premi S durante qualsiasi dialogo o in battaglia, oppure tieni premuto S in qualsiasi punto della mappa/, 'tieni premuto Y'],
			[/Push S while any dialogue box is open, or hold S in(\s+)the overworld to open the log/, 'Hold Y at any time, even during a dialogue,\1to open the log'],
			[/Premi S mentre \u00e8 aperta una finestra di dialogo, oppure tieni premuto S nella mappa/, 'Tieni premuto Y in qualsiasi momento, anche durante un dialogo,'],
			[/at any time by pressing\s+F2, and can be reconfigured by pressing F1\./, "at any time\nfrom the menu."],
			[/premendo F2, e possono essere riconfigurati premendo F1\./, 'dal menu.'],
			[/at any time by pressing F11\./, 'at any time from the menu.'], [/in qualsiasi momento premendo F11\./, 'in qualsiasi momento dal menu.'],
			# Choosing two types by hand: no word of the keyboard in it.
			[/Press ESC to cancel, or ENTER to confirm\./, 'Press B to cancel, or A to confirm.'], [/Premi ESC per annullare, o ENTER per confermare\./, 'Premi B per annullare, o A per confermare.'],
			[/(?<=press )the "A" key(?: on your keyboard)?/, 'SELECT'], [/(?<=premi |premere )il tasto "A"(?: sulla tua tastiera)?/, 'SELECT'],
			[/\busando il tasto "A"/, 'con SELECT'], [/using the "A"(\s+)keyboard key/, 'with the\1SELECT button'],
			[/press "A"/, 'press SELECT'], [/premi "A"/, 'premi SELECT'],
			[/\[A\] key/, '[SELECT] button'], [/il tasto \[A\]/, 'il tasto [SELECT]'], [/(?<=to press |di premere )\[A\]/, '[SELECT]'],
			[/Press the Enter button/, 'Press A'], [/Premi il tasto Invio/, 'Premi A'],
			[/the \[X\] button on(\s+)the keyboard/, 'the\1[B] button'], [/il tasto \[X\] sulla tastiera/, 'il tasto [B]'],
			[/the "Shift" key in battle/, 'X in battle'], [/il tasto "Shift" in combattimento/, 'X in combattimento'],
			[/when pressing the "F2" button \("F11" on JoiPlay\)/, 'in the menu, under Controls'], [/premendo il tasto "F2" \("F11" su JoiPlay\)/, 'nel menu'],
		],
		# Only the key and the words around it, also for a translation to come.
		'RetrodexPerseida' => [
			[/\b[Tt]ecla Q\b/, "bot\u00f3n L"], [/\bla(?= <b>bot\u00f3n L)/, 'el'], [/\bQ [Kk]ey\b/, 'L button'],
			[/\bla tecla W\b/, "el bot\u00f3n R"], [/\b[Tt]he W key\b|\bthe W button\b/, 'the R button'],
			[/\bla tecla Z\.(?=(?:<\/ac>)?\s*\z)/, "el bot\u00f3n X."], [/\bthe Z (?:key|button)\.(?=\s*\z)/, 'the X button.'],
			[/\bpulse la tecla C\b/, 'pulse A'], [/\bpress the C key\b/, 'press A'],
			[/\bC o Espacio\b/, 'A'], [/\bC or Space\b/, 'A'],
			[/registrado a esta tecla/, "registrado a este bot\u00f3n"], [/registered to this key/, 'registered to this button'],
			[/\ASelecciona una tecla\./, "Selecciona un bot\u00f3n."], [/\ASelect a key\./, 'Select a button.'],
			# An Italian translation, whoever makes it.
			[/\b(?:il |la )?[Tt]asto Q\b/, 'L'], [/\b(?:il )?tasto W\b/, 'R'], [/\bC o Spazio\b/, 'A'], [/premi il tasto C\b/, 'premi A'],
			[/\b(?:il )?tasto Z\.(?=(?:<\/ac>)?\s*\z)/, 'X.'],
		],
		'RetrodexFlameIce' => [
			[/(?<=premi )esc(?= per uscire)/, 'B'], [/(?<=[Pp]ress )(?:ESC|Esc|esc)(?= to )/, 'B'],
		],
		# The quick heal of the nurses.
		'RetrodexSolarEclipse' => [
			[/(?<=while holding \\c\[1\])Ctrl(?=\\c\[0\])/, 'B'],
		],
		'RetrodexInfiniteFusion' => [
			[/\APress Shift to search/, 'Press X to search'],
			[/Press 'Z' to run/, 'Hold B to run'],
			[/You can change the game's control by(\s+)pressing F1\./, 'Hold B to run, press X or START\1for the menu.'],
			[/press the speed-up key/, 'press Y'],
			[/pressing the CTRL key/, 'holding R'], [/press the CTRL key/, 'hold R'],
			[/the DEBUG menu by(\s+)pressing F9\./, 'the DEBUG item\1of the menu.'],
		],
		# Spanish, English and the Chinese that names the keys in the same way.
		'RetrodexReminiscencia' => [
			[/\b(?:la )?tecla 1\b/, "el bot\u00f3n SELECT"], [/\b1 key\b/, 'SELECT button'], [/1 \u9375/, 'SELECT \u9375'],
			[/(?<=Pulsa |Press |\u6309 )Z(?= para seleccionar| to select| \u9078\u64c7)/, 'X'],
			[/(?<=Pulsa |Press |\u6309 )C(?= para | to | for | \u4ee5| \u7372)/, 'A'],
			[/(?<=-> )C\z/, 'A'], [/\AX(?= => )/, 'B'],
			[/registrado a esta tecla/, "registrado a este bot\u00f3n"], [/registered to this key/, 'registered to this button'],
			[/(?<=Pulsa |Press |\u6309 )ENTER(?= para confirmar| to confirm| \u4ee5?\u78ba\u8a8d)/, 'A'],
			[/mantener pulsada una tecla para correr/, "mantener pulsado un bot\u00f3n para correr"], [/hold down a key to run/, 'hold down a button to run'],
		],
		'RetrodexGSVitro' => [
			[/Press C for more information\./, 'Press A for more information.'],
		],
	}

	# Texts found by the English words the game looks them up with, so the key's
	# letter is right in every translation (a letter on its own is the key's),
	# and on a PC too: there Retrodex moved some of these keys.
	MOVED = {
		'RetrodexUranium' => [
			[/\AHold Z w.*Action button/m, 'B'],
			[/To run, hold Z\./, 'B'],
			[/pressing Z to rotate/, 'X'],
			[/check opponent with Z/, 'X'],
		],
		# Shift switched the automatic run off: B runs, on a PC too.
		'RetrodexRejuv' => [
			[/the \[Shift\] button to run/, 'B'],
		],
	}
	LETTER = /(?<![A-Za-z])Z(?![A-Za-z])|(?<=\[)Shift(?=\])/
	ACTION = /the Action button|il tasto Azione/

	def self.rows(games)
		games.each_with_object([]) do |(mod, list), rows|
			m = Object.const_get(mod) rescue nil
			rows.concat(list) if m && m.respond_to?(:game?) && (m.game? rescue false)
		end
	end

	def self.table
		@table ||= COMMON + rows(GAMES)
	end

	def self.moved
		@moved ||= rows(MOVED)
	end

	def self.fix_moved(text, source)
		return text unless !moved.empty? && text.is_a?(String) && source.is_a?(String) && source.match?(LETTER)
		_, button = moved.find { |re, _| source.match?(re) }
		return text unless button
		text.gsub(LETTER) { RetrodexControls.label(button) }.gsub(ACTION) { RetrodexControls.label('A') }
	rescue Exception
		text
	end

	# One test for every line, so most texts cost a single match.
	def self.any
		@any ||= Regexp.union(KEYBOARD, *table.map(&:first))
	end

	def self.fix(text)
		return text unless text.is_a?(String) && !text.empty? && text.match?(any)
		# On a PC without a controller the texts already name the right keys.
		return text if RetrodexControls.keyboard?
		out = text
		TYPED.each { |re, to| out = out.gsub(re, to) } if out.match?(KEYBOARD)
		table.each { |re, to| out = out.gsub(re, to) if out.match?(re) }
		out
	rescue Exception
		text
	end

	# A translation that wraps the game's lookup in turn (alias_method, then its
	# own) gets this one under the other name, and would call it for ever: called
	# again from inside, it is the game's own.
	module Lookup
		%i[getFromHash getFromMapHash].each do |name|
			inside = :"retrodex_#{name}"
			define_method(name) do |*args|
				now = Thread.current
				own = now[inside] && RetrodexKeyTexts.own(self, name)
				next own.call(*args) if own
				begin
					before, now[inside] = now[inside], true
					text = RetrodexKeyTexts.fix_moved(super(*args), args.last)
					text = RetrodexKeyTexts.extra.call(args.last, text) if RetrodexKeyTexts.extra
					RetrodexKeyTexts.fix(text)
				ensure
					now[inside] = before
				end
			end
		end
	end

	class << self
		# What a game adds to its translation: called with the text looked for and
		# the one found (the same when there is none).
		attr_accessor :extra
	end

	def self.own(mod, name)
		@own && @own[[mod, name]]
	end

	def self.hook(mod)
		return if mod.singleton_class.ancestors.include?(Lookup)
		@own ||= {}
		%i[getFromHash getFromMapHash].each { |name| @own[[mod, name]] = mod.method(name) if mod.respond_to?(name) }
		mod.singleton_class.prepend(Lookup)
	end

	# MessageTypes is defined by the game's scripts: hooked when it is.
	def self.watch
		@tp = TracePoint.new(:end) do |tp|
			mod = tp.self
			next unless mod.is_a?(Module) && mod.name == 'MessageTypes'
			hook(mod)
			@tp.disable
		end
		@tp.enable
	end
end
# Essentials' PC: carrying a Pokemon (Move) to an empty slot of the party
# and choosing "Store" reads .mail of the empty slot and the game closes
# (Opalo, Pokemon Center PC, in the original game too). On an empty slot
# the held Pokemon is now put there (as "Place" does); with nothing held,
# nothing happens.
module RetrodexStoreGuard
	module Store
		def pbStore(selected, heldpoke, *rest, **more)
			if selected.is_a?(Array) && @storage.respond_to?(:[]) &&
			   (@storage[selected[0], selected[1]] rescue :unknown).nil?
				if heldpoke && respond_to?(:pbPlace, true)
					System.puts("[Retrodex] PC: Store on an empty slot places the held Pokemon") rescue nil
					return pbPlace(selected)
				end
				System.puts("[Retrodex] PC: Store on an empty slot ignored") rescue nil
				return
			end
			super
		end
	end

	def self.watch
		@tp = TracePoint.new(:end) do |tp|
			klass = tp.self
			next unless klass.is_a?(Class) && klass.name == 'PokemonStorageScreen' && klass.method_defined?(:pbStore)
			klass.prepend(Store) unless klass.ancestors.include?(Store)
			@tp.disable
		end
		@tp.enable
	end
end
# PC item storage of Reborn-like games (Reborn, Desolation): the storage
# keeps [item, quantity] pairs and ItemStorageScene#pbChooseItem returns
# the pair, so Withdraw and Toss (getItemName / pbIsKeyItem? of an Array)
# and sorting the list (getItemName of each pair) close the game, in the
# original games too (and the CANCEL row, see Entry). The chosen entry becomes its item, and getItemName
# takes a pair as its item.
module RetrodexItemPairs
	module Choose
		def pbChooseItem(*args, **more)
			item = super
			item.is_a?(Array) ? item[0] : item
		end
	end

	module Watch
		def method_added(name)
			super
			RetrodexItemPairs.wrap_name if name == :getItemName && self == Object
		end
	end

	def self.wrap_name
		# A game that defines it again gets the new one wrapped the same way;
		# our own wrapper is never wrapped twice (it would call itself).
		return if @wrapping || (@wrapper && (Object.instance_method(:getItemName) == @wrapper rescue false))
		@wrapping = true
		Object.class_eval do
			alias_method :retrodex_item_name, :getItemName
			# Rejuvenation names some of its values (useunit:, plural:): without **more
			# every item picked up stopped its event with an error.
			def getItemName(item, *rest, **more)
				retrodex_item_name(item.is_a?(Array) ? item[0] : item, *rest, **more)
			end
			private :getItemName, :retrodex_item_name
		end
		@wrapper = Object.instance_method(:getItemName)
	ensure
		@wrapping = false
	end

	# Window_PokemonItemStorage#item answers 0 on the CANCEL row (and on an
	# empty list), while ItemStorageScene#pbRefresh of these games waits for
	# nil ("Close storage.", the empty icon): pbItemIconFile(0) closes the
	# game. Only in games whose items are symbols in $cache.items; older
	# Essentials (numbers) really check for 0.
	module Entry
		def item
			value = super
			value == 0 && RetrodexItemPairs.symbol_items? ? nil : value
		end
	end

	def self.symbol_items?
		defined?($cache) && $cache.respond_to?(:items)
	end

	HOOKS = { 'ItemStorageScene' => [:pbChooseItem, Choose], 'Window_PokemonItemStorage' => [:item, Entry] }

	def self.watch
		Object.singleton_class.prepend(Watch)
		done = {}
		@tp = TracePoint.new(:end) do |tp|
			klass = tp.self
			hook = klass.is_a?(Class) && HOOKS[klass.name]
			next unless hook && klass.method_defined?(hook[0])
			klass.prepend(hook[1]) unless klass.ancestors.include?(hook[1])
			done[klass.name] = true
			@tp.disable if done.size == HOOKS.size
		end
		@tp.enable
	end
end
# <<< retrodex-essentials-fixes

# >>> retrodex-using (tested by modules/retrodex-engine/test/retrodex_using_test.rb)
# Old Essentials (Opalo...) defines a top-level helper using(window) { ... } that
# disposes the window after the block. In Ruby 2+ Module has its own private
# Module#using (refinements), which wins when the caller is a module method
# (e.g. UIHelper.pbChooseNumber, the bag's quantity box): "Module#using is not
# permitted in methods". Once a game defines that helper, calls with a block
# or a non-module argument on a Module go to the game's helper.
module RetrodexUsing
	module ModuleUsing
		private

		def using(*args, &block)
			helper = RetrodexUsing.helper
			if helper && (block || !(args.length == 1 && args[0].is_a?(Module)))
				return helper.bind_call(self, *args, &block)
			end
			super
		end
	end

	module Watch
		def method_added(name)
			RetrodexUsing.install if name == :using && self == Object
			super
		end
	end

	def self.helper
		@helper
	end

	def self.install
		@helper = Object.instance_method(:using)
		Module.prepend(ModuleUsing) unless Module.ancestors.include?(ModuleUsing)
	rescue Exception
		nil
	end

	def self.run
		Object.singleton_class.prepend(Watch)
	end
end
# <<< retrodex-using

# >>> retrodex-speed (tested by modules/retrodex-engine/test/retrodex_speed_test.rb)
# RPG Maker games at 1x, 2x or 3x, like the GBA and DS ones. The game runs its
# frames, and only one every 2 or 3 is drawn and waited for: the engine works as
# much as at 1x, which a slow phone can still do. The clocks that new Essentials
# read (System.uptime, Graphics.delta) run as fast as the frames. The music keeps
# its own speed, and so do the lists while an arrow is held. Always 1x at the
# start. A game with a speed of its own keeps it, on its own key: while ours is
# at 2x or 3x that one stays at normal, or they would multiply.
module RetrodexSpeed
	MAX = 3
	# A game that Retrodex does not know, with a speed of its own that is not the
	# usual $GameSpeed: ours would not know how to hold it at normal.
	OWN_CODE = /\$CanToggle\b|\bSPEEDUP_STAGES\b/
	USUAL = /\$GameSpeed\b/
	# Drawn at least this often (seconds), on a phone that cannot keep up.
	SLOWEST = 0.05
	# The first frame after a drawn one often waits for the graphics chip to end
	# that drawing: with the limit above, every frame of a slow phone was drawn
	# and 2x changed nothing (Re:Union, Pokemon Z).
	SLOWEST_FIRST = 0.25
	REPEAT_START = 0.4
	REPEAT_EVERY = 0.1
	# The phone's button for the speed sends a key that no game uses, and shows
	# what this variable says: "1x", "2x", "3x", or no button without it.
	KEY = :SCROLLLOCK
	SHOWN = 'RETRODEX_SPEED'

	# The games that go faster in a way of their own: back to normal.
	CALM = {
		'RetrodexOpalo' => -> { rate(40) if Graphics.frame_rate == 100 },
		'RetrodexDesolation' => lambda do
			$speed_up = false
			rate(40)
		end,
		# On or off, apart in battle and outside, and the left trigger of a controller.
		'RetrodexReborn' => lambda do
			%i[@@battleTurbo @@overworldTurbo].each { |v| Graphics.class_variable_set(v, false) if Graphics.class_variable_defined?(v) }
			$speed_up = false
			rate(40)
		end,
		'RetrodexRejuv' => lambda do
			%i[@@battleTurbo @@overworldTurbo].each { |v| Graphics.class_variable_set(v, false) if Graphics.class_variable_defined?(v) }
			$speed_up = false
			rate(40)
		end,
		# It starts at 40, but its own key goes back to 60: as it was before instead.
		'RetrodexAfricanvs' => -> { rate(@before || 40) if Graphics.frame_rate == 120 },
		# Kept in the save, and set again at every frame.
		'RetrodexInsurgence' => lambda do
			next unless $PokemonSystem && $PokemonSystem.turbospeed.to_i > 0
			$PokemonSystem.turbospeed = 0
			rate(40)
			$game_screen.pictures[21].erase if $game_screen && $game_screen.pictures
		end,
		'RetrodexSevii' => -> { rate(40) if Graphics.frame_rate == 200 },
	}
	# Where the game's own speed is forbidden, and a scene or a minigame counts on
	# it: ours waits there too, and comes back afterwards.
	WAITS = {
		'RetrodexOpalo' => -> { $game_switches && $game_switches[226] },
		'RetrodexUT' => -> { $game_switches && $game_switches[996] },
		'RetrodexSevii' => -> { ($game_switches && $game_switches[117]) || RetrodexSevii.shiny },
		'RetrodexInsurgence' => -> { $game_switches && $game_switches[393] },
		'RetrodexReunion' => -> { $CanToggle == false },
		'RetrodexAfricanvs' => -> { RetrodexAfricanvs.wrestling? },
	}

	@speed = 1
	@pace = 1 # the speed, or 1 where it waits
	@skipped = 0
	@ahead = 0.0
	@spare = 0.0 # what the clock may still gain
	@ticks = 0
	@held = {}

	class << self
		attr_reader :speed

		def now
			Process.clock_gettime(Process::CLOCK_MONOTONIC)
		end

		# Asked at the first use, when the game has loaded its scripts.
		def available?
			return @available unless @available.nil?
			@available = @ready && !own? ? true : false
		end

		# The name of the section of a game that Retrodex knows, or false.
		def game
			return @game unless @game.nil?
			found = RetrodexKeysPage.games.find { |m| m.game? }
			@game = found ? found.name : false
		end

		# A speed that ours cannot hold at normal.
		def own?
			return false if game
			return true if own_plugin?
			codes = $RGSS_SCRIPTS.is_a?(Array) ? $RGSS_SCRIPTS.map { |s| s.is_a?(Array) && s[3].is_a?(String) ? s[3].b : '' } : []
			codes.any? { |c| c =~ OWN_CODE } && codes.none? { |c| c =~ USUAL }
		end

		# The same script as a plugin of Essentials 20 and 21, which is not among
		# the game's scripts: known only once the plugins are loaded.
		def own_plugin?
			$GameSpeed.nil? && (Object.const_defined?(:SPEEDUP_STAGES) || !$CanToggle.nil?)
		end

		def rate(n)
			Graphics.frame_rate = n if Graphics.frame_rate != n
		end

		# The game's own speed at normal, while ours is on.
		def calm
			usual_calm if $GameSpeed.is_a?(Numeric)
			own = CALM[game]
			instance_exec(&own) if own
		rescue StandardError => e
			System.puts("[Retrodex] speed of the game: #{e.class}: #{e.message}") unless @told rescue nil
			@told = true
		end

		# $GameSpeed is a place in SPEEDUP_STAGES or, without them, the speed itself.
		def usual_calm
			stages = Object.const_defined?(:SPEEDUP_STAGES) ? SPEEDUP_STAGES : nil
			normal = stages ? stages.index(1) || stages.index(stages.min) : 1
			return if $GameSpeed == normal
			# Some of these multiply the clock, which must not go back.
			before = System.uptime
			$GameSpeed = normal
			back = before - System.uptime
			@ahead += back if back > 0
			# Fire Ash starts again at the speed written here.
			save_speed_setting(normal) if Object.private_method_defined?(:save_speed_setting)
		end

		def waits?
			w = WAITS[game]
			w && instance_exec(&w) ? true : false
		rescue StandardError
			false
		end

		def pace=(n)
			return if n == @pace && ENV[SHOWN] == "#{n}x"
			@pace = n
			@spare = 0.0
			@skipped = 0
			@held = {}
			ENV[SHOWN] = "#{n}x"
		end

		def speed=(n)
			return unless available?
			# The first frame came before the game's plugins: it has its own after all.
			if n > 1 && !game && own_plugin?
				@available = false
				@speed = @pace = 1
				ENV.delete(SHOWN)
				return
			end
			@speed = n
			self.pace = n > 1 && waits? ? 1 : n
			System.puts("[Retrodex] speed #{n}x") rescue nil
		end

		def step(by = 1)
			self.speed = (@speed - 1 + by) % MAX + 1
		end

		# A name typed on a computer's keyboard. New Essentials turn text_input on;
		# the older ones read the keys themselves, in a window of this class
		# (This Gym of Mine: an F in the name changed the speed).
		def typing?
			return true if (Input.text_input rescue false)
			return false unless Object.const_defined?(:Window_TextEntry_Keyboard)
			ObjectSpace.each_object(Window_TextEntry_Keyboard).any? { |w| !(w.disposed? rescue true) }
		rescue StandardError
			false
		end

		# F on a keyboard, as in the GBA and DS games, unless the player is typing.
		def asked?
			f = $RETRODEX_DESKTOP && RetrodexKeysPage::KEY.call(:F) ? true : false
			# Asked once for each press of F, not on every frame.
			@typed = f && typing? if f != @f
			@f = f
			down = RetrodexKeysPage::KEY.call(KEY) || (f && !@typed) ? true : false
			pressed = down && !@asked
			@asked = down
			pressed
		end

		# A short touch lasts one Input.update. A game at its own 2x or 3x skips
		# Graphics.update, and the touch was lost: it is kept for the next one.
		def hear
			@heard = true if asked?
		end

		def heard?
			hear
			heard, @heard = @heard, false
			heard
		end

		# On a computer F is the key of the speed: many games also use a registered
		# item with it, which stays on F5. A name still gets its letter.
		def takes?(key)
			$RETRODEX_DESKTOP && (key == 0x46 || key == :F) && @ready && available? && !typing? ? true : false
		end

		# One frame of the game. true: the engine must not draw it.
		def frame
			ENV[SHOWN] = '1x' if @ticks == 0 && available?
			@before = Graphics.frame_rate if Graphics.frame_rate != 120
			if @speed > 1
				calm
				self.pace = waits? ? 1 : @speed
			end
			@ticks += 1
			start = now
			if @pace > 1 && @tick_at
				# The clocks: a frame of the game never lasts less than it says.
				lasted = start - @tick_at
				least = 1.0 / [RATE.call, 1].max
				# Nor do they run more than so many times the real one: on a frozen
				# screen the engine gives back thousands of frames a second (Anil).
				@spare = [@spare + (@pace - 1) * lasted, 2 * @pace * least].min
				if lasted < least
					more = [least - lasted, @spare].min
					@spare -= more
					@ahead += more
				end
			end
			@tick_at = start
			if @pace > 1 && @skipped < @pace - 1 && start - @drawn_at.to_f < (@skipped == 0 ? SLOWEST_FIRST : SLOWEST)
				@skipped += 1
				return true
			end
			@skipped = 0
			false
		end

		def drawn
			@drawn_at = now
		end

		def ahead
			@ahead
		end

		# Graphics.delta: the engine counts from the last frame it drew.
		def delta(engine)
			return engine if @pace == 1 || @tick_at.nil?
			[now - @tick_at, 1.0 / [RATE.call, 1].max].max
		end

		# Input.repeat? in real time: a tap on an arrow is one step at 3x too.
		def repeat?(button, args)
			return REPEAT.call(button, *args) if @pace == 1
			return false unless RETRODEX_NATIVE_PRESS.call(button)
			t = now
			h = @held[button]
			if h.nil? || TRIGGER.call(button) || @ticks - h[:seen] > 2 * MAX
				h = @held[button] = { at: t, steps: 0, pulse: TRIGGER.call(button) ? @ticks : nil }
			end
			h[:seen] = @ticks
			steps = ((t - h[:at] - REPEAT_START) / REPEAT_EVERY).floor + 1
			if steps > h[:steps]
				h[:steps] = steps
				h[:pulse] = @ticks
			end
			h[:pulse] == @ticks
		end

		def shorter(frames)
			frames.is_a?(Integer) && frames > 0 ? [frames / @pace, 1].max : frames
		end

		# The method of the engine's module itself. Many games have a module of
		# Retrodex prepended to Input, for their buttons: it passes on to the method
		# defined here, which must not call that module again (without end).
		def beneath(object, name)
			m = object.method(name)
			m = m.super_method while m.owner != object.singleton_class
			m
		end

		def run
			ENV.delete(SHOWN) # the game before, on iPhone
			const_set(:RATE, Graphics.method(:frame_rate))
			const_set(:COUNT, Graphics.method(:frame_count))
			const_set(:SET_COUNT, Graphics.method(:frame_count=))
			const_set(:REPEAT, beneath(Input, :repeat?))
			const_set(:TRIGGER, beneath(Input, :trigger?))
			Graphics.singleton_class.class_eval do
				alias_method(:retrodex_update_before_speed, :update)
				def update
					RetrodexSpeed.step if RetrodexSpeed.heard?
					skip = RetrodexSpeed.frame
					if skip
						RetrodexSpeed::SET_COUNT.call(RetrodexSpeed::COUNT.call + 1)
						$win32KeyStates = nil
						$retrodex_frames_without_input += 1
					else
						retrodex_update_before_speed
						RetrodexSpeed.drawn
					end
				end

				alias_method(:retrodex_delta_before_speed, :delta)
				def delta
					RetrodexSpeed.delta(retrodex_delta_before_speed)
				end

				# These draw their frames inside the engine.
				alias_method(:retrodex_transition_before_speed, :transition)
				def transition(duration = 8, *rest)
					retrodex_transition_before_speed(RetrodexSpeed.shorter(duration), *rest)
				end

				%i[wait fadein fadeout].each do |name|
					next unless method_defined?(name)
					engine = instance_method(name)
					define_method(name) { |frames| engine.bind(self).call(RetrodexSpeed.shorter(frames)) }
				end
			end
			System.singleton_class.class_eval do
				%i[uptime delta].each do |name|
					engine = instance_method(name)
					define_method(name) { engine.bind(self).call + RetrodexSpeed.ahead }
				end
			end
			Input.singleton_class.class_eval do
				define_method(:repeat?) { |button, *args| RetrodexSpeed.repeat?(button, args) }
				alias_method(:retrodex_update_before_speed, :update)
				def update
					retrodex_update_before_speed
					RetrodexSpeed.hear
				end
				%i[pressex? triggerex? repeatex?].each do |name|
					next unless method_defined?(name)
					engine = instance_method(name)
					define_method(name) { |key, *args| engine.bind(self).call(key, *args) && !RetrodexSpeed.takes?(key) }
				end
			end
			@ready = true
		rescue Exception => e
			System.puts("[Retrodex] speed not ready: #{e.class}: #{e.message}") rescue nil
		end
	end
end
# <<< retrodex-speed

# >>> retrodex-keys-page (tested by modules/retrodex-engine/test/retrodex_games_test.rb)
# "Which key does what?": who goes on with a game started on another device has
# never seen its controls, which games explain only at the beginning. The page
# opens by itself the first time a game starts on a device ($RETRODEX_FIRST_TIME,
# from the app) and then whenever the player wants: "Controls" in the phone's
# side menu (which sends F1) or in the game's own. On a computer F1, or the right
# stick of a controller, shows instead a panel over the game, which goes on
# (RetrodexKeysPanel). On a keyboard both show the phone's button of each key.
# It works in every game: it uses only the engine's own methods, kept here before
# the game changes them, and the game does not see the keys pressed meanwhile.
module RetrodexKeysPage
	# For a game that Retrodex does not know.
	GENERIC = {
		'it' => [
			[:dpad, "Muoviti e scorri gli elenchi"],
			['A', "Interagisci e conferma"],
			['B', "Indietro. A volte menu o corsa"],
			['X', "Menu o azione speciale"],
			['Y', "Azione speciale"],
			['L', "Pagina su negli elenchi"],
			['R', "Pagina gi\u00f9 negli elenchi"],
			['SELECT', "Azione speciale"],
		],
		'en' => [
			[:dpad, "Move and scroll through lists"],
			['A', "Interact and confirm"],
			['B', "Back. Sometimes menu or run"],
			['X', "Menu or special action"],
			['Y', "Special action"],
			['L', "Page up in lists"],
			['R', "Page down in lists"],
			['SELECT', "Special action"],
		],
		'es' => [
			[:dpad, "Mu\u00e9vete y recorre las listas"],
			['A', "Interact\u00faa y confirma"],
			['B', "Atr\u00e1s. A veces men\u00fa o correr"],
			['X', "Men\u00fa o acci\u00f3n especial"],
			['Y', "Acci\u00f3n especial"],
			['L', "P\u00e1gina arriba en las listas"],
			['R', "P\u00e1gina abajo en las listas"],
			['SELECT', "Acci\u00f3n especial"],
		],
		'fr' => [
			[:dpad, "D\u00e9place-toi et parcours les listes"],
			['A', "Interagis et confirme"],
			['B', "Retour. Parfois menu ou course"],
			['X', "Menu ou action sp\u00e9ciale"],
			['Y', "Action sp\u00e9ciale"],
			['L', "Page pr\u00e9c\u00e9dente dans les listes"],
			['R', "Page suivante dans les listes"],
			['SELECT', "Action sp\u00e9ciale"],
		],
	}
	FIRST = {
		'it' => { pc: 'C: gioca. Li rivedi quando vuoi con {F1}', pad: 'A: gioca. Li rivedi con la levetta destra premuta o F1',
		          android: 'A: gioca. Li rivedi con Indietro del telefono, poi Comandi', ios: 'A: gioca. Li rivedi dal pulsante in alto, poi Comandi' },
		'en' => { pc: 'C: play. See them again anytime with {F1}', pad: 'A: play. See them again: click the right stick or F1',
		          android: "A: play. See them again: the phone's Back, then Controls", ios: 'A: play. See them again: the button at the top, then Controls' },
		'es' => { pc: "C: jugar. M\u00edralos cuando quieras con {F1}", pad: "A: jugar. M\u00edralos otra vez: pulsa el stick derecho o F1",
		          android: "A: jugar. M\u00edralos otra vez: Atr\u00e1s del tel\u00e9fono y Controles", ios: "A: jugar. M\u00edralos otra vez: bot\u00f3n de arriba y Controles" },
		'fr' => { pc: "C : jouer. Revois-les quand tu veux avec {F1}", pad: 'A : jouer. Revois-les : clic du stick droit ou F1',
		          android: "A : jouer. Revois-les : Retour du t\u00e9l\u00e9phone, puis Commandes", ios: 'A : jouer. Revois-les : bouton en haut, puis Commandes' },
	}
	TITLE = { 'it' => '{F1}: comandi', 'en' => '{F1}: controls', 'es' => '{F1}: controles', 'fr' => '{F1} : commandes' }
	CLOSE = %i[C X RETURN ESCAPE SPACE F1]
	# The last row: the speed of Retrodex, also where the game has its own.
	SPEED = {
		'it' => { touch: "Velocit\u00e0: tocca qui, o frecce", pc: "Velocit\u00e0 1x, 2x, 3x (qui: frecce)" },
		'en' => { touch: 'Speed: tap here, or arrows', pc: 'Speed 1x, 2x, 3x (here: arrows)' },
		'es' => { touch: "Velocidad: toca aqu\u00ed, o flechas", pc: "Velocidad 1x, 2x, 3x (aqu\u00ed: flechas)" },
		'fr' => { touch: "Vitesse : touche ici, ou fl\u00e8ches", pc: "Vitesse 1x, 2x, 3x (ici : fl\u00e8ches)" },
	}
	# Some games write their own Sprite and Viewport on top of these.
	RAW = { Sprite => %i[initialize bitmap= x= y= z= zoom_x= zoom_y= visible= opacity= disposed? dispose], Viewport => %i[initialize rect z= visible= disposed? dispose] }
		.map { |k, names| [k, names.map { |n| [n, k.instance_method(n)] }.to_h] }.to_h
	# A game can hide every Viewport before one of its screens and show them again
	# after, ours too: gone in the meantime, it must not look alive. Rejuvenation
	# asks with "rect", which it writes on its own (the CyberNav: "disposed viewport").
	module Ours
		def rect
			# The engine's own class: Essentials (Sprite_Resizer) goes through every
			# Viewport, gone ones too, and lets only that error pass.
			raise RGSSError, 'disposed viewport' if RetrodexKeysPage.set(self, :disposed?)
			RetrodexKeysPage.set(self, :rect)
		end

		# Its place is not the game's to change.
		def rect=(_)
		end
	end
	# The same for a picture: Sprite_Resizer gives every Sprite its own place again
	# ("x = x"), and with a Sprite of the game's own, ours had none (This Gym of Mine
	# closed at its first menu while the "F1" panel was on the screen).
	module OurPicture
		%i[x y ox oy zoom_x zoom_y].each do |name|
			raw = Sprite.instance_method(name)
			define_method(name) { raw.bind(self).call }
			define_method(:"#{name}=") { |_| }
		end
	end
	KEY = Input.method(:pressex?)
	MOUSE_Y = Input.method(:mouse_y)
	ASPECT = %i[fixed_aspect_ratio fixed_aspect_ratio=].map { |n| Graphics.method(n) }
	APPLE = RUBY_PLATFORM =~ /darwin/ ? true : false

	def self.games
		[RetrodexOpalo, RetrodexReborn, RetrodexFireAsh, RetrodexUT, RetrodexXeno, RetrodexPokeZ,
		 RetrodexDesolation, RetrodexGSVitro, RetrodexTGOM, RetrodexTGOMRankUp, RetrodexReunion, RetrodexUranium, RetrodexAnil, RetrodexInsurgence, RetrodexSolar, RetrodexAfricanvs, RetrodexGadir, RetrodexCopper, RetrodexVoid, RetrodexSevii, RetrodexPerseida, RetrodexOrre, RetrodexFlameIce, RetrodexSolarEclipse, RetrodexReminiscencia, RetrodexInfiniteFusion, RetrodexOneShot, RetrodexRejuv]
	end

	def self.rows
		game = games.find { |m| m.game? }
		list = RetrodexControls.pick(game ? game::ROWS : GENERIC)
		return list unless RetrodexSpeed.available?
		list + [[:speed, SPEED[RetrodexControls.lang][RetrodexControls.keyboard? ? :pc : :touch]]]
	end

	# Left or right, or a finger on the row of the speed: 1, -1 or nil.
	def self.speed_step(page_y, zoom)
		return nil unless RetrodexSpeed.available?
		return -1 if RETRODEX_NATIVE_PRESS.call(Input::LEFT)
		return 1 if RETRODEX_NATIVE_PRESS.call(Input::RIGHT)
		on_speed_row?(page_y, zoom) ? 1 : nil
	end

	def self.on_speed_row?(page_y, zoom)
		return false unless RetrodexSpeed.available? && RETRODEX_NATIVE_PRESS.call(Input::MOUSELEFT)
		top, bottom = RetrodexControls.row_place(rows.length, rows.length - 1)
		(top...bottom).cover?((MOUSE_Y.call - page_y) / zoom)
	end

	# A phone's window never changes size, so after a game's resize_screen (from
	# 640x480 to 512x384 in Xenoverse) the engine went on measuring the finger on
	# the old size: the row of the speed answered two rows higher. Setting the
	# aspect ratio, to what it is, makes it measure again.
	def self.measure_touch
		return if $RETRODEX_DESKTOP || !RetrodexSpeed.available?
		get, set = ASPECT
		set.call(get.call)
	end

	# On a Mac F1 changes the brightness, unless Fn is held.
	def self.words(text)
		text.gsub('{F1}', APPLE ? 'Fn + F1' : 'F1')
	end

	def self.note(first)
		return nil unless first
		kind = $RETRODEX_DESKTOP ? (RetrodexControls.keyboard? ? :pc : :pad) : (APPLE ? :ios : :android)
		words(FIRST[RetrodexControls.lang][kind])
	end

	def self.make(kind, *args)
		kind.allocate.tap do |o|
			o.extend(kind == Viewport ? Ours : OurPicture)
			set(o, :initialize, *args)
		end
	end

	def self.set(object, name, *args)
		RAW[object.class][name].bind(object).call(*args)
	end

	def self.down?(keys)
		keys.any? { |k| KEY.call(k) } || RETRODEX_NATIVE_PRESS.call(Input::MOUSELEFT) || stick?
	end

	def self.stick?
		$RETRODEX_DESKTOP && RetrodexPad.connected? && Input::Controller.pressex?(:RIGHTSTICK) ? true : false
	end

	# After every frame of the game.
	def self.frame
		return if @open || @off || @frozen
		asked = KEY.call(:F1) || stick?
		new = asked && !@asked
		@asked = asked
		first = $RETRODEX_FIRST_TIME
		return RetrodexKeysPanel.frame(new) if $RETRODEX_DESKTOP && !first && !RetrodexKeysPanel.off?
		return unless new || first
		$RETRODEX_FIRST_TIME = false
		show(first)
	rescue Exception => e
		raise if e.is_a?(SystemExit) || e.is_a?(Interrupt) || e.class.name =~ /Reset|Hangup/
		@off = true
		System.puts("[Retrodex] keys page: #{e.class}: #{e.message}") rescue nil
	end

	# While the picture is frozen for a transition nothing new can be seen.
	def self.frozen=(value)
		@frozen = value
	end

	def self.tick
		Graphics.win32wrap_update
		Input.retrodex_native_update
		RetrodexFullScreen.frame
	end

	def self.show(first = false)
		return if @open
		@open = true
		RetrodexKeysPanel.close
		measure_touch
		frames = Graphics.frame_count
		light = Graphics.brightness
		w = RetrodexScreen::WIDTH.call
		h = RetrodexScreen::HEIGHT.call
		viewport = make(Viewport, 0, 0, w, h)
		set(viewport, :z=, 999_999)
		back = make(Sprite, viewport)
		set(back, :bitmap=, dark = Bitmap.new(w, h))
		dark.fill_rect(0, 0, w, h, RetrodexControls::BG)
		page = make(Sprite, viewport)
		zoom = [w / 512.0, h / 384.0].min
		set(page, :zoom_x=, zoom)
		set(page, :zoom_y=, zoom)
		set(page, :x=, ((w - 512 * zoom) / 2).to_i)
		set(page, :y=, page_y = ((h - 384 * zoom) / 2).to_i)
		set(page, :z=, 1)
		set(page, :bitmap=, picture = Bitmap.new(512, 384))
		Graphics.brightness = 255
		drawn = nil
		ready = stepped = false
		loop do
			# A controller connected or taken away while the page is open.
			if drawn != (now = [RetrodexControls.keyboard?, RetrodexSpeed.speed])
				drawn = now
				picture.clear
				RetrodexControls.draw_page(picture, rows, :back, note: note(first), phone: true)
			end
			tick
			step = speed_step(page_y, zoom)
			RetrodexSpeed.step(step) if step && !stepped && ready
			stepped = !step.nil?
			pressed = !on_speed_row?(page_y, zoom) && down?(CLOSE)
			break if ready && pressed
			ready ||= !pressed
		end
		# The game must not see the key that closed the page.
		120.times { down?(CLOSE) ? tick : break }
		tick
	ensure
		if @open
			[page, back, viewport].each { |o| set(o, :dispose) if o }
			[picture, dark].each { |o| o.dispose if o }
			Graphics.brightness = light if light
			Graphics.frame_count = frames if frames
			$win32KeyStates = nil
			@asked = true
			@open = false
		end
	end

	def self.title(text)
		mark = words(RetrodexControls.pick(TITLE))
		text = text.to_s
		text.include?(mark) ? text : "#{text}  \u00b7  #{mark}"
	end

	def self.run
		class << Graphics
			alias_method(:retrodex_update_before_keys, :update)
			def update
				retrodex_update_before_keys
				RetrodexKeysPage.frame
			end

			alias_method(:retrodex_freeze_before_keys, :freeze)
			def freeze
				retrodex_freeze_before_keys
				RetrodexKeysPage.frozen = true
			end

			alias_method(:retrodex_transition_before_keys, :transition)
			def transition(*args)
				retrodex_transition_before_keys(*args)
				RetrodexKeysPage.frozen = false
			end

			# What a game does with a picture of the screen (battle intros, menus)
			# must not carry the panel with it.
			if $RETRODEX_DESKTOP
				alias_method(:retrodex_snap_before_keys, :snap_to_bitmap)
				def snap_to_bitmap(*args)
					RetrodexKeysPanel.hidden { retrodex_snap_before_keys(*args) }
				end
			end
		end
		class << System
			# The engine's own window of the keys: in English, and none on a phone.
			def show_settings
				RetrodexKeysPage.show
			end

			if $RETRODEX_DESKTOP
				alias_method(:retrodex_set_window_title, :set_window_title)
				def set_window_title(text)
					# The engine reads the text later, without a copy: Ruby must not free it before.
					@retrodex_titles = [*@retrodex_titles, RetrodexKeysPage.title(text).dup].last(20)
					retrodex_set_window_title(@retrodex_titles.last)
				end

				def window_title=(text)
					set_window_title(text)
				end
			end
		end
		System.set_window_title(System.window_title) if $RETRODEX_DESKTOP
	rescue Exception => e
		System.puts("[Retrodex] keys page not ready: #{e.class}: #{e.message}") rescue nil
	end
end

# The keys over a computer's game, which goes on and gets every key but F1: who
# comes from the phone reads them while playing. F1, or the right stick, goes
# from the full panel (what each key does) to the small one (which button of the
# phone it is) to none; with a controller, whose buttons have the phone's names,
# there is no small one. The row of a key lights up while it is held. Without
# the panel, a reminder of F1 stays for a while at the start and when the mouse
# moves. A click on either is an F1, but on the row of the full screen it does that.
module RetrodexKeysPanel
	GLASS = Color.new(27, 19, 64, 166)
	LIT = Color.new(124, 255, 196, 120)
	MARGIN = 8
	AT_START = 6.0
	AFTER_MOUSE = 3.0
	FADE = 0.3
	NEXT = {
		'it' => { small: '{F1}: piccolo', close: '{F1}: chiudi', stick: 'Levetta destra' },
		'en' => { small: '{F1}: smaller', close: '{F1}: close', stick: 'Right stick' },
		'es' => { small: "{F1}: peque\u00f1o", close: '{F1}: cerrar', stick: 'Stick derecho' },
		'fr' => { small: '{F1} : petit', close: '{F1} : fermer', stick: 'Stick droit' },
	}
	# The engine's button of each of the phone's, kept before a game changes them.
	BUTTONS = { 'A' => :C, 'B' => :B, 'X' => :A, 'Y' => :Z, 'L' => :L, 'R' => :R, 'SELECT' => :X, 'START' => :A }
		.map { |phone, name| [phone, Input.const_defined?(name) ? Input.const_get(name) : nil] }.to_h
	ARROWS = %i[UP DOWN LEFT RIGHT].map { |name| Input.const_defined?(name) ? Input.const_get(name) : nil }.compact
	MOUSE = [Input.method(:mouse_x), Input.method(:mouse_y)]

	class << self
		attr_reader :mode

		def off?
			@off ? true : false
		end

		# After every frame of the game. new: F1 was pressed.
		def frame(new)
			look_at_mouse
			new ||= clicked?
			cycle if new
			look = [shown, RetrodexScreen::WIDTH.call, RetrodexScreen::HEIGHT.call, RetrodexControls.keyboard?, RetrodexSpeed.speed, RetrodexFilter.available? && RetrodexFilter.name]
			if look != @look || gone?
				close
				build(*look[0, 3]) if look[0]
				@look = look
			end
			look[0] == :reminder ? fade : light
		rescue Exception => e
			raise if e.is_a?(SystemExit) || e.is_a?(Interrupt) || e.class.name =~ /Reset|Hangup/
			@off = true
			close rescue nil
			System.puts("[Retrodex] keys panel: #{e.class}: #{e.message}") rescue nil
		end

		def cycle
			@mode = { nil => :full, :full => RetrodexControls.keyboard? ? :small : nil, :small => nil }[@mode]
			@until = @mode ? 0 : now + AFTER_MOUSE
		end

		def shown
			@mode = :full if @mode == :small && !RetrodexControls.keyboard?
			@until ||= now + AT_START
			@mode || (now < @until ? :reminder : nil)
		end

		# Runs the block without the panel on the screen.
		def hidden
			view = @view unless gone?
			set(view, :visible=, false) if view
			yield
		ensure
			set(view, :visible=, true) if view && !set(view, :disposed?)
		end

		def close
			things, @things = @things, nil
			@view = @rows = @look = nil
			(things || []).each { |o| o.is_a?(Bitmap) ? o.dispose : set(o, :dispose) unless o.is_a?(Bitmap) ? o.disposed? : set(o, :disposed?) }
		end

		private

		def now
			Process.clock_gettime(Process::CLOCK_MONOTONIC)
		end

		def set(object, name, *args)
			RetrodexKeysPage.set(object, name, *args)
		end

		# A game that starts again throws away every picture, ours too.
		def gone?
			@things ? @things.any? { |o| o.is_a?(Bitmap) ? o.disposed? : set(o, :disposed?) } : false
		end

		def rows
			list = RetrodexKeysPage.rows
			return list.reject { |label, _| label == :speed } unless RetrodexControls.keyboard?
			list += [[:filter, RetrodexFilter.texts[:row]]] if RetrodexFilter.available?
			list += [[:full, RetrodexFullScreen.text]] if RetrodexFullScreen.available?
			# "(here: arrows)" is true only on the page.
			list.map { |label, text| [label, label == :speed ? text.sub(/ \(.*\)/, '') : text] }
		end

		def words(kind)
			RetrodexKeysPage.words(NEXT[RetrodexControls.lang][kind])
		end

		def build(kind, w, h)
			@zoom = [w / 512.0, h / 384.0].min
			@things = []
			@view = keep(RetrodexKeysPage.make(Viewport, 0, 0, w, h))
			set(@view, :z=, 999_999)
			return build_reminder(w) if kind == :reminder
			small = kind == :small
			list = rows
			wide, high = RetrodexControls.panel_size(list.length, small)
			place(w, wide, high)
			glass = picture(wide, high, 0)
			glass.fill_rect(0, 0, wide, high, GLASS)
			step = RetrodexControls.panel_step(list.length, small)
			lamp = keep(Bitmap.new(wide - 8, step - 1))
			lamp.fill_rect(0, 0, wide - 8, step - 1, LIT)
			@rows = list.each_with_index.map do |(label, _), i|
				sprite = add(lamp, 4, RetrodexControls::PANEL_TOP[small] + i * step, 1)
				set(sprite, :visible=, false)
				[label, sprite, false]
			end
			RetrodexControls.draw_panel(picture(wide, high, 2), list, small, words(small || !RetrodexControls.keyboard? ? :close : :small))
		end

		def build_reminder(w)
			key = RetrodexControls.keyboard? ? RetrodexKeysPage.words('{F1}') : words(:stick)
			name = RetrodexControls.texts[:title]
			place(w, 164, 30)
			b = picture(164, 30, 0)
			b.fill_rect(0, 0, 164, 30, GLASS)
			RetrodexControls.frame(b, 0, 0, 164, 30, 2, RetrodexControls::MINT)
			cap = RetrodexControls.keyboard? && !RetrodexKeysPage::APPLE ? 34 : 70
			RetrodexControls.pill(b, 6, 5, cap, 20, key, key, RetrodexControls::WHITE, RetrodexControls::DARK, RetrodexControls::CAP)
			RetrodexControls.fit_text(b, cap + 12, 3, 164 - cap - 18, 24, name, RetrodexControls::WHITE, 16)
		end

		# The top right corner: the dialogues are at the bottom.
		def place(w, wide, high)
			@left = w - ((wide + MARGIN) * @zoom).to_i
			@top = (MARGIN * @zoom).to_i
			@size = [wide * @zoom, high * @zoom]
		end

		def picture(w, h, z)
			keep(Bitmap.new(w, h)).tap { |b| @last = add(b, 0, 0, z) }
		end

		def add(bitmap, x, y, z)
			sprite = keep(RetrodexKeysPage.make(Sprite, @view))
			set(sprite, :bitmap=, bitmap)
			set(sprite, :zoom_x=, @zoom)
			set(sprite, :zoom_y=, @zoom)
			set(sprite, :x=, @left + (x * @zoom).to_i)
			set(sprite, :y=, @top + (y * @zoom).to_i)
			set(sprite, :z=, z)
			sprite
		end

		def keep(thing)
			@things.unshift(thing) # sprites go away before what they show
			thing
		end

		def light
			(@rows || []).each do |row|
				down = held?(row[0])
				next if down == row[2]
				set(row[1], :visible=, row[2] = down)
			end
		end

		def held?(label)
			return RetrodexKeysPage::KEY.call(:F) ? true : false if label == :speed
			return RetrodexKeysPage::KEY.call(RetrodexFilter::KEY) ? true : false if label == :filter
			return RetrodexFullScreen.held? if label == :full
			buttons = label == :dpad ? ARROWS : [BUTTONS[label]].compact
			buttons.any? { |b| RETRODEX_NATIVE_PRESS.call(b) }
		end

		def fade
			set(@last, :opacity=, [((@until - now) / FADE * 255).to_i, 255].min.clamp(0, 255))
		end

		def look_at_mouse
			at = MOUSE.map(&:call)
			@until = now + AFTER_MOUSE if @mouse && at != @mouse && !@mode && now + AFTER_MOUSE > @until.to_f
			@mouse = at
		end

		def clicked?
			down = RETRODEX_NATIVE_PRESS.call(Input::MOUSELEFT) ? true : false
			new = down && !@down
			@down = down
			return false unless new && @things
			x, y = @mouse
			return false unless x.between?(@left, @left + @size[0]) && y.between?(@top, @top + @size[1])
			return true unless row_at(y) == :full
			RetrodexFullScreen.turn
			false
		end

		def row_at(y)
			return nil unless @rows && @mode
			small = @mode == :small
			i = ((y - @top) / @zoom - RetrodexControls::PANEL_TOP[small]) / RetrodexControls.panel_step(@rows.length, small)
			i < 0 ? nil : @rows[i.floor]&.first
		end
	end
end
# <<< retrodex-keys-page

# >>> retrodex-filter (tested by modules/retrodex-engine/test/retrodex_filter_test.rb)
# The picture filter (engine/patches/0017) from a computer's keyboard: F3 goes to
# the next one, and says for a moment which it is and what it does. The app gives
# the one chosen before (RETRODEX_FILTER, read by the engine) and the file where
# to keep the new one (RETRODEX_FILTER_FILE), which is also that of the GBA and
# DS games and of the Settings. On a phone the side menu does all this.
module RetrodexFilter
	KEY = :F3
	# "sharp" is not here: a computer's picture is sharp already.
	NAMES = %w[none smooth lcd crt]
	SHORT = { 'none' => '-', 'smooth' => 'xBRZ', 'lcd' => 'LCD', 'crt' => 'CRT' }
	TEXTS = {
		'it' => { row: 'Filtro grafico', 'none' => ['Nessun filtro', "L'immagine del gioco, cos\u00ec com'\u00e8"], 'smooth' => ['Morbido (xBRZ)', 'Arrotonda le scalette, come un disegno'],
		          'lcd' => ['LCD', 'La griglia di una console portatile'], 'crt' => ['CRT', 'Le righe di una vecchia TV'] },
		'en' => { row: 'Picture filter', 'none' => ['No filter', "The game's picture, just as it is"], 'smooth' => ['Smooth (xBRZ)', 'Rounds the jagged edges, like a drawing'],
		          'lcd' => ['LCD', 'The grid of a handheld console'], 'crt' => ['CRT', 'The lines of an old TV'] },
		'es' => { row: "Filtro gr\u00e1fico", 'none' => ["Sin filtro", 'La imagen del juego, tal como es'], 'smooth' => ['Suave (xBRZ)', 'Redondea los bordes, como un dibujo'],
		          'lcd' => ['LCD', "La rejilla de una consola port\u00e1til"], 'crt' => ['CRT', "Las l\u00edneas de una tele antigua"] },
		'fr' => { row: 'Filtre graphique', 'none' => ['Aucun filtre', "L'image du jeu, telle quelle"], 'smooth' => ['Doux (xBRZ)', 'Arrondit les contours, comme un dessin'],
		          'lcd' => ['LCD', "La grille d'une console portable"], 'crt' => ['CRT', "Les lignes d'une vieille t\u00e9l\u00e9"] },
	}
	SHOWN = 2.5
	WIDE = 300
	HIGH = 46

	class << self
		# Only with an engine that has the filters: a new preload runs on older ones.
		def available?
			$RETRODEX_DESKTOP && !@off && Graphics.respond_to?(:retrodex_filter=) ? true : false
		end

		def name
			Graphics.retrodex_filter
		end

		def texts
			TEXTS[RetrodexControls.lang]
		end

		# After every frame of the game.
		def frame
			down = RetrodexKeysPage::KEY.call(KEY) ? true : false
			turn if down && !@down
			@down = down
			close if @things && RetrodexKeysPanel.send(:now) > @until
		rescue Exception => e
			raise if e.is_a?(SystemExit) || e.is_a?(Interrupt) || e.class.name =~ /Reset|Hangup/
			@off = true
			close rescue nil
			System.puts("[Retrodex] filter: #{e.class}: #{e.message}") rescue nil
		end

		def turn
			to = NAMES[(NAMES.index(name).to_i + 1) % NAMES.length]
			Graphics.retrodex_filter = to
			keep(to)
			show(to)
		end

		def keep(to)
			file = ENV['RETRODEX_FILTER_FILE'].to_s
			File.write(file, to) unless file.empty?
		rescue SystemCallError => e
			System.puts("[Retrodex] filter not kept: #{e.message}") rescue nil
		end

		# Its name and what it does, in the top left corner: the keys are at the right.
		def show(to)
			close
			w = RetrodexScreen::WIDTH.call
			zoom = [w / 512.0, RetrodexScreen::HEIGHT.call / 384.0].min
			view = RetrodexKeysPage.make(Viewport, 0, 0, w, RetrodexScreen::HEIGHT.call)
			@things = [view]
			set(view, :z=, 999_999)
			b = Bitmap.new(WIDE, HIGH)
			@things.unshift(b)
			b.fill_rect(0, 0, WIDE, HIGH, RetrodexKeysPanel::GLASS)
			RetrodexControls.frame(b, 0, 0, WIDE, HIGH, 2, RetrodexControls::MINT)
			title, note = texts[to]
			RetrodexControls.fit_text(b, 10, 3, WIDE - 20, 22, title, RetrodexControls::MINT, 18)
			RetrodexControls.fit_text(b, 10, 23, WIDE - 20, 20, note, RetrodexControls::WHITE, 14)
			sprite = RetrodexKeysPage.make(Sprite, view)
			@things.unshift(sprite)
			set(sprite, :bitmap=, b)
			set(sprite, :zoom_x=, zoom)
			set(sprite, :zoom_y=, zoom)
			set(sprite, :x=, (RetrodexKeysPanel::MARGIN * zoom).to_i)
			set(sprite, :y=, (RetrodexKeysPanel::MARGIN * zoom).to_i)
			@until = RetrodexKeysPanel.send(:now) + SHOWN
		end

		# A game that starts again has thrown them away itself.
		def close
			things, @things = @things, nil
			(things || []).each do |o|
				if o.is_a?(Bitmap)
					o.dispose unless o.disposed?
				else
					set(o, :dispose) unless set(o, :disposed?)
				end
			end
		end

		# Not in the pictures that the game takes of the screen.
		def hidden
			view = @things && @things.last
			view = nil if view && set(view, :disposed?)
			set(view, :visible=, false) if view
			yield
		ensure
			set(view, :visible=, true) if view
		end

		def set(object, name, *args)
			RetrodexKeysPage.set(object, name, *args)
		end

		def run
			return unless available?
			class << Graphics
				alias_method(:retrodex_update_before_filter, :update)
				def update
					retrodex_update_before_filter
					RetrodexFilter.frame
				end

				alias_method(:retrodex_snap_before_filter, :snap_to_bitmap)
				def snap_to_bitmap(*args)
					RetrodexFilter.hidden { retrodex_snap_before_filter(*args) }
				end
			end
		rescue Exception => e
			@off = true
			System.puts("[Retrodex] filter not ready: #{e.class}: #{e.message}") rescue nil
		end
	end
end
# <<< retrodex-filter

# >>> retrodex-full-screen (tested by modules/retrodex-engine/test/retrodex_full_screen_test.rb)
# The full screen on a computer: F11, as in the GBA and DS games, or a click on
# its row of the panel. The engine has only the left Alt with the big Enter, and
# takes that press for itself; here also the right Alt and the numbers' Enter.
# On a Mac F11 belongs to the system, so there the texts say Alt.
module RetrodexFullScreen
	KEY = :F11
	ALTS = %i[LALT RALT]
	ENTERS = %i[RETURN KP_ENTER]
	TEXT = { 'it' => 'Schermo intero', 'en' => 'Full screen', 'es' => 'Pantalla completa', 'fr' => "Plein \u00e9cran" }
	ALT_ENTER = { 'it' => 'Alt + Invio', 'en' => 'Alt + Enter', 'es' => 'Alt + Intro', 'fr' => "Alt + Entr\u00e9e" }
	# The engine's own, kept before a game puts something else there.
	NOW, SET = %i[fullscreen fullscreen=].map { |n| Graphics.respond_to?(n) ? Graphics.method(n) : nil }

	class << self
		def available?
			$RETRODEX_DESKTOP && !@off && SET ? true : false
		end

		def text
			TEXT[RetrodexControls.lang]
		end

		def key
			RetrodexKeysPage::APPLE ? ALT_ENTER[RetrodexControls.lang] : 'F11'
		end

		def held?
			any?([KEY]) || (any?(ALTS) && any?(ENTERS))
		end

		def turn
			SET.call(!NOW.call)
		end

		# After every frame, of the game or of the page of the keys. The Enter must
		# come after the Alt: with the other order the engine sees it as well.
		def frame
			return unless available?
			alt = any?(ALTS)
			enter = any?(ENTERS)
			f11 = any?([KEY])
			turn if (f11 && !@f11) || (alt && @alt && enter && !@enter)
			@alt, @enter, @f11 = alt, enter, f11
		rescue Exception => e
			raise if e.is_a?(SystemExit) || e.is_a?(Interrupt) || e.class.name =~ /Reset|Hangup/
			@off = true
			System.puts("[Retrodex] full screen: #{e.class}: #{e.message}") rescue nil
		end

		def run
			return unless available?
			class << Graphics
				alias_method(:retrodex_update_before_full_screen, :update)
				def update
					retrodex_update_before_full_screen
					RetrodexFullScreen.frame
				end
			end
		end

		private

		def any?(keys)
			keys.any? { |k| RetrodexKeysPage::KEY.call(k) }
		end
	end
end
# <<< retrodex-full-screen

# >>> retrodex-speed-log (tested by modules/retrodex-engine/test/retrodex_speed_log_test.rb)
# How fast the game really runs, in the log that "Report a problem" sends: a
# test computer cannot tell for a player's phone. At most a line a minute, and
# only while the game is slower than it should be, or when single frames come
# late (seen as a jerk), with how many of them had Ruby freeing memory.

# The same for the whole session, on phones and tablets: how many frames in how
# much time, and how many came late. Once a minute it goes in a small file among
# the reports, which the app sends without anything that tells whose it is
# (src/lib/speed-report.ts). Without $RETRODEX_SPEED_REPORT, which the app
# leaves out when the player turned this off, nothing is written.
module RetrodexSpeedReport
	EVERY = 60.0
	# Loading the game is not playing it.
	WARM = 10.0
	# A picture that stands still this long is a stall; for longer than AWAY the
	# app was in the background.
	STALL = 0.25
	AWAY = 10.0
	# Files of earlier sessions kept for a phone without network.
	KEPT = 4
	NONE = { frames: 0, seconds: 0.0, walk_frames: 0, walk_seconds: 0.0, battle_frames: 0, battle_seconds: 0.0, late: 0, stalls: 0 }.freeze
	@on = !$RETRODEX_SPEED_REPORT.to_s.empty?
	@all = NONE.dup
	@warm = @since = 0.0

	def self.frame(time, doing)
		return if !@on || time > AWAY
		return @warm += [time, STALL].min if @warm < WARM
		all = @all
		if time >= STALL
			all[:stalls] += 1
		elsif time > 2.5 / Graphics.frame_rate
			all[:late] += 1
		end
		all[:frames] += 1
		all[:seconds] += time
		if doing == :battle
			all[:battle_frames] += 1
			all[:battle_seconds] += time
		elsif doing == :walking
			all[:walk_frames] += 1
			all[:walk_seconds] += time
		end
		@since += time
		save if @since >= EVERY
	end

	def self.save
		@since = 0.0
		@file ||= start
		# Sent by the app while the game goes on: from there on it is another one.
		@saved.each { |k, n| @all[k] -= n } if @saved && !File.exist?(@file)
		values = @all.map { |k, n| "\"#{k}\":#{n.round(1)}" }.join(',')
		part = "#{@file}.part"
		File.open(part, 'wb') { |f| f.write("{\"kind\":\"speed\",\"game\":\"#{$RETRODEX_SPEED_REPORT}\",\"target\":#{Graphics.frame_rate},#{values}}") }
		File.rename(part, @file)
		@saved = @all.dup
	rescue StandardError => e
		@on = false
		System.puts("[Retrodex] speed not saved: #{e.class}: #{e.message}") rescue nil
	end

	def self.start
		dir = File.join(File.dirname(ENV['RETRODEX_PRELOAD'].to_s), 'reports')
		Dir.mkdir(dir) unless File.directory?(dir)
		old = Dir.entries(dir).grep(/\Aspeed-.*\.json\z/).sort
		old[0...-KEPT].each { |name| File.delete(File.join(dir, name)) } if old.size > KEPT
		File.join(dir, "speed-#{(Time.now.to_f * 1000).to_i}.json")
	end
end

# Xenoverse on a Pixel 5 goes back to the Library after battles, at any speed,
# and Android tells the app nothing (reports 261, 263, 268; 120 battles here
# never closed). So, only in that game and only on Android, a note is kept from
# the start of a battle to 15 seconds after it: how much memory there is, what
# the game was doing, and which script called exit if one did. The note goes
# away when all is well or the player leaves; one still there at the next start
# is sent as an error report.
module RetrodexAfterBattle
	KEEP = 15.0
	EVERY = 0.5

	def self.run(dir = File.join(File.dirname(ENV['RETRODEX_PRELOAD'].to_s), 'reports'))
		return unless RUBY_PLATFORM =~ /android/ && RetrodexControls.game_title =~ /\AXenoverse/i
		start(dir)
	end

	def self.start(dir)
		Dir.mkdir(dir) unless File.directory?(dir)
		@file = File.join(dir, '.after-battle')
		report(dir) if File.file?(@file)
		@stage = nil
		Object.prepend(Exit)
		at_exit { left($!) }
		@on = true
	rescue StandardError => e
		System.puts("[Retrodex] after-battle note not ready: #{e.class}: #{e.message}") rescue nil
	end

	# exit in the game's scripts, Kernel's or its own.
	module Exit
		private

		def exit(*args)
			RetrodexAfterBattle.closing(caller(1, 6))
			super
		end
	end

	def self.battle(on)
		return unless @on
		@stage = on ? 'in battle' : 'battle over'
		@since = RetrodexSpeedLog.now
		note
	end

	def self.frame(now)
		return if @stage.nil? || now - @noted < EVERY
		return forget if @stage == 'battle over' && now - @since > KEEP
		note
	end

	def self.closing(from)
		return if @stage.nil?
		@closing = from
		note
	end

	# The Ruby of the game ends in order: the player left, unless the game asked.
	def self.left(why)
		return if @stage.nil? || @closing
		# The engine ends the scripts with a SystemExit that says " ".
		return forget if why.nil? || (why.is_a?(SystemExit) && why.message.strip.empty?)
		closing(["#{why.class}: #{why.message}"] + why.backtrace.to_a.first(6))
	end

	def self.forget
		@stage = nil
		File.delete(@file) if File.file?(@file)
	end

	def self.note
		@noted = RetrodexSpeedLog.now
		scene = $scene.class.name
		lines = ["#{Time.now.strftime('%H:%M:%S')} #{@stage} for #{(@noted - @since).round(1)} s, scene #{scene}, speed #{RetrodexSpeed.speed}x", memory]
		lines += ['exit called:'] + @closing if @closing
		part = "#{@file}.part"
		File.open(part, 'wb') { |f| f.write(lines.join("\n")) }
		File.rename(part, @file)
	rescue StandardError => e
		@on = false
		@stage = nil
		System.puts("[Retrodex] after-battle note stopped: #{e.class}: #{e.message}") rescue nil
	end

	def self.memory
		own = File.read('/proc/self/status')[/VmRSS:\s*(\d+)/, 1].to_i / 1024
		swap = File.read('/proc/self/status')[/VmSwap:\s*(\d+)/, 1].to_i / 1024
		free = File.read('/proc/meminfo')[/MemAvailable:\s*(\d+)/, 1].to_i / 1024 rescue 0
		"memory #{own} MB, swapped #{swap} MB, free on the phone #{free} MB, objects #{GC.stat(:heap_live_slots)}"
	rescue StandardError
		'memory not known'
	end

	def self.report(dir)
		text = File.binread(@file).force_encoding(Encoding::UTF_8).scrub('?')
		File.delete(@file)
		how = text.include?("\nexit called:") ? 'the game closed itself' : 'the game was closed without a word'
		json = { kind: 'native', message: "After a battle #{how}", game_path: Dir.pwd, log_tail: text }.map { |k, v| "\"#{k}\":#{quote(v)}" }.join(',')
		name = File.join(dir, "#{(Time.now.to_f * 1000).to_i}-battle")
		File.open("#{name}.part", 'wb') { |f| f.write("{#{json}}") }
		File.rename("#{name}.part", "#{name}.json")
	end

	def self.quote(text)
		'"' + text.to_s.gsub(/["\\]/) { |c| "\\#{c}" }.gsub(/[\u0000-\u001f]/) { |c| format('\\u%04x', c.ord) } + '"'
	end
end

module RetrodexSpeedLog
	EVERY = 60.0
	# Longer than this between two frames: the app was away, or a loading.
	PAUSE = 0.5
	@frames = 0
	@time = @scripts = 0.0
	@late = @late_gc = 0
	@longest = @longest_gc = 0.0
	# Walking and battles are noted sooner, also when all is well: that is where
	# jerks are seen, and a report about them is sent after a few steps or turns.
	NOTED = { walking: 300, battle: 600 }
	TIMES = 3
	@times = Hash.new(0)
	@parts = {}

	module Battle
		def pbStartBattle(*args, **more)
			RetrodexSpeedLog.battle = true
			super
		ensure
			RetrodexSpeedLog.battle = false
		end
	end

	class << self
		def battle=(on)
			@battle = on
			RetrodexAfterBattle.battle(on)
		end

		# The engine drew other frames by itself (a fade, a film): the time since
		# the last one that the game asked for says nothing.
		def restart
			@last = nil
		end
	end

	def self.doing
		return :battle if @battle
		return unless defined?(Scene_Map) && $scene.is_a?(Scene_Map)
		unless @watching
			# On the map all scripts that change the class are in.
			@watching = true
			klass = %w[PokeBattle_Battle Battle].find { |n| Object.const_defined?(n) && Object.const_get(n).method_defined?(:pbStartBattle) }
			Object.const_get(klass).prepend(Battle) if klass
		end
		:walking if $game_player && $game_player.moving?
	rescue StandardError
		nil
	end

	def self.note(what, whole, scripts)
		return if what.nil? || @times[what] >= TIMES
		w = (@parts[what] ||= { frames: 0, time: 0.0, scripts: 0.0, late: 0, by_scripts: 0, most_scripts: 0.0, most_engine: 0.0 })
		w[:frames] += 1
		w[:time] += whole
		w[:scripts] += scripts
		w[:most_scripts] = [w[:most_scripts], scripts].max
		w[:most_engine] = [w[:most_engine], whole - scripts].max
		if whole > 1.5 / Graphics.frame_rate
			w[:late] += 1
			w[:by_scripts] += 1 if scripts > 1.0 / Graphics.frame_rate
		end
		return if w[:frames] < NOTED[what]
		@times[what] += 1
		@parts.delete(what)
		System.puts(format('[Retrodex] %s: %.0f of %d frames per second, scripts %.1f ms a frame (most %.0f, engine %.0f); %d of %d late, %d by the scripts',
			what, w[:frames] / w[:time], Graphics.frame_rate, w[:scripts] / w[:frames] * 1000, w[:most_scripts] * 1000, w[:most_engine] * 1000, w[:late], w[:frames], w[:by_scripts]))
	end

	# Seconds Ruby has spent freeing memory (Ruby 3.1 and later).
	def self.gc_time
		GC.stat(:time) / 1000.0
	rescue ArgumentError
		0.0
	end

	def self.now
		Process.clock_gettime(Process::CLOCK_MONOTONIC)
	end

	# from, to: when the engine started and finished this frame.
	def self.frame(from, to)
		last, @last = @last, to
		gc_last, @gc_last = @gc_last, gc_time
		RetrodexAfterBattle.frame(to)
		return if last.nil?
		what = doing # at any speed: here battles begin to be seen
		return if RetrodexSpeed.speed > 1 # more frames than it draws
		RetrodexSpeedReport.frame(to - last, what)
		return if to - last > PAUSE
		@frames += 1
		@time += to - last
		@scripts += from - last
		note(what, to - last, from - last)
		if to - last > 2.5 / Graphics.frame_rate
			gc = @gc_last - gc_last.to_f
			@late += 1
			@late_gc += 1 if gc > 0.01
			@longest = [@longest, to - last].max
			@longest_gc = [@longest_gc, gc].max
		end
		return if @time < EVERY
		fps = @frames / @time
		want = Graphics.frame_rate
		if fps < want * 0.9
			System.puts(format('[Retrodex] slow: %.0f of %d frames per second, scripts %.1f ms a frame', fps, want, @scripts / @frames * 1000))
		end
		if @late >= 3
			System.puts(format('[Retrodex] late frames: %d in a minute, the longest %.0f ms; %d while Ruby freed memory, to %.0f ms', @late, @longest * 1000, @late_gc, @longest_gc * 1000))
		end
		@frames = @late = @late_gc = 0
		@time = @scripts = @longest = @longest_gc = 0.0
	end

	# An alias, not a prepended module: games wrap Graphics.update the same way,
	# and over a prepended one theirs would call itself for ever.
	def self.run
		class << Graphics
			alias_method :retrodex_update_before_speed_log, :update
			def update(*args)
				from = RetrodexSpeedLog.now
				done = retrodex_update_before_speed_log(*args)
				RetrodexSpeedLog.frame(from, RetrodexSpeedLog.now)
				done
			end

			%i[transition wait fadeout fadein play_movie].each do |name|
				next unless method_defined?(name)
				old = :"retrodex_#{name}_before_speed_log"
				alias_method old, name
				define_method(name) do |*args|
					done = send(old, *args)
					RetrodexSpeedLog.restart
					done
				end
			end
		end
	rescue Exception => e
		System.puts("[Retrodex] speed not measured: #{e.class}: #{e.message}") rescue nil
	end
end
# <<< retrodex-speed-log

# >>> retrodex-far-sprites (tested by modules/retrodex-engine/test/retrodex_far_sprites_test.rb)
# Pokemon Essentials updates the picture of every character of the map on every
# frame, also of the ones nobody can see: on the big maps of Xenoverse and
# Re:Union that was half the time of the scripts, and on an iPad single frames
# came late while walking (measured with "walk" in engine/ios/test/compat/ingame).
# A character far off the screen keeps its picture as it is until it comes near.
module RetrodexFarSprites
	# Pixels around the screen, besides the size of the picture: shadows,
	# reflections and what else a game puts next to a character.
	MARGIN = 128

	module Picture
		def self.on
			module_eval do
				def update
					# Once more after it has left, so that it waits where nobody sees it.
					far = RetrodexFarSprites.far?(self)
					return if far && @retrodex_far
					@retrodex_far = far
					super
				end
			end
		end
	end

	# After F12 the scripts write the class again in the same Ruby, and a plugin
	# that keeps "update" under another name would find this module's (Marin's
	# Footprints: Pokemon Flame and Ice closed as the map came back). When the
	# game's own is written again the module steps aside until the next map.
	module Again
		def method_added(name)
			super
			RetrodexFarSprites.step_aside if name == :update
		end
	end

	def self.step_aside
		return unless Picture.method_defined?(:update)
		Picture.send(:remove_method, :update)
		@installed = false
	end

	def self.far?(sprite)
		return false if @off
		char = sprite.character
		return false unless char.is_a?(Game_Event)
		# An animation has its sounds, and an end that the event may wait for.
		return false if char.animation_id != 0 || sprite.effect?
		# Another picture may be larger than this one.
		name = char.character_name
		if name != sprite.instance_variable_get(:@retrodex_far_name)
			sprite.instance_variable_set(:@retrodex_far_name, name)
			return false
		end
		view = sprite.viewport
		rect = sprite.src_rect
		x = char.screen_x - (view ? view.ox : 0)
		w = rect.width * sprite.zoom_x + MARGIN
		return true if x < -w || x > Graphics.width + w
		y = char.screen_y - (view ? view.oy : 0)
		y < -MARGIN || y > Graphics.height + rect.height * sprite.zoom_y + MARGIN
	rescue StandardError => e
		# A game made differently: as it was, from now on.
		@off = true
		System.puts("[Retrodex] far characters updated too: #{e.class}: #{e.message}") rescue nil
		false
	end

	# In front of the game's own class, on the map: every script that changes it
	# is in by then. An alias made over this module would call itself for ever.
	def self.install
		@installed = true
		klass = Object.const_get(:Sprite_Character)
		return unless defined?(Game_Event) && klass.method_defined?(:update) && klass.method_defined?(:character) && klass.method_defined?(:effect?)
		Picture.on
		klass.prepend(Picture)
		klass.extend(Again)
	end

	def self.frame
		return if @installed || !defined?(Scene_Map) || !defined?(Sprite_Character)
		install if $scene.is_a?(Scene_Map)
	rescue StandardError
		@installed = true
	end

	def self.run
		class << Graphics
			alias_method :retrodex_update_before_far_sprites, :update
			def update(*args)
				RetrodexFarSprites.frame
				retrodex_update_before_far_sprites(*args)
			end
		end
	end
end
# <<< retrodex-far-sprites
# >>> retrodex-quiet-events (tested by modules/retrodex-engine/test/retrodex_quiet_events_test.rb)
# Klein's overworld shadows and Essentials' reflections on water are updated on
# every frame for every event of the map, also for the ones far off the screen
# that the game itself no longer moves on the screen: on Sevii's routes (97
# events) about a hundred of each a frame, with a copy of the event's whole list
# of commands each time to look for a "NoShadow" comment (report 222, a slow
# phone at 26 pictures a second while walking). A shadow or a reflection of an
# event far off the screen now waits where nobody sees it, as the event's own
# picture does (retrodex-far-sprites), and the comment is looked for without
# copying the list.
module RetrodexQuietEvents
	# Pixels around the screen besides the size of the picture: as for the
	# characters' own pictures.
	MARGIN = 128

	module Follow
		def self.on
			module_eval do
				def update(*args)
					# Once more after it has left, so that it waits where nobody sees it.
					far = RetrodexQuietEvents.far?(@rsprite, @event)
					return if far && @retrodex_far
					@retrodex_far = far
					super
				end
			end
		end
	end

	# Aside while the scripts run again after F12 (see retrodex-far-sprites).
	module Again
		def method_added(name)
			super
			RetrodexQuietEvents.step_aside if name == :update
		end
	end

	def self.step_aside
		return unless Follow.method_defined?(:update)
		Follow.send(:remove_method, :update)
		@installed = false
	end

	def self.far?(sprite, char)
		return false if @off || !char.is_a?(Game_Event) || sprite.nil? || sprite.disposed?
		# Events that the game moves and draws wherever they are.
		return false if char.trigger == 3 || char.trigger == 4 || char.instance_variable_get(:@always_on_top)
		return false if char.animation_id != 0
		view = sprite.viewport
		rect = sprite.src_rect
		x = char.screen_x - (view ? view.ox : 0)
		w = rect.width * sprite.zoom_x + MARGIN
		return true if x < -w || x > Graphics.width + w
		y = char.screen_y - (view ? view.oy : 0)
		y < -MARGIN || y > Graphics.height + rect.height * sprite.zoom_y + MARGIN
	rescue StandardError => e
		# A game made differently: as it was, from now on.
		@off = true
		System.puts("[Retrodex] far shadows updated too: #{e.class}: #{e.message.to_s[0, 160]}") rescue nil
		false
	end

	# The classes are told by their shape: the picture they follow and its event.
	def self.follower?(klass)
		klass.method_defined?(:update) && klass.private_method_defined?(:initialize) &&
			klass.instance_method(:initialize).parameters[0, 2].map { |p| p[1] } == %i[sprite event]
	end

	def self.install
		@installed = true
		return unless defined?(Game_Event) && Game_Event.method_defined?(:screen_x)
		%i[ShadowSprite ReflectedSprite].each do |name|
			next unless Object.const_defined?(name)
			klass = Object.const_get(name)
			next unless klass.is_a?(Class) && follower?(klass)
			Follow.on
			klass.prepend(Follow)
			klass.extend(Again)
		end
	end

	def self.frame
		return if @installed || !defined?(Scene_Map)
		install if $scene.is_a?(Scene_Map)
	rescue StandardError
		@installed = true
	end

	# Essentials' pbEventCommentInput copied the event's list (`list = *...`)
	# on each call, many times a frame. The same list, not a copy: the same answers.
	COMMENT = /(^def pbEventCommentInput\(\*args\)\r?\n(?:[ \t]*parameters = \[\][ \t]*\r?\n)?[ \t]*)list = \*args\[0\]\.list(?=[ \t]*(?:#[^\n]*)?\r?$)/

	def self.list(owner)
		list = owner.list
		list.is_a?(Array) ? list : [*list]
	end

	def self.fix(src)
		return nil if !src.is_a?(String) || !src.include?('def pbEventCommentInput')
		out = src.sub(COMMENT) { "#{$1}list = RetrodexQuietEvents.list(args[0])" }
		out == src ? nil : out
	end

	def self.run
		class << Graphics
			alias_method :retrodex_update_before_quiet_events, :update
			def update(*args)
				RetrodexQuietEvents.frame
				retrodex_update_before_quiet_events(*args)
			end
		end
	end
end
# <<< retrodex-quiet-events

# >>> retrodex-file-char (tested by modules/retrodex-engine/test/retrodex_file_char_test.rb)
# Essentials 16 and 17 look for each picture with five endings, and for each
# one ask three times whether a file is there by opening it: a missing one
# was an error raised and caught, three times. Characters were looked for so
# whenever a map near the player was made (Sevii: 55 searches, a third of the
# time spent making its characters). A picture or sound of the game that is
# not there now says so at once, from what the file names know of its folders
# (asked again when a file is written, renamed or deleted); one that is there
# is read as before, and so is any other file and any game in an archive. A
# folder ("Graphics/Characters", what an event with no picture asks for) was
# never a file: nil as before.
module RetrodexFileChar
	HEAD = /^(def pbGetFileChar\(file\)\r?\n([ \t]*)file=canonicalize\(file\)\r?\n)(?=[ \t]*if !\(safeExists\?\("\.\/Game\.rgssad"\) \|\| safeExists\?\("\.\/Game\.rgss2a"\)\)\r?$)/

	OWN = /\A(?:\.\/)?(?:Graphics|Audio)\//i

	def self.missing?(file)
		return false if File.exist?('Game.rgssad') || File.exist?('Game.rgss2a')
		return true if file.empty? || file.end_with?('/')
		return false unless OWN.match?(file)
		!File.exist?(file) || File.directory?(file)
	rescue StandardError
		false
	end

	def self.fix(src)
		return nil if !src.is_a?(String) || src.include?('RetrodexFileChar')
		fixed = src.sub(HEAD) { "#{$1}#{$2}return nil if RetrodexFileChar.missing?(file)\n" }
		fixed.equal?(src) || fixed == src ? nil : fixed
	end
end
# <<< retrodex-file-char

# >>> retrodex-offline (tested by modules/retrodex-engine/test/retrodex_offline_test.rb)
# Without a network the engine's HTTPLite raises MKXPError, which is not a
# StandardError: the plain "rescue" that the games have around their requests
# does not catch it, and GS Vitro closed itself before the title. The same
# failure is now an error that "rescue" catches, and "rescue MKXPError" too.
#
# The engine also makes the answer's Hash and Strings without holding Ruby's
# lock. In a Thread of the game, with the game going on, that closed the game
# at every answer (report 259: Pokemon Orre looks for its own new version so).
# Until an engine says that it holds the lock (HTTPLite::LOCKED), a request
# from such a Thread gets no answer, as without a network, and our own thread
# (RetrodexStalls) is ended before the others.
module RetrodexOffline
	class NoAnswer < StandardError; end

	def self.alone
		return if ::HTTPLite.const_defined?(:LOCKED)
		unless Thread.current == Thread.main
			System.puts('[Retrodex] online request in the background: not made')
			raise NoAnswer, 'no online requests in the background'
		end
		RetrodexStalls.rest if defined?(RetrodexStalls)
	end

	module Requests
		%i[get post post_body].each do |name|
			define_method(name) do |*args|
				RetrodexOffline.alone
				super(*args)
			rescue MKXPError => e
				raise if e.is_a?(NoAnswer)
				System.puts('[Retrodex] online request without an answer')
				raise NoAnswer, e.message
			end
		end
	end

	module Known
		def ===(error)
			super || (equal?(::MKXPError) && error.is_a?(NoAnswer))
		end
	end

	def self.run
		return unless defined?(::HTTPLite) && defined?(::MKXPError)
		::MKXPError.singleton_class.prepend(Known)
		::HTTPLite.singleton_class.prepend(Requests)
	end
end
# <<< retrodex-offline

# >>> retrodex-stalls (tested by modules/retrodex-engine/test/retrodex_stalls_test.rb)
# The picture standing still for a moment, say as a battle begins: which of the
# game's methods were running goes in the log that "Report a problem" sends. On
# a computer the same moment can be too short to notice.
module RetrodexStalls
	AFTER = 0.25 # seconds without a new picture
	EVERY = 0.03
	LINES = 12 # in the log, for one run of the game
	@seen = nil
	@lines = 0

	def self.now
		Process.clock_gettime(Process::CLOCK_MONOTONIC)
	end

	# Who asks for a picture: the game's main thread.
	def self.frame
		return if @lines >= LINES
		last, @last = @last, now
		seen, @seen = @seen, nil
		tell(@last - last, seen) if last && seen && !seen.empty?
		watch(Thread.current) unless @watcher && @watcher.alive?
	rescue StandardError
		@lines = LINES
	end

	def self.watch(main)
		@watcher = Thread.new do
			Thread.current.report_on_exception = false
			loop do
				still = now - @last
				# The game was closed, or waits in the background.
				break if still > 20 || @lines >= LINES
				if still < AFTER
					sleep AFTER - still + 0.01
				else
					at = main.backtrace(0, 16)
					break unless at
					seen = (@seen ||= Hash.new(0))
					seen[where(at)] += 1
					sleep EVERY
				end
			end
		end
	end

	# Ends the thread; the next picture starts it again.
	def self.rest
		return unless @watcher && @watcher != Thread.current
		@watcher.kill.join
		@watcher = nil
	end

	# The innermost method, and the two of the game's own that led to it.
	# [0, 3] and not first(3): GS Vitro and This Gym of Mine write Array#first
	# again without a number.
	def self.where(at)
		at = at.reject { |l| l.include?('RetrodexStalls') }
		names = at.map { |l| l =~ /([^\/]*):(\d+):in [`'](.*)'/ ? [$1, $2, $3] : [l, '', ''] }
		inner = names.first or return '?'
		# A built-in method stands at the line that calls it.
		own = names.reject { |n| n[0].start_with?('<internal') }.chunk_while { |a, b| a[0, 2] == b[0, 2] }.map(&:last)
		own = own.uniq { |file, _, method| [file, method.sub(/\Ablock .*in /, '')] }[0, 3].map { |file, line, method| "#{file}:#{line} #{method}" }
		own.unshift(inner[2]) unless own.first.to_s.end_with?(" #{inner[2]}")
		own.join(' < ')
	end

	def self.tell(seconds, seen)
		return if seconds < AFTER
		@lines += 1
		all = seen.values.sum
		most = seen.sort_by { |_, n| -n }[0, 4].map { |at, n| format('%d%% %s', 100 * n / all, at) }
		System.puts(format('[Retrodex] picture still for %.1f s: %s', seconds, most.join('; ')))
	end

	def self.run
		class << Graphics
			alias_method :retrodex_update_before_stalls, :update
			def update(*args)
				RetrodexStalls.frame
				retrodex_update_before_stalls(*args)
			end
		end
	end
end
# <<< retrodex-stalls

# >>> retrodex-stuck (tested by modules/retrodex-engine/test/retrodex_stuck_test.rb)
# A game that stops for good on a computer: the player closes the window, and
# the log has to say where it stood (report 266).
# - What the game itself writes waited in Ruby until there were 8 KB of it, and
#   was lost with the program: the last line of the log could be minutes old.
#   Now each line goes out at once.
# - retrodex-stalls speaks when the next picture comes. Here there is none, so a
#   thread of its own tells which of the game's methods is running.
module RetrodexStuck
	AFTER = [5, 30, 120] # seconds without a new picture
	LINES = 6 # in the log, for one run of the game
	DEPTH = 12
	@pictures = 0

	def self.picture
		@pictures += 1
	end

	# Counts its own seconds: a computer that slept is not a game that stopped.
	def self.watch(main, second = 1)
		Thread.new do
			Thread.current.report_on_exception = false
			lines = still = 0
			seen = nil
			while lines < LINES && main.alive?
				sleep second
				still = seen == @pictures ? still + 1 : 0
				seen = @pictures
				next unless AFTER.include?(still)
				lines += 1
				tell(still, main.backtrace(0, DEPTH) || [])
			end
		end
	end

	def self.tell(seconds, at)
		at = at.map { |l| l =~ /([^\/]*:\d+):in [`'](.*)'/ ? "#{$1} #{$2}" : l }
		System.puts("[Retrodex] no new picture for #{seconds} s, the game is at: #{at.join(' < ')}")
	end

	def self.run
		STDOUT.sync = true
		class << Graphics
			alias_method :retrodex_update_before_stuck, :update
			def update(*args)
				RetrodexStuck.picture
				retrodex_update_before_stuck(*args)
			end
		end
		watch(Thread.current)
	rescue StandardError => e
		System.puts("[Retrodex] stuck games not watched: #{e.class}: #{e.message}") rescue nil
	end
end
# <<< retrodex-stuck

# >>> retrodex-mouse-window (tested by modules/retrodex-engine/test/retrodex_mouse_window_test.rb)
# Essentials 19.1 asks System.mouse_in_window, the name this had in the engine
# of its time: here it is Input.mouse_in_window. A game that looks at the mouse
# from the start (the Easy Mouse System plugin: Pokemon Flame and Pokemon Ice)
# closed on its first page, the choice of the language.
module RetrodexMouseWindow
	NAMES = %i[mouse_in_window mouse_in_window?]

	def self.install(system, input)
		NAMES.each do |name|
			next if system.respond_to?(name)
			own = NAMES.find { |n| input.respond_to?(n) }
			system.define_singleton_method(name) { own ? input.send(own) : false }
		end
	end
end
RetrodexMouseWindow.install(System, Input) if defined?(System) && defined?(Input)
# <<< retrodex-mouse-window

# >>> retrodex-old-names (tested by modules/retrodex-engine/test/retrodex_old_names_test.rb)
# After F12 the scripts run again in the same Ruby. One that keeps the engine's
# method under another name and writes its own in its place ("alias
# mkxp_draw_text draw_text", then "def draw_text") kept its own the second
# time, which then called itself for ever: Opalo closed at the load screen with
# "stack level too deep". The second time the first name now stays as it is.
# Only for the engine's classes, and only where the script does not look
# already whether it has been there.
module RetrodexOldNames
	ENGINE = /\A(?:Bitmap|Sprite|Viewport|Plane|Window|Tilemap|Font|Graphics|Input|Audio)\z/
	LINE = /\A([ \t]*)(alias[ \t]+:?([\w?!=]+)[ \t]+:?([\w?!=]+)|alias_method[ \t]*\(?[ \t]*:([\w?!=]+)[ \t]*,[ \t]*:([\w?!=]+)[ \t]*\)?)([ \t]*(?:#.*)?\r?\n?)\z/

	# A script that looks, but in the wrong place: "initialize" is private, its
	# second name too, and method_defined? only knows the others. Luka's
	# Scripting Utilities do it with Color: Pokemon Flame and Ice closed after F12.
	GUARD = /\A([ \t]*alias[ \t]+:?(\w+)[ \t]+:?initialize[ \t]+unless[ \t]+)(?:self\.)?method_defined\?[ \t]*\(?[ \t]*:\2[ \t]*\)?([ \t]*(?:#.*)?\r?\n?)\z/

	# True from the second time the same line runs.
	def self.done?(key)
		@done ||= {}
		return true if @done[key]
		@done[key] = true
		false
	end

	# The class around a line, by the indentation; nil if the script asks
	# something first ("unless defined?") or the class is not the engine's.
	def self.engine_class(lines, at)
		width = lines[at][/\A[ \t]*/].size
		found = nil
		(at - 1).downto(0) do |i|
			line = lines[i]
			next if line.strip.empty? || line.lstrip.start_with?('#')
			w = line[/\A[ \t]*/].size
			next if w >= width
			width = w
			return if line =~ /\bunless\b|\bif[ \t]*!|method_defined|defined\?/
			name = line[/\A[ \t]*(?:class|module)[ \t]+(?:<<[ \t]*)?(\w+)/, 1]
			next if found || name.nil? || name == 'self'
			return unless ENGINE.match?(name)
			found = name
		end
		found
	end

	def self.fix(src)
		return unless src.is_a?(String) && src.include?('alias') && !src.include?('RetrodexOldNames')
		require 'zlib' unless defined?(Zlib)
		lines = src.lines
		found = false
		id = nil
		lines.each_index do |i|
			if (g = GUARD.match(lines[i]))
				lines[i] = "#{g[1]}(method_defined?(:#{g[2]}) || private_method_defined?(:#{g[2]}))#{g[3]}"
				found = true
				next
			end
			m = LINE.match(lines[i]) or next
			old = m[4] || m[6]
			next unless engine_class(lines, i)
			next unless src.match?(/^[ \t]*def[ \t]+(?:self\.)?#{Regexp.escape(old)}(?![\w?!=])/)
			id ||= Zlib.crc32(src)
			found = true
			lines[i] = "#{m[1]}#{m[2]} unless RetrodexOldNames.done?('#{id}:#{i}')#{m[7]}"
		end
		found ? lines.join : nil
	end
end
# <<< retrodex-old-names

module RetrodexAfterError
	def self.title?
		now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
		last = $retrodex_error_at
		$retrodex_error_at = now
		last.nil? || now - last > 60
	end
end

RetrodexUsing.run
RetrodexSnapshot.run
RetrodexDelta.run
RetrodexTallCopies.install
RetrodexOldApi.watch
RetrodexKeyTexts.watch
RetrodexStoreGuard.watch
RetrodexItemPairs.watch
RetrodexOpalo.run
RetrodexReborn.run
RetrodexFireAsh.run
RetrodexUT.run
RetrodexXeno.run
RetrodexPokeZ.run
RetrodexDesolation.run
RetrodexRejuv.run
RetrodexGSVitro.run
RetrodexTGOM.run
RetrodexTGOMRankUp.run
RetrodexReunion.run
RetrodexInsurgence.run
RetrodexDrawnKeys.run
RetrodexSlotKeys.run
RetrodexUranium.run
RetrodexAnil.run
RetrodexSolar.run
RetrodexAfricanvs.run
RetrodexGadir.run
RetrodexCopper.run
RetrodexVoid.run
RetrodexSevii.run
RetrodexPerseida.run
RetrodexOrre.run
RetrodexFlameIce.run
RetrodexSolarEclipse.run
RetrodexReminiscencia.run
RetrodexInfiniteFusion.run
RetrodexOneShot.run
# After the games' own changes, which look for the original code.
RetrodexEssentialsFixes.run
RetrodexSpeed.run
RetrodexKeysPage.run
RetrodexFilter.run
RetrodexFullScreen.run
RetrodexFarSprites.run
RetrodexQuietEvents.run
RetrodexSpeedLog.run
RetrodexAfterBattle.run
RetrodexStalls.run
RetrodexStuck.run if $RETRODEX_DESKTOP
RetrodexOffline.run

# >>> retrodex-subs
# The words of the dialogue on the screen, for the subtitles the app draws over
# the game (MainActivity, Subtitles.java). The game is only read, never changed:
# every Essentials game, old or new, writes its dialogues, battle messages and
# help lines in two kinds of window, and other RPG Maker XP games keep them in
# $game_temp.message_text. What is on the screen goes in a variable of the
# process, as the speed does (RetrodexSpeed).
module RetrodexSubs
	SHOWN = 'RETRODEX_SUBS'
	NAMES = 'RETRODEX_SUBS_NAMES'
	FIGHT = 'RETRODEX_SUBS_FIGHT'
	EVERY = 3       # frames between two looks
	SETTLED = 40    # frames after the windows exist: plugins may still change them
	KEPT = 8
	LONGEST = 2000

	@wins = []
	@ticks = @since = @count = 0
	@last = nil

	module Said
		def self.for(klass)
			Module.new do
				%i[setText text=].each do |m|
					next unless klass.method_defined?(m)
					define_method(m) do |*args|
						r = super(*args)
						RetrodexSubs.said(self)
						r
					end
				end
				define_method(:dispose) do |*args|
					super(*args)
					RetrodexSubs.closed(self)
				end
			end
		end
	end

	module Choice
		def initialize(*args)
			super
			RetrodexSubs.choice(self, true)
		end

		def update(*args)
			RetrodexSubs.choice(self)
			super
		end
	end

	# Not every game says it is in a battle: the battle's own scene does.
	module Fight
		def pbStartBattle(*args, **more)
			RetrodexSubs.fight = true
			super
		end

		def pbEndBattle(*args, **more)
			super
		ensure
			RetrodexSubs.fight = false
		end
	end

	# On a computer another program writes the subtitles over the window (the app,
	# desktop/src/subtitles.ts): it reads here, in what the game prints, the words,
	# where the window is, and the key that changes how they look.
	module Computer
		KEY = :F10
		SAY = '[Retrodex] subs '

		class << self
			def frame
				down = RetrodexKeysPage::KEY.call(KEY) ? true : false
				puts('key') if down && !@down
				@down = down
				at = place
				puts("at #{at.join(' ')}") if at != @at
				@at = at
				names = ENV[NAMES]
				puts("names #{names}") if names && !@named
				@named = true if names
				said = ENV[SHOWN]
				return if said == @said
				@said = said
				puts(said ? "say #{ENV[FIGHT] == '1' ? 1 : 0} #{said.split('|')[1]}" : 'say')
			end

			def puts(text)
				System.puts(SAY + text)
			end

			# The engine's own way to Windows' functions: games get answers of ours instead.
			def windows(name, takes)
				f = Win32API.allocate
				f.send(:mkxp_native_initialize, 'user32.dll', name, takes, 'i')
				->(*args) { f.send(:mkxp_native_call, *args) }
			end

			def find
				@front = windows('GetForegroundWindow', '')
				@client = windows('GetClientRect', 'lp')
				@origin = windows('ClientToScreen', 'lp')
				nextone = windows('FindWindowExA', 'llpl')
				owner = windows('GetWindowThreadProcessId', 'lp')
				win = 0
				while (win = nextone.call(0, win, 'SDL_app', 0)) != 0
					pid = [0].pack('L')
					owner.call(win, pid)
					return win if pid.unpack1('L') == Process.pid
				end
				nil
			end

			# The inside of the window on the screen, the game's own size, and whether it is in front.
			def place
				return [] if @lost
				@win ||= find
				return [] unless @win
				r = [0, 0, 0, 0].pack('l4')
				o = [0, 0].pack('l2')
				@client.call(@win, r)
				@origin.call(@win, o)
				[*o.unpack('l2'), *r.unpack('x8l2'), Graphics.width, Graphics.height, @front.call == @win ? 1 : 0]
			rescue StandardError => e
				@lost = true
				System.puts("[Retrodex] subtitles: window not found: #{e.class}: #{e.message} #{(e.backtrace || []).first(3).join(" < ")}")
				[]
			end
		end
	end

	class << self
		attr_writer :fight

		def said(win)
			return if @wins.last.equal?(win)
			@wins.delete_if { |w| w.equal?(win) }
			@wins.push(win)
			@wins.shift if @wins.length > KEPT
		end

		# At once: a map that loads draws no frame for seconds.
		def closed(win)
			tell([]) if @shown.equal?(win)
		end

		# A list that has just opened is told at once: the strip must leave its place.
		def choice(win, opened = false)
			@choice = win
			@choice_at = @ticks
			@soon = true if opened
		end

		# The descriptions of items, moves and abilities are drawn on a picture, not in a window.
		def drawn(bitmap, y, lines, text)
			return unless bitmap.is_a?(Bitmap) && !bitmap.disposed? && text.is_a?(String)
			words = plain(text)
			return if words.count(' ') < 3 || words !~ /[[:alpha:]]{2}/
			@page = [bitmap, words, y.to_i, lines.to_i.clamp(1, 12)]
			return if bitmap.singleton_methods(false).include?(:clear)
			bitmap.define_singleton_method(:clear) do |*args|
				RetrodexSubs.wiped(self)
				super(*args)
			end
		end

		def wiped(bitmap)
			@page = nil if @page && @page[0].equal?(bitmap)
		end

		def page
			return unless @page
			return @page = nil if @page[0].disposed?
			_, words, y, lines = @page
			tell([words, 0, words.length, *[y, y + lines * 32].map { |v| (1000 * v / Graphics.height).clamp(0, 1000) }, player, 0])
			true
		end

		def watch_pages
			%i[drawTextEx].each do |name|
				next unless Object.private_method_defined?(name) || Object.method_defined?(name)
				old = :"retrodex_#{name}_before_subs"
				Object.class_eval do
					alias_method old, name
					define_method(name) do |*args, &block|
						r = send(old, *args, &block)
						begin
							# (bitmap, x, y, width, lines, text, colours)
							RetrodexSubs.drawn(args[0], args[2], args[4], args[5])
						rescue StandardError
							# the picture is there all the same
						end
						r
					end
					private name, old
				end
			end
		end

		def constant(name)
			Object.const_defined?(name) ? Object.const_get(name) : nil
		end

		def install
			windows = [constant(:Window_AdvancedTextPokemon), constant(:Window_UnformattedTextPokemon)].compact
			# Some games have a copy of that window under another name, for the dialogues in the middle.
			Object.constants.grep(/\AWindow_(?:Advanced|Unformatted)Text/).each do |n|
				k = constant(n)
				windows << k if k.is_a?(Class) && k.method_defined?(:text=) && k.method_defined?(:text) && windows.none? { |w| k <= w }
			end
			lists = [constant(:Window_CommandPokemon), constant(:Window_AdvancedCommandPokemon)].compact
			windows.each { |k| k.prepend(Said.for(k)) }
			lists.each { |k| k.prepend(Choice) }
			watch_pages
			scene = constant(:PokeBattle_Scene) || ((b = constant(:Battle)) && b.const_defined?(:Scene, false) ? b.const_get(:Scene) : nil)
			scene.prepend(Fight) if scene.is_a?(Class) && scene.method_defined?(:pbStartBattle) && scene.method_defined?(:pbEndBattle)
			System.puts("[Retrodex] subtitles: #{windows.empty? ? 'message_text' : windows.join(', ')}")
		end

		def seen?(win)
			return false if win.disposed? || !win.visible
			return false if win.respond_to?(:contents_opacity) && win.contents_opacity == 0
			port = win.viewport
			!port || (!port.disposed? && port.visible)
		end

		# A window of dialogue is wide: the money, the name of a place are not.
		def dialogue?(win)
			seen?(win) && win.width * 2 > Graphics.width && plain(win.text) =~ /[[:alpha:]]/
		end

		def plain(text)
			utf(text).gsub(/<[^<>]*>/, ' ').gsub('&lt;', '<').gsub('&gt;', '>').gsub('&apos;', "'").gsub('&quot;', '"').gsub('&amp;', '&')
				.gsub(/[\x00-\x1f]+/, ' ').squeeze(' ').strip
		end

		def utf(text)
			text = text.to_s.dup.force_encoding('UTF-8')
			text.valid_encoding? ? text : text.scrub('')
		end

		# [all the words, where those on the screen begin, and end]
		def words(win)
			chars = win.instance_variable_get(:@fmtchars)
			codes = win.instance_variable_get(:@textchars)
			unless chars.is_a?(Array) && codes.is_a?(Array) && !chars.empty? && chars.length == codes.length
				all = plain(win.text)
				return [all, 0, all.length]
			end
			now = win.instance_variable_get(:@curchar).to_i
			now = codes.length unless win.instance_variable_get(:@letterbyletter)
			stop = now
			stop += 1 while stop < codes.length && codes[stop] != "\1"
			high = [(win.height - win.borderY) / 32, 1].max * 32
			low = nil
			(stop - 1).downto(0) { |i| (low = chars[i][2]; break) if codes[i] =~ /\S/ && codes[i] != "\1" }
			all = +''
			from = nil
			to = 0
			line = nil
			chars.each_with_index do |ch, i|
				c = utf(codes[i])
				c = ' ' if c =~ /\A[\s\x00-\x1f]*\z/
				c = ' ' + c if line && ch[2] != line && c != ' ' && all !~ /(?: |[[:alnum:]]-)\z/
				line = ch[2]
				next if c == ' ' && (all.empty? || all.end_with?(' '))
				from ||= all.length if low && ch[2] > low - high + 1
				all << c
				to = all.length if i < stop
			end
			all.rstrip!
			[all, from || 0, [to, all.length].min]
		end

		def other_engine
			t = $game_temp
			return unless t.respond_to?(:message_text) && t.message_text.is_a?(String)
			return if t.respond_to?(:message_window_showing) && !t.message_window_showing
			all = utf(t.message_text).gsub(/\\[vV]\[(\d+)\]/) { $game_variables[$1.to_i].to_s }
				.gsub(/\\[nN]\[(\d+)\]/) { ($game_actors[$1.to_i].name rescue '') }
				.gsub(/\\?@\w+/, '').gsub(/\\xn(?![a-z])/, '').gsub(/\\n(?!\[)/, ' ').gsub(/\\\w(\[[^\]]*\])?|\\[.|!><^$]/, '')
			all = plain(all)
			all =~ /[[:alpha:]]/ ? [all, 0, all.length] : nil
		end

		# [which one is chosen, the answers]; of a long list, or of a menu, the chosen one only.
		def choices(menu = false)
			win = @choice
			return [] if !win || @ticks - @choice_at > 6 || win.disposed? || !seen?(win) || !win.active
			list = win.commands
			return [] unless list.is_a?(Array) && !list.empty?
			if menu || list.length > 8
				one = list[win.index.to_i]
				return [] unless one.is_a?(String) && one.length < 120
				one = plain(one)
				return one =~ /[[:alpha:]]{2}/ && one != player ? [0, one] : []
			end
			return [] unless list.all? { |c| c.is_a?(String) && c.length < 60 }
			[win.index, *list.map { |c| plain(c) }]
		end

		# A question without a dialogue: the answers of an event, or what is chosen in a menu.
		def alone
			at = $game_system.respond_to?(:map_interpreter) ? $game_system.map_interpreter : nil
			list = @fight ? [] : choices(!(at && at.running?))
			return tell([]) if list.empty?
			top = @choice.y + (@choice.viewport ? @choice.viewport.rect.y - @choice.viewport.oy : 0)
			ENV[FIGHT] = '0' if ENV[FIGHT] != '0'
			@shown = nil
			tell(['', 0, 0, *[top, top + @choice.height].map { |y| y < 0 ? 0 : 1000 * y / Graphics.height }, player, *list])
		end

		def player
			who = $player || $Trainer
			who.respond_to?(:name) ? utf(who.name) : ''
		end

		def tell(parts)
			return if parts == @last
			@last = parts
			if parts.empty?
				ENV.delete(SHOWN)
			else
				# The number at both ends: a reader that came half way tries again.
				@count += 1
				ENV[SHOWN] = "#{@count}|#{[parts.join("\x1f")].pack('m0')}|#{@count}"
			end
		end

		# The name of who speaks may be in a window as wide as the screen, newer than the dialogue.
		def speaking
			last = @wins.reverse_each.find { |w| dialogue?(w) }
			return last unless last && plate?(last)
			@wins.reverse_each.find { |w| w.instance_variable_get(:@letterbyletter) && dialogue?(w) } || last
		end

		def plate?(win)
			seen?(win) && win.width * 2 > Graphics.width && !win.instance_variable_get(:@letterbyletter) && win.height <= 96 && plain(win.text).length.between?(1, 24)
		end

		def top_of(win)
			win.y + (win.viewport ? win.viewport.rect.y - win.viewport.oy : 0)
		end

		def look
			win = speaking
			if win
				all, from, to = words(win)
				top = top_of(win)
				plate = @wins.reverse_each.find { |w| !w.equal?(win) && plate?(w) }
				high = plate ? top_of(plate) : top
				place = [high < top && high + plate.height >= top ? high : top, top + win.height]
			else
				all, from, to = other_engine
				place = [-1, -1]
			end
			if all.nil? || all.empty?
				return if !@fight && page
				return alone
			end
			return tell([]) if all.length > LONGEST
			# In a battle the creatures' health stands over the box, at the right.
			fight = @fight || ($game_temp.respond_to?(:in_battle) && $game_temp.in_battle) ? '1' : '0'
			ENV[FIGHT] = fight if ENV[FIGHT] != fight
			@shown = win
			tell([all, from, to, *place.map { |y| y < 0 ? -1 : 1000 * y / Graphics.height }, player, *choices])
		end

		# The creatures' names, which a translator must leave alone.
		def names
			list = []
			if (data = constant(:GameData)) && data.const_defined?(:Species)
				data::Species.each { |s| list << s.name }
			elsif (data = constant(:PBSpecies)) && data.respond_to?(:getName)
				last = data.respond_to?(:maxValue) ? data.maxValue : 649
				(1..last).each { |i| list << data.getName(i) }
			elsif $cache.respond_to?(:pkmn) && $cache.pkmn.respond_to?(:keys) && Object.private_method_defined?(:getMonName)
				$cache.pkmn.keys.each { |k| list << TOPLEVEL_BINDING.receiver.send(:getMonName, k) }
			end
			list = list.map { |n| utf(n) }.reject { |n| n.length < 3 }.uniq
			ENV[NAMES] = [list.join("\x1f")].pack('m0') unless list.empty?
			list.length
		end

		def frame
			@ticks += 1
			return if @off || (@ticks % EVERY != 0 && !@soon)
			@soon = false
			unless @installed
				@since = @ticks if @since == 0 && constant(:Window_AdvancedTextPokemon)
				return if @ticks - @since < SETTLED || (@since == 0 && @ticks < 200)
				@installed = true
				install
			end
			if @named.nil? && !@wins.empty? && @ticks % 30 == 0
				@named = (names rescue 0)
				System.puts("[Retrodex] subtitles: #{@named} names kept")
			end
			look
			Computer.frame if $RETRODEX_DESKTOP
		rescue StandardError, NoMemoryError => e
			# A game with windows of its own: after a few errors, no subtitles.
			@errors = @errors.to_i + 1
			System.puts("[Retrodex] subtitles: #{e.class}: #{e.message} #{(e.backtrace || []).first(3).join(' < ')}") if @errors < 4
			@off = true if @errors > 20
			tell([]) rescue nil
		end

		def run
			ENV.delete(SHOWN)
			ENV.delete(NAMES)
			class << Graphics
				alias_method :retrodex_update_before_subs, :update
				def update(*args)
					r = retrodex_update_before_subs(*args)
					RetrodexSubs.frame
					r
				end
			end
		end
	end
end
# <<< retrodex-subs
RetrodexSubs.run if $RETRODEX_SUBS || !$RETRODEX_DESKTOP
