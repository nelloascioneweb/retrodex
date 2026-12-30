# Tests for the Ruby 1.8 syntax fixes in the engine preload
# (modules/retrodex-engine/android/src/main/assets/retrodex/win32_wrap.rb,
# module RetrodexRuby18). Run: ruby modules/retrodex-engine/test/retrodex_ruby18_test.rb
require "minitest/autorun"

module System
  LOG = []
  def self.puts(s) LOG << s.to_s end
end

PRELOAD = File.expand_path("../android/src/main/assets/retrodex/win32_wrap.rb", __dir__)
section = File.read(PRELOAD)[/^module RetrodexRuby18\n.*?^end\n/m] or raise "RetrodexRuby18 not found"
eval(section, TOPLEVEL_BINDING, PRELOAD)
eval(File.read(PRELOAD)[/^module RetrodexStringInput18\n.*?^end\n/m] || raise("RetrodexStringInput18 not found"), TOPLEVEL_BINDING, PRELOAD)
eval(File.read(PRELOAD)[/^module RetrodexEventScript18\n.*?^end\n/m] || raise("RetrodexEventScript18 not found"), TOPLEVEL_BINDING, PRELOAD)

# Same shape as Essentials' StringInput in Opalo (SpriteWindow + File_Mixins).
RetrodexStringInput18.watch
class StringInput
  def initialize(str) @string = str; @pos = 0 end
  def eof?; @pos >= @string.size end
  def getc; ch = @string[@pos]; @pos += 1; ch end
  def read(len = nil)
    str = len ? @string[@pos, len] : @string[@pos..-1]
    @pos += str ? str.size : 0
    str
  end
  def each(&block); @string.each(&block) end
end
module FileInputMixin
  def fgetb; ret = 0; each_byte { |i| ret = i || 0; break }; ret end
end
class StringInput
  include FileInputMixin
  def each_byte; yield getc while !eof? end
end

