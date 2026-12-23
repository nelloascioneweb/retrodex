# Writes an invented game and patch as RPG Maker does ("make"), then reads the patched game ("read").
$stdout.binmode # the same line ends on Windows
require 'zlib'
require 'fileutils'
what, root = ARGV
class OrderedHash < Hash
  def self._load(s)
    o = new
    k, v = Marshal.load(s)
    k.each_with_index { |x, i| o[x] = v[i] }
    o
  end

  def _dump(_)
    Marshal.dump([keys, values])
  end
end
def oh(h)
  o = OrderedHash.new
  h.each { |k, v| o[k.b] = v.b }
  o
end
def w(f, o)
  FileUtils.mkdir_p(File.dirname(f))
  File.binwrite(f, Marshal.dump(o))
end
def lists(first, colours, places)
  a = Array.new(22)
  a[0] = [oh({}), first]
  a[1] = [''.b, *colours.map(&:b)]
  a[21] = places.map(&:b)
  a
end
if what == 'make'
  hi = 'Hola amigo, bienvenido a mi casa!'
  gold = 'Tienes \v[1] monedas de oro'
  w("#{root}/game/Data/messages.dat",
    lists(oh('Hola amigo, bienbenido a mi casa!' => 'x', gold => 'x', 'Frase nueva del todo aqui' => 'Frase nueva del todo aqui'), %w[Rojo Azul], %w[Ruta Pueblo]))
  w("#{root}/p/file/Data/messages.dat",
    lists(oh(hi => 'Ciao amico, benvenuto a casa mia!', gold => 'Hai \v[1] monete'), %w[Rosso Blu], %w[Percorso Citta]))
  w("#{root}/p/liste_spagnole.dat", lists(oh(hi => hi, gold => gold), %w[Rojo Azul], %w[Ruta Pueblo]))
  z = ->(s) { Zlib::Deflate.deflate(s).b }
  w("#{root}/game/Data/Scripts.rxdata", [
    [1, 'PSystem_System'.b, z.("if x\r\n  pbLoadMessages(LANGUAGES[0])\r\nend\r\n")],
    [2, 'Menu'.b, z.("  t = \"Mochila\"\r\n  y(\"Una frase larga aqui\")\r\n")]
  ])
  w("#{root}/game/Data/MapInfos.rxdata", 1 => 'Ruta'.b, 2 => 'Otro'.b)
  w("#{root}/game/Data/Map001.rxdata", ['Cartel: Pueblo'.b, 7, 1.5, :sym, :sym, 5_000_000_000])
else
  read = ->(f) { Marshal.load(File.binread("#{root}/game/Data/#{f}")) }
  m = read.('messages.dat')
  puts m[0][1].values, m[1][1], m[21][0]
  read.('Scripts.rxdata').each { |s| print Zlib::Inflate.inflate(s[2]) }
  p read.('MapInfos.rxdata').values, read.('Map001.rxdata')
end
