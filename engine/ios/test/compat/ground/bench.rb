# ruby bench.rb orig|new|fresh game.json  -> prints one digest per step
require "json"; require_relative "rgss"
mode, cfg = ARGV[0], JSON.parse(File.read(ARGV[1]))
PRE=File.read(ENV["PRELOAD"] || File.expand_path("../../../../..", __dir__) + "/modules/retrodex-engine/android/src/main/assets/retrodex/win32_wrap.rb")
Graphics.width,Graphics.height = cfg["size"] if cfg["size"]
Graphics.frame_rate = cfg["rate"] if cfg["rate"]
cfg["data"] && $data_tilesets=Marshal.load(File.binread(cfg["tilesets"]))
eval(cfg["before"],TOPLEVEL_BINDING) if cfg["before"]
if mode=="new"
  %w[source map-layer].each { |s| x=PRE[/^# >>> retrodex-#{s}\b.*?^# <<< retrodex-#{s}$/m]; x=x[/\A.*?^end$/m] if s=="source"; eval(x,TOPLEVEL_BINDING) }
end
cfg["scripts"].each do |f|
  t=File.read(f,encoding:"UTF-8").gsub("\r\n","\n")
  t=t.scan(/^class CustomTilemap\b.*?^end\b/m).join("\n") if (cfg["only"]||[]).any? { |o| f.end_with?(o) }
  t=(RetrodexMapLayer.fix(t) || t) if mode=="new"
  eval(t,TOPLEVEL_BINDING,File.basename(f))
end
eval(cfg["after"],TOPLEVEL_BINDING) if cfg["after"]
map=Marshal.load(File.binread(cfg["map"]))
ts=Marshal.load(File.binread(cfg["tilesets"]))[map.tileset_id]
view=Viewport.new(0,0,Graphics.width,Graphics.height)
t0=(cfg["class"]||"CustomTilemap").split("::").inject(Object){|a,b|a.const_get(b)}.new(view,*(cfg["args"]||[]).map{|a| a=="tileset" ? map.tileset_id : a})
dir=cfg["graphics"]
png=->(d,n){ n.to_s.empty? ? nil : (Dir.glob("#{dir}/#{d}/*").find{|p| File.basename(p,".*").downcase==n.downcase}&.then{|p| Bitmap.new(p)}) }
t0.tileset = png.("Tilesets",ts.tileset_name) or raise "no tileset #{ts.tileset_name}"
7.times { |i| t0.autotiles[i] = png.("Autotiles",ts.autotile_names[i]) }
t0.map_data=map.data; t0.priorities=ts.priorities
t0.terrain_tags=ts.terrain_tags if t0.respond_to?(:terrain_tags=)
out=Bitmap.new(Graphics.width,Graphics.height)
shot=->{ out.clear
  Sprite::ALL.select{|s| s.visible && s.bitmap && !s.bitmap.disposed? && s.opacity>0}.sort_by{|s|[s.z,s.n]}.each{|s| r=s.src_rect
    out.blt(s.x.to_i-s.ox.to_i,s.y.to_i-s.oy.to_i,s.bitmap,r) }
  out.raw }
W=map.width*32-Graphics.width; H=map.height*32-Graphics.height
x,y=[W/2/32*32,0].max,[H/2/32*32,0].max
n=cfg["steps"]||400
walk=[]
{r:[4,0],d:[0,4],l:[-4,0],u:[0,-4],R:[8,0],D:[0,8],L:[-8,0],U:[0,-8],q:[8,8],z:[-8,-8],s:[0,0]}.values_at(*(cfg["walk"]||"rdluRDLUqzs").chars.map(&:to_sym)).each{|m| n.times{walk<<m}}
worst=[0,0]; tot=0; slow=[]
walk.each_with_index do |(dx,dy),i|
  Graphics.frame_count += cfg["skip"] && i%cfg["skip"]==cfg["skip"]-1 ? 12 : 1
  x+=dx;y+=dy
  x,y=x.clamp(-64,[W,0].max+64),y.clamp(-64,[H,0].max+64) unless cfg["free"]
  if i%1500==1499 then x,y=(i*37)%([W,1].max)/32*32,(i*91)%([H,1].max)/32*32 end
  Bitmap.copies = 0; t0.ox=x;t0.oy=y
  if mode=="fresh" then t0.repaintAutotiles; t0.instance_variable_set(:@firsttime,true); t0.instance_variable_set(:@oldOx,nil) end
  t0.update
  c=Bitmap.copies; tot+=c; slow<<i if c>1000; worst=[c,i] if c>worst[0] && i>5 && i%1500!=1499
  s=shot.()
  puts "#{i} #{x} #{y} #{Digest::MD5.hexdigest(s)}"
  if ENV["DUMP"] && ENV["DUMP"].to_i==i then File.binwrite("dump-#{mode}.rgba",s) end
end
$stderr.puts "#{mode}: map #{map.width}x#{map.height} frames #{walk.size} copies avg #{tot/walk.size} worst #{worst} over1000: #{slow.size}"
