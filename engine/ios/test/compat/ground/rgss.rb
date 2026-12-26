# Fake RGSS drawing in memory, enough for the games' Tilemap scripts.
require "fiddle/import"; require "zlib"; require "digest"; require "open3"
class Rect
  attr_accessor :x,:y,:width,:height
  def initialize(*a)=set(*(a.empty? ? [0,0,0,0] : a))
  def set(x,y=nil,w=nil,h=nil)
    return set(x.x,x.y,x.width,x.height) if x.is_a?(Rect)
    @x,@y,@width,@height=x.to_i,y.to_i,w.to_i,h.to_i; self
  end
  def ==(o)=o.is_a?(Rect)&&[x,y,width,height]==[o.x,o.y,o.width,o.height]
  def empty = set(0,0,0,0)
end
class Color
  attr_accessor :red,:green,:blue,:alpha
  def initialize(r=0,g=0,b=0,a=255)=set(r,g,b,a)
  def set(r,g=0,b=0,a=255) = (r.is_a?(Color) ? (@red,@green,@blue,@alpha=r.to_a) : (@red,@green,@blue,@alpha=r,g,b,a); self)
  def to_a() = [red,green,blue,alpha]
  def ==(o)=o.is_a?(Color)&&to_a==o.to_a
  def self._load(s)=new(*s.unpack("d4"))
end
class Tone
  attr_accessor :red,:green,:blue,:gray
  def initialize(r=0,g=0,b=0,a=0)=set(r,g,b,a)
  def set(r,g=0,b=0,a=0) = (r.is_a?(Tone) ? (@red,@green,@blue,@gray=r.to_a) : (@red,@green,@blue,@gray=r,g,b,a); self)
  def to_a() = [red,green,blue,gray]
  def ==(o)=o.is_a?(Tone)&&to_a==o.to_a
  def self._load(s)=new(*s.unpack("d4"))
end
class RGSSError < StandardError; end
module C
  extend Fiddle::Importer
  so = File.join(__dir__, "fakebmp.so")
  system("gcc", "-O2", "-shared", "-fPIC", "-o", so, File.join(__dir__, "fakebmp.c")) || abort unless File.exist?(so)
  dlload so
  extern "void* bnew(int, int)"
  extern "void bfree(void*)"
  extern "void bclear(void*)"
  extern "void bput(void*, void*)"
  extern "void bget(void*, void*)"
  extern "unsigned int bpx(void*, int, int)"
  extern "void bblt(void*, int, int, void*, int, int, int, int)"
  extern "void bfill(void*, int, int, int, int, unsigned int)"
end
class Bitmap
  class << self; attr_accessor :copies; end
  self.copies = 0
  attr_reader :width, :height
  def initialize(a, b = nil)
    w, h, raw = a.is_a?(String) ? PNG.load(a) : [a.to_i, b.to_i]
    raise ArgumentError, "size" if w < 1 || h < 1
    @width, @height, @p = w, h, C.bnew(w, h)
    C.bput(@p, raw) if raw
    ObjectSpace.define_finalizer(self, Bitmap.freer(@box = [@p]))
  end
  def self.freer(box) = ->(_) { C.bfree(box.pop) unless box.empty? }
  def ptr = @p || raise(RGSSError, "disposed bitmap")
  def dispose = (C.bfree(@box.pop) if @p; @p = nil)
  def disposed? = !@p
  def raw = (s = "\0".b * (width * height * 4); C.bget(ptr, s); s)
  def clear = C.bclear(ptr)
  def blt(x, y, s, r, op = 255)
    raise "opacity" if op != 255
    Bitmap.copies += 1
    C.bblt(ptr, x.to_i, y.to_i, s.ptr, r.x, r.y, r.width, r.height)
  end
  def stretch_blt(d, s, r, op = 255)
    raise "stretch" if d.width != r.width || d.height != r.height
    blt(d.x, d.y, s, r, op)
  end
  def fill_rect(*a)
    r, c = a.size == 2 ? a : [Rect.new(*a[0, 4]), a[4]]
    Bitmap.copies += 1
    v = c.alpha.to_i == 0 ? 0 : c.red.to_i | c.green.to_i << 8 | c.blue.to_i << 16 | c.alpha.to_i << 24
    C.bfill(ptr, r.x, r.y, r.width, r.height, v)
  end
  def rect = Rect.new(0, 0, width, height)
  def clone = (b = Bitmap.new(width, height); C.bput(b.ptr, raw); b)
  def get_pixel(x, y) = (v = C.bpx(ptr, x, y); Color.new(v & 255, v >> 8 & 255, v >> 16 & 255, v >> 24))
  def self.max_size = (ENV["MAX_TEX"] || 8192).to_i
  def mega? = height > Bitmap.max_size || width > Bitmap.max_size
  def draw_text(*) = nil
  def text_size(*) = Rect.new
