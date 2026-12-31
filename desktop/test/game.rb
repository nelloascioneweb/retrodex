# Small RPG Maker XP "game" for test/window.mjs: draws, moves, writes a save.
log = []
# Left open, or frozen, for the test that closes it from the app.
waits = File.join(ENV['RETRODEX_SAVE_DIR'], 'waits')
if File.exist?(waits)
  how = File.read(waits)
  $RETRODEX_FIRST_TIME = false # its page would wait for a key
  Graphics.update
  File.write(waits + '-now', '')
  loop { Graphics.update unless how == 'frozen' }
end
begin
  log << "ruby #{RUBY_VERSION} #{RUBY_PLATFORM}"
  log << "preload #{defined?(Win32API) ? 'ok' : 'ERROR missing'}, desktop #{$RETRODEX_DESKTOP.inspect}, screen #{$RETRODEX_SCREEN.inspect}"
  log << "user folders #{%w[USERPROFILE APPDATA LOCALAPPDATA].map { |k| ENV[k].inspect }.join(' ')}"
  log << "keys #{Win32API.new('user32', 'GetAsyncKeyState', 'i', 'i').call(0x41).inspect}"
  Graphics.resize_screen(512, 384)
  back = Sprite.new
  back.bitmap = Bitmap.new(512, 384)
  back.bitmap.fill_rect(0, 0, 512, 384, Color.new(91, 63, 217))
  back.bitmap.font.size = 40
  back.bitmap.draw_text(0, 150, 512, 60, 'Retrodex', 1)
  # The first time, the page of the controls is over the game: shown for a while,
  # then closed as with a key.
  log << "keys page #{$RETRODEX_FIRST_TIME ? 'asked' : 'ERROR not asked'}, F1 window #{RetrodexKeysPage.title('x')}"
  ticks = 0
  RetrodexKeysPage.define_singleton_method(:down?) { |_| (ticks += 1).between?(480, 490) }
  Graphics.update
  log << "keys page #{ticks > 480 && !$RETRODEX_FIRST_TIME ? "closed after #{ticks} frames" : "ERROR not shown (#{ticks})"}, brightness #{Graphics.brightness}"
  # Then F1, over the game that goes on: the test takes a picture of the screen for
  # each file it finds, and deletes it.
  look = lambda do |name|
    file = File.join(ENV['RETRODEX_SAVE_DIR'], "look-#{name}")
    File.write(file, '')
    900.times do
      Graphics.update
      Input.update
      break unless File.exist?(file)
    end
    File.delete(file) if File.exist?(file)
  end
  4.times { Graphics.update }
  look['reminder']
  # As with the keyboard, then with a controller, whatever this computer has; with
  # the longest texts of a real game.
  RetrodexControls.singleton_class.send(:alias_method, :real_keyboard?, :keyboard?)
  RetrodexXeno.singleton_class.send(:alias_method, :real_game?, :game?)
  RetrodexXeno.define_singleton_method(:game?) { true }
  lang = $RETRODEX_LANG
  $RETRODEX_LANG = 'it'
  want = { 'full' => :full, 'small' => :small, 'none' => nil, 'pad' => :full, 'none again' => nil }
  want.each do |name, mode|
    RetrodexControls.define_singleton_method(:keyboard?) { !%w[pad none\ again].include?(name) }
    RetrodexKeysPanel.cycle
    Graphics.update
    corner = Graphics.snap_to_bitmap.get_pixel(480, 100)
    log << "keys panel #{RetrodexKeysPanel.mode.inspect}#{' ERROR not this one' unless RetrodexKeysPanel.mode == mode}#{' ERROR in the picture of the game' unless corner.red.to_i == 91}#{' ERROR off' if RetrodexKeysPanel.off?}"
    look[name] if mode
  end
  $RETRODEX_LANG = lang
  RetrodexXeno.singleton_class.send(:alias_method, :game?, :real_game?)
  RetrodexControls.singleton_class.send(:alias_method, :keyboard?, :real_keyboard?)
  # The picture filters, each as with F3; a slope and a circle show what they do.
  if RetrodexFilter.available?
    started = RetrodexFilter.name
    dots = Sprite.new
    dots.bitmap = Bitmap.new(80, 80)
    40.times do |y|
      wide = Math.sqrt(400 - (y - 19.5)**2).round
      dots.bitmap.fill_rect((20 - wide) * 2, y * 2, wide * 4, 2, Color.new(124, 255, 196))
    end
    dots.x, dots.y = 60, 230
    seen = %w[smooth lcd crt none].map do |name|
      RetrodexFilter.turn
      Graphics.update
      look["filter-#{name}"]
      kept = File.read(ENV['RETRODEX_FILTER_FILE']).strip rescue 'not kept'
      RetrodexFilter.name == name && kept == name ? name : "ERROR #{RetrodexFilter.name}, kept #{kept}, not #{name}"
    end
    log << "filters: at the start #{started}#{' ERROR' unless started == 'none'}, then #{seen.join(', ')}"
    dots.bitmap.dispose
    dots.dispose
  else
    log << 'filters: this engine has none'
  end
  # The full screen with real keys, pressed by the test for each file it finds.
  if ENV['RETRODEX_TEST_KEYS']
    full = Graphics.fullscreen
    log << "full screen at the start: #{full}"
    ['F11', 'F11 again', 'left Alt + Enter', 'right Alt + Enter', "left Alt + numbers' Enter", 'left Alt + Enter held'].each do |name|
      file = File.join(ENV['RETRODEX_SAVE_DIR'], "key-#{name}")
      File.write(file, '')
      changes = quiet = 0
      1800.times do
        Graphics.update
        Input.update
        changes += 1 if Graphics.fullscreen != full
        full = Graphics.fullscreen
        quiet += 1 unless File.exist?(file)
        break if quiet > 60
      end
      log << "#{name}: #{changes} changes, now #{full ? 'full screen' : 'window'}#{' ERROR' unless changes == 1}"
      look["screen-#{full ? 'full' : 'window'}"] if name.start_with?('F11')
    end
    RetrodexFullScreen.turn if full
  end
  60.times do
    Graphics.update
    Input.update
  end
  # test/controller.py presses every button of a controller: each must arrive as
  # the phone's button, for the engine's Input, for its raw keys and for games
  # that ask Windows (GetAsyncKeyState, through the preload).
  if ENV['RETRODEX_TEST_CONTROLLER']
    pad = Input::Controller
    axis = ->(name, i, sign) { -> { pad.send(name)[i] * sign > 0.6 } }
    button = ->(name) { -> { pad.pressex?(name) } }
    expected = {
      'A' => [button[:A], Input::C, :C], 'B' => [button[:B], Input::B, :X],
      'X' => [button[:X], Input::A, :Z], 'Y' => [button[:Y], Input::Z, :D],
      'L1' => [button[:LEFTSHOULDER], Input::L, :Q], 'R1' => [button[:RIGHTSHOULDER], Input::R, :W],
      'SELECT' => [button[:BACK], Input::X, :A], 'START' => [button[:START], Input::A, :Z],
      'UP' => [button[:DPAD_UP], Input::UP, :UP], 'DOWN' => [button[:DPAD_DOWN], Input::DOWN, :DOWN],
      'LEFT' => [button[:DPAD_LEFT], Input::LEFT, :LEFT], 'RIGHT' => [button[:DPAD_RIGHT], Input::RIGHT, :RIGHT],
      'L2' => [axis[:axes_trigger, 0, 1], Input::L, :Q], 'R2' => [axis[:axes_trigger, 1, 1], Input::R, :W],
      'stick left' => [axis[:axes_left, 0, -1], Input::LEFT, :LEFT], 'stick right' => [axis[:axes_left, 0, 1], Input::RIGHT, :RIGHT],
      'stick up' => [axis[:axes_left, 1, -1], Input::UP, :UP], 'stick down' => [axis[:axes_left, 1, 1], Input::DOWN, :DOWN],
    }
    windows = { UP: 0x26, DOWN: 0x28, LEFT: 0x25, RIGHT: 0x27 }
    async = Win32API.new('user32', 'GetAsyncKeyState', 'i', 'i')
    before = RetrodexControls.keyboard?
    seen = {}
    felt = {}
    1500.times do
      break if seen.size == expected.size
      Graphics.update
      Input.update
      next unless pad.connected?
      expected.each do |name, (down, code, key)|
        next if seen[name] || !down.call
        ways = [Input.press?(code), Input.pressex?(key), async.call(windows[key] || key.to_s.ord) != 0]
        felt[name] = ways
        seen[name] = true if ways.all?
      end
    end
    missing = (expected.keys - seen.keys).map { |name| "#{name} #{felt[name] || 'never pressed'}" }
    log << "controller #{pad.connected? ? pad.name : 'ERROR not there'}, #{seen.size} of #{expected.size} buttons as on the phone#{" ERROR #{missing.join(', ')}" unless missing.empty?}"
    log << "texts name #{RetrodexControls.keyboard? ? 'the keyboard ERROR' : "the phone's buttons"} (at the start: #{before ? 'keyboard' : 'buttons'})"
  end
  log << "game screen #{Graphics.width}x#{Graphics.height}, window scale #{Graphics.scale}"
  shot = Graphics.snap_to_bitmap
  c = shot.get_pixel(5, 5)
  log << "colour #{c.red.to_i},#{c.green.to_i},#{c.blue.to_i}#{' ERROR' unless c.red.to_i == 91}"
  dir = ENV['RETRODEX_SAVE_DIR']
  shot.to_file(File.join(dir, 'picture.png'))
  # As the oldest games do: next to the game.
  File.open('Game1.rxdata', 'wb') { |f| Marshal.dump([1, 2], f) }
rescue Exception => e
  log << "ERROR #{e.class}: #{e.message}" << e.backtrace.to_a.first(10).join("\n")
ensure
  File.open(File.join(ENV['RETRODEX_SAVE_DIR'], 'Game.rxdata'), 'wb') { |f| f.write(log.join("\n")) }
end
exit
