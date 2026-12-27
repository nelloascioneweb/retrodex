import sys,os
rows=[];bad=0
# table.py OUT game...: OUT/game/qa/game/uno.txt, sorted from the worst; exit 1 if a part is heavy or did not run
for g in sys.argv[2:]:
    p=f'{sys.argv[1]}/{g}/qa/{g}/uno.txt'; got=set(); cur=None
    for l in (open(p,encoding='utf8',errors='replace').read().split('\n') if os.path.exists(p) else []):
        f=l.split('\t')
        if len(f)>=9 and not l.startswith(' '): cur=[g]+f+[[]]; rows.append(cur); got.add(f[0])
        elif cur and l.strip(): cur[-1].append(l)
    for n in ('camminata','cambio','lotta','menu'):
        if n not in got: rows.append([g,n,'NON PARTITA','0','0','0','0','0','0','','nessun risultato',[]])
rows.sort(key=lambda r:(-float(r[4])))
def show(t,rs,lines):
    print('\n== '+t)
    for r in rs:
        print(' | '.join(str(x) for x in r[:11])[:230]+('' if r[2]!='NON PARTITA' else ' '+str(r[10])[:150]))
        if lines: [print('     '+x.strip()[:170]) for x in r[-1][:4]]
print('gioco | parte | esito | fotogrammi | ms medi | p95 | max | oltre tempo | tanti/copie max/nuove max | per fotogramma')
show('SOPRA SOGLIA',[r for r in rows if r[2]=='PESANTE'],1)
show('PARTI NON PARTITE',[r for r in rows if r[2]=='NON PARTITA'],0)
show('SOTTO SOGLIA',[r for r in rows if r[2]=='ok'],0)
bad=[r for r in rows if r[2]!='ok']; print(len(bad),'parti non buone su',len(rows)); sys.exit(1 if bad else 0)