class RetrodexRuby18Test < Minitest::Test
  def fix(src)
    r = RetrodexRuby18.fix_script(src, "test")
    r && r[0]
  end

  def compiles?(src)
    RubyVM::InstructionSequence.compile(src)
    true
  rescue SyntaxError
    false
  end

  def test_when_colon
    src = "case x\nwhen 0: # dialtone\n  a\nwhen 1: b(\"a:b\")\nwhen :sym then c\nwhen Foo::Bar then d\nwhen (y ? 1 : 2) then e\nwhen ?a: f\nend\n"
    out = fix(src)
    assert compiles?(out)
    assert_includes out, "when 0 then # dialtone"
    assert_includes out, "when 1 then b(\"a:b\")"
    assert_includes out, "when ?a then f"
    assert_includes out, "when :sym then c"
  end

  def test_valid_scripts_are_untouched
    assert_nil fix("case x\nwhen 1 then 2\nend\nz = a ? b : c\n")
    assert_nil fix("begin\n  x\nrescue\n  retry\nend\n")
    assert_nil fix("r = /[\\x00-\\x1f]/\n")
  end

  def test_retry_in_loop_becomes_next
    src = "def f\n  loop do\n    if a\n      b\n    end\n    retry if c==false\n  end\nend\n"
    out = fix(src)
    assert compiles?(out)
    assert_includes out, "    next if c==false"
  end

  def test_retry_in_other_iterator_is_left
    src = "def f\n  [1].each do |x|\n    retry if x\n  end\nend\n"
    assert_nil fix(src)
  end

  # "Invalid break": Ruby 1.8 opened the game all the same.
  def test_break_outside_a_loop_leaves_the_method
    src = "class Move_10A\n  def pbEffect(a, b)\n    ret = 1\n    if a == b\n      ret = 2\n      break if ret == 2 # stop\n      ret = 3\n    end\n    return ret\n  end\nend\n"
    refute compiles?(src)
    out = fix(src)
    assert compiles?(out)
    assert_equal src.sub("break if", "return if"), out
    eval(out, TOPLEVEL_BINDING)
    assert_nil Move_10A.new.pbEffect(1, 1)
    assert_equal 1, Move_10A.new.pbEffect(1, 2)
  end

  def test_several_breaks_and_the_good_ones_stay
    src = "def f(x)\n  for i in 0...3\n    break if i == x\n  end\n  case x\n  when 5\n    break\n  when 6\n    [1].each { |v| break if v }\n    break\n  end\n  i\nend\n"
    refute compiles?(src)
    out = fix(src)
    assert compiles?(out)
    assert_equal 2, out.scan("return").size
    assert_includes out, "    break if i == x"
    assert_includes out, "{ |v| break if v }"
  end

  def test_break_with_no_method_to_leave_is_left
    src = "class A\n  break if x\nend\n"
    r = RetrodexRuby18.fix_script(src, "test")
    assert r.nil? || r[2], "the error is still told"
  end

  def test_only_breaks_outside_loops_ask_the_parser
    refute RetrodexRuby18.lone_break?("def f\n  loop do\n    if a\n      break\n    end\n  end\nend\n")
    refute RetrodexRuby18.lone_break?("def f\n  while a; break; end\n  break_text = 1\n  # break\nend\n")
    refute RetrodexRuby18.lone_break?("def f\n  a.each { |x|\n    break if x\n  }\nend\n")
    assert RetrodexRuby18.lone_break?("def f\n  if a\n    break\n  end\nend\n")
  end

  def test_high_hex_escape_in_regexp
    src = "r = /\"[^\"\\\\\\n\\r\\x00-\\x1f\\x7f-\\x9f]*\"/ \#\"\n"
    refute compiles?(src)
    out = fix(src)
    assert compiles?(out)
    assert_includes out, "\\x7f-\\u009F"
    assert_match Regexp.new(eval(out[/\/.*\//])), "\"ok\""
  end

  # Old Essentials (Opalo): StringInput#getc must return bytes, as in Ruby 1.8.
  def test_string_input_getc_bytes
    f = StringInput.new("\x05\xC8A".b)
    assert_equal 5, f.fgetb
    assert_equal 200, f.getc
    assert_equal 65, f.getc
    assert_nil f.getc
    assert System::LOG.any? { |l| l.start_with?("[Retrodex] StringInput#getc returns bytes (Ruby 1.8)") }
  end

  def test_byte_reads
    out, n = RetrodexRuby18.fix_bytes("a=(file.read(1)[0] rescue 0)\nb=f.read(3)[2]\nc=f.read(4)[0,2]\nf.read(1)[0]=1\n")
    assert_equal 2, n
    assert_includes out, "a=(file.read(1).getbyte(0) rescue 0)"
    assert_includes out, "b=f.read(3).getbyte(2)"
    assert_includes out, "c=f.read(4)[0,2]"
    assert_nil RetrodexRuby18.fix_bytes("x = s[0]\n")
  end

  def test_string_input_marshal_and_each
    data = Marshal.dump([1, "due", { tre: 3.5 }])
    assert_equal [1, "due", { tre: 3.5 }], Marshal.load(StringInput.new(data))
    lines = []
    StringInput.new("a\nb\n").each { |l| lines << l }
    assert_equal ["a\n", "b\n"], lines
  end

  # Opalo "Map - Klein": 1.9 names added to String for Ruby 1.8 break current Ruby.
  def test_string_byte_aliases_disabled
    src = "class String\n  alias getbyte  []\n  alias setbyte  []=\n  alias bytesize size\n  alias foo bar\nend\n"
    out, n = RetrodexRuby18.fix_bytes(src)
    assert_equal 3, n
    assert_includes out, "  # alias getbyte  []\n"
    assert_includes out, "  # alias bytesize size\n"
    assert_includes out, "  alias foo bar\n"
  end

  # Opalo ITA patch "LetrasBien": byte regexp for accented capitals in UTF-8 text.
  def test_utf8_byte_regexp
    out, n = RetrodexRuby18.fix_bytes('x = t =~ /\xC3[\x80-\x9E]/n')
    assert_equal 1, n
    assert_equal 'x = t =~ /[\u00C0-\u00DE]/', out
    re = eval(out[/\/.*\//])
    assert_match re, "\u00C8VVIVA"
    refute_match re, "evviva \u00E8"
  end

  # Ruby 1.8: proc { |x| return 1 } behaved like a lambda (Opalo PField_RoamingPokemon).
  def test_procs_with_return_become_lambdas
    src = "H = proc { |a, b|\n  next 0 if a.nil?\n  return a + 1\n}\nG = proc { |x| x * 2 }\nS = proc { |x| \"}\" ; return x }\n"
    out, n = RetrodexRuby18.fix_procs(src)
    assert_equal 2, n
    assert_includes out, "H = lambda { |a=nil,b=nil,*|"
    assert_includes out, "G = proc { |x| x * 2 }"
    h = eval(out.lines.first(4).join, binding)
    assert_equal 2, h.call(1)
    assert_equal 2, h.call(1, 2, 3)
    assert_equal 0, h.call
  end

  # Solar Light's pause menu: "proc{ return true }", no arguments.
  # Accented letters made every step count from the start of the script: one
  # game (Gadir Deluxe) waited minutes for its first screen.
  def test_procs_in_a_long_script_with_accents
    line = "ItemHandlers.add(:X, proc{|item| x = 'Pok\u00e9mon'; next 1 })\n"
    src = line * 4000 + "a = proc{|item| return '\u00e9' }\n"
    start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    out, n = RetrodexRuby18.fix_procs(src)
    assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - start, :<, 5
    assert_equal 1, n
    assert_equal line * 4000 + "a = lambda{|item=nil,*| return '\u00e9' }\n", out
    assert_equal Encoding::UTF_8, out.encoding
  end

  # Easy Questing Interface: the lines act on sprites that may not exist.
  def test_rescue_after_operator_assignment
    src = <<~'RUBY'
      @s["è"].x += 1 rescue nil
      @s["char"].opacity -= 32 rescue nil if i > 1
      @s["a#{i}"].src_rect.x += (@s["a"].w / 4).round rescue nil
      a[0] ||= 5 rescue nil
      n += 1 rescue nil
      ok.y -= 1 # no rescue here
      b.c = 1 rescue nil
    RUBY
    out, n = RetrodexRuby18.fix_rescues(src)
    assert_equal 4, n
    assert compiles?(out)
    lines = out.lines.map(&:chomp)
    assert_equal '(@s["char"].opacity -= 32) rescue nil if i > 1', lines[1]
    assert_equal '(@s["a#{i}"].src_rect.x += (@s["a"].w / 4).round) rescue nil', lines[2]
    assert_equal src.lines.map(&:chomp)[4..-1], lines[4..-1]
    assert_equal Encoding::UTF_8, out.encoding
    @s = {}
    i = 2
    assert_nil eval(lines[1])
    assert_nil RetrodexRuby18.fix_rescues("begin\n  a.b += 1\nrescue\nend\n")
  end

  def test_procs_with_return_and_no_arguments
    src = "A = proc{ return $x > 0 }\nB = proc { 5 }\nC = proc { |*a| return a }\nD = proc {\n  # return\n  6\n}\n"
    out, n = RetrodexRuby18.fix_procs(src)
    assert_equal 1, n
    assert_equal src.sub("proc{ return", "lambda{ |*| return"), out
    $x = 1
    a = eval(out.lines.first, binding)
    assert_equal true, a.call
    assert_equal true, a.call(1, 2)
  end

  def test_keyboard_text_entry_off
    s = [[0, "Settings", nil, "X = 1\nUSEKEYBOARDTEXTENTRY = true\n"]]
    $RGSS_SCRIPTS = s
    RetrodexRuby18.run_text_entry
    assert_includes s[0][3], "USEKEYBOARDTEXTENTRY = false"
    # On a PC the keyboard is there: the grid only while a controller is connected.
    $RETRODEX_DESKTOP = true
    s = [[0, "Settings", nil, "USEKEYBOARDTEXTENTRY = true\n"], [1, "TextEntry", nil, "  if USEKEYBOARDTEXTENTRY\n"]]
    $RGSS_SCRIPTS = s
    RetrodexRuby18.run_text_entry
    assert_equal "USEKEYBOARDTEXTENTRY = true\n", s[0][3]
    assert_equal "  if (USEKEYBOARDTEXTENTRY && RetrodexControls.keyboard?)\n", s[1][3]
  ensure
    $RETRODEX_DESKTOP = nil
    $RGSS_SCRIPTS = nil
  end

  # This Gym of Mine, Xenoverse: Essentials' FontInstaller wants the fonts in
  # the Windows folder; the engine loads the game's Fonts folder: skipped.
  def test_font_installer_skipped
    src = "module FontInstaller\r\n  Names = ['Power Green']\r\n  def self.install\r\n    pbMessage('x')\r\n  end\r\nend\r\n"
    out = RetrodexRuby18.fix_fonts(src)
    assert_includes out, "  def self.install\r\n    return\n"
    assert_nil RetrodexRuby18.fix_fonts("def self.install\n  1\nend\n")
  end

  # GS Vitro (PokeBattle_Dynamax): Ruby 1.8 took "_INTL (a, b)" as a call.
  def test_space_before_call_parentheses
    out = RetrodexRuby18.fix_paren_space("msg = _INTL (\"{1} grew!\", name)\n")
    assert_equal "msg = _INTL(\"{1} grew!\", name)\n", out
    assert_nil RetrodexRuby18.fix_paren_space("return (a, b)\n")
    assert_nil RetrodexRuby18.fix_paren_space("# _INTL (a, b)\n")
    fixed = fix("def f(name)\n  _INTL (\"{1}\", name)\nend\n")
    refute_nil fixed
    assert_includes fixed, "_INTL(\"{1}\", name)"
  end

  # Xenoverse event scripts (map 70 event 4, map 41 event 1): Ruby 1.8 read
  # "fbNewMugshot\\" + newline + "(a, b)" as fbNewMugshot(a, b).
  XENO_EVENT = "$PokemonBag.pbDeleteItem(:ORANBERRY)\nfbNewMugshot\\\n(\"Matilde\",\"ranch/lea\",\\\n\"default\",:right)\nfbEnable(true)\n"

  def test_event_script_continued_call
    out = RetrodexRuby18.fix_event_script(XENO_EVENT)
    assert_includes out, "fbNewMugshot(\"Matilde\",\"ranch/lea\",\\\n\"default\",:right)"
    RubyVM::InstructionSequence.compile(out)
    # scripts that parse are left alone, and so is "foo \\" + newline + "bar"
    assert_nil RetrodexRuby18.fix_event_script("fbNewMugshot(\"a\",\"b\")\n")
    assert_nil RetrodexRuby18.fix_event_script("x = 1 + \\\n(2)\n")
    assert_nil RetrodexRuby18.fix_event_script(42)
  end

  # Slips that break these scripts in the original game too (map 94, map 360
  # shop, map 63): call cut without the backslash, symbol cut in two, :INTL.
  def test_event_script_slips
    out = RetrodexRuby18.fix_event_script("fbText(_I\n(\"Bzz...\",1))\n")
    assert_equal "fbText(_I(\"Bzz...\",1))\n", out
    out = RetrodexRuby18.fix_event_script("fbNewMugshot\n(\"Toy\",\"servizi/market\",\"default\",:le\nft)\nfbEnable(true)\n")
    assert_equal "fbNewMugshot(\"Toy\",\"servizi/market\",\"default\",:left)\nfbEnable(true)\n", out
    out = RetrodexRuby18.fix_event_script("$game_variables[5] = :INTL(\"Davide\")\n")
    assert_equal "$game_variables[5] = _INTL(\"Davide\")\n", out
    # keywords before "(" are not calls; other lines of a script that parses stay as they are
    out = RetrodexRuby18.fix_event_script("foo\n(1, 2)\nreturn\n(3)\n")
    assert_equal "foo(1, 2)\nreturn\n(3)\n", out
    assert_nil RetrodexRuby18.fix_event_script("pbMessage(\"a\")\n(1)\n")
  end

  # Africanvs: a shop's list cut inside a symbol (map 174), 080 for a map
  # (common event 6), "enable_random ()" (random mode: nil as an argument).
  def test_event_script_slips_africanvs
    out = RetrodexRuby18.fix_event_script("pbPokemonMart([\n:POKEBALL,:MA\nSTERBALL\n])\n")
    assert_equal "pbPokemonMart([\n:POKEBALL,:MASTERBALL\n])\n", out
    assert_equal "$game_map.map_id==80", RetrodexRuby18.fix_event_script("$game_map.map_id==080")
    assert_nil RetrodexRuby18.fix_event_script("x = 1.08")
    assert_nil RetrodexRuby18.fix_event_script("x = '#089'")
    assert_equal "enable_random()\n", RetrodexRuby18.fix_event_script("enable_random ()\n")
    assert_equal "x = foo()\n", RetrodexRuby18.fix_event_script("x = foo ()\n")
    assert_nil RetrodexRuby18.fix_event_script("return ()\n")
    assert_nil RetrodexRuby18.fix_event_script("pbMessage(\"ciao ()\")\n")
  end

  # Africanvs' quests: a call with a space as another call's argument.
  def test_space_before_call_parentheses_in_arguments
    fixed = fix("def q(*a); a; end\nq(1, _INTL (\"Ruta XII\"), 2)\n")
    assert_includes fixed.to_s, "q(1, _INTL(\"Ruta XII\"), 2)"
    assert_nil RetrodexRuby18.fix_paren_arg("foo(a, not (b))\n")
    assert_nil RetrodexRuby18.fix_paren_arg("# foo(a, b (c))\n")
  end

  # HGSS Sevii Islands' Cable Club: Ruby 1.8 ran the else part after the rest.
  def test_else_without_rescue
    src = "def f(log)\n  begin\n    if log\n      log << 1\n    else\n      return\n    end\n  else\n    log << 2\n  ensure\n    log << 3\n  end\nend\n"
    out = fix(src)
    assert compiles?(out)
    assert_equal src.lines.length, out.lines.length
    assert_equal src.sub("  end\n  else\n", "  end\n  \n"), out
    log = []
    Object.new.instance_eval("#{out}\nf(log)", __FILE__, __LINE__)
    assert_equal [1, 2, 3], log
    assert_nil fix("begin\n  a\nrescue\n  b\nelse\n  c\nend\n")
  end

  def test_else_without_rescue_twice
    out = fix("begin\n  a\nelse\n  b\nend\nx = begin\n  c\nelse d\nend\n")
    assert compiles?(out)
    assert_equal "begin\n  a\n\n  b\nend\nx = begin\n  c\n d\nend\n", out
  end

  def test_event_script_hook_on_interpreter
    RetrodexEventScript18.watch
    eval(<<~'RUBY', TOPLEVEL_BINDING)
      class Interpreter
        def fbNewMugshot(*a) $mugshot = a end
        def pbExecuteScript(script) eval(script) end
      end
    RUBY
    Interpreter.new.pbExecuteScript("fbNewMugshot\\\n(\"Matilde\",\\\n:right)\n")
    assert_equal ["Matilde", :right], $mugshot
    assert_includes Interpreter.ancestors, RetrodexEventScript18
  end
end