end
module PNG
  @c={}
  def self.load(n)
    @c[n] ||= begin
      o,s=Open3.capture2("python3","-I","-c","import sys,struct;from PIL import Image;i=Image.open(sys.argv[1]).convert('RGBA');i.putalpha(i.getchannel('A').point(lambda a:a if len(sys.argv)<3 else 255*(a>127)));sys.stdout.buffer.write(struct.pack('<II',*i.size)+i.tobytes())",n,*ENV["SOLID"])
      raise Errno::ENOENT,n unless s.success?
      [*o.b.unpack("VV"),o.b[8..]]
    end
  end
end
class Viewport
  attr_accessor :ox,:oy,:z,:visible,:tone,:color,:rect
  def initialize(*a)
    @rect = a.empty? ? Rect.new(0,0,Graphics.width,Graphics.height) : Rect.new(*a)
    @ox=@oy=@z=0;@visible=true;@tone=Tone.new;@color=Color.new(0,0,0,0)
  end
  def dispose() = (@d=true)
  def disposed? = !!@d
  def update;end
end
class Sprite
  ALL=[]
  attr_accessor :viewport,:x,:y,:ox,:oy,:z,:visible,:opacity,:tone,:color,:blend_type,:zoom_x,:zoom_y,:mirror,:angle,:bush_depth,:src_rect,:wave_amp
  attr_reader :bitmap,:n
  @@n=0
  def initialize(v=nil)
    @viewport=v;@x=@y=@ox=@oy=@z=0;@visible=true;@opacity=255;@tone=Tone.new;@color=Color.new(0,0,0,0);@blend_type=0;@zoom_x=@zoom_y=1.0;@src_rect=Rect.new;@n=(@@n+=1);ALL<<self
  end
  def bitmap=(b); @bitmap=b; @src_rect = b ? b.rect : Rect.new; end
  def dispose = (@d=true; ALL.delete(self))
  def disposed? = !!@d
  def update;end
end
module Graphics
  class << self
    attr_accessor :frame_count,:width,:height,:frame_rate
    def frame_reset;end
    def update;end
  end
  self.frame_count=0; self.width=512; self.height=384; self.frame_rate=40
end
class Table
  attr_reader :xsize,:ysize,:zsize
  def self._load(s)
    _,x,y,z,n=s.unpack("V5"); t=allocate; t.s(x,y,z,s[20..].unpack("s<*")); t
  end
  def s(x,y,z,d) = (@xsize,@ysize,@zsize,@d=x,y,z,d)
  def initialize(x,y=1,z=1)=s(x,y,z,Array.new(x*y*z,0))
  def [](x,y=0,z=0)
    return nil if x<0||y<0||z<0||x>=@xsize||y>=@ysize||z>=@zsize
    @d[x+@xsize*(y+@ysize*z)]
  end
  def []=(x,*r); v=r.pop; y=r[0]||0; z=r[1]||0; @d[x+@xsize*(y+@ysize*z)]=v; end
end
module RPG
  class Map; attr_accessor :data,:tileset_id,:width,:height,:events; end
  class Tileset; attr_accessor :id,:name,:tileset_name,:autotile_names,:priorities,:passages,:terrain_tags; end
end
def Object.const_missing(n)
  $stderr.puts "missing const #{n}" if ENV["V"]
  super
end
module System
  def self.puts(s)=$stderr.puts(s)
  def self.uptime = Graphics.frame_count/Graphics.frame_rate.to_f
end
class Tilemap; def initialize(*a);end;end
class Plane < Sprite;end
$MKXP=true
module RPG
  class AudioFile; end
  class EventCommand; end
  class MoveRoute; end
  class MoveCommand; end
  class Event; class Page; class Condition; end; class Graphic; end; end; end
end
