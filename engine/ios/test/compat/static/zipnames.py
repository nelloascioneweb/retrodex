import zipfile,sys,collections
B=r'<GAMES_DIR>'
Z={'reunion':[B+r'\Pokemon Reunion\Pokémon Reunion Trilogie 3.8.0.zip',B+r'\Pokemon Reunion\Pokemon Reunion - Patch Italiana by itsDEEZ.zip'],
'opalo':[B+r'\Pokemon Opalo\OPALO V2.11.zip',B+r'\Pokemon Opalo\Pokemon Opalo - Patch Italiana v1.6 by itsDEEZ.zip'],
'fireash':[B+r'\Pokemon Fire Ash\Pokemon Fire Ash 3.7.1.zip'],'reborn':[B+r'\Pokemon Reborn\Reborn-19.5.0-windows.zip'],
'ut':[B+r'\New folder\Pokemon Unbreakable Ties 4.9.1 (ENG).zip']}
for k,v in Z.items():
  for z in v:
    f=zipfile.ZipFile(z); n=[i for i in f.infolist() if not i.is_dir()]
    na=[i for i in n if any(ord(c)>127 for c in i.filename)]
    low=collections.Counter(i.filename.lower() for i in n)
    print(k,z.split('\\')[-1].encode('ascii','replace'),len(n),'non-ascii',len(na),'utf8flag',sum(1 for i in na if i.flag_bits&0x800),'dup-case',[x for x,c in low.items() if c>1][:5])
    for i in na[:70]: print('   ',ascii(i.filename))
    open(f'zip_{k}_{v.index(z)}.txt','w',encoding='utf-8').write('\n'.join(i.filename for i in n))
