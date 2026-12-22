# Rendere compatibile un gioco nuovo

La scheda unica, in ordine, di tutto ciò che si fa per un gioco nuovo. Raccoglie quello che abbiamo imparato sui primi 13 giochi (dicembre 2026). Quando un gioco insegna un controllo nuovo, va aggiunto qui, nel punto giusto, insieme al test automatico se si può.

Regole fisse:
- Nessun gioco, ROM, patch o BIOS va nel repo o in chiaro su GitHub. Si salvano solo log e screenshot.
- Non si toccano i file del gioco. Ogni correzione va nel preload (`win32_wrap.rb`) e si attiva solo per quel gioco, oppure va nelle correzioni comuni se serve a tutti.
- Si correggono anche i bug del gioco originale (scelta di Nello, 20/12).
- Prima Android, poi iPhone. Le prove si fanno sull'emulatore e sul simulatore; a Nello resta solo la prova finale.

## 1. Riconoscere il gioco

- [ ] Che cos'è? RPG Maker XP con Essentials (quale versione: 16-18 o 19-21), un altro RPG Maker, GBA o DS.
- [ ] La patch: zip normale, installatore Windows (.bat, rifatto da `AdaptivePatch`), xdelta, IPS, UPS o BPS. Attenzione a chi sceglie per errore `INSTALLA ITALIANO.bat` come patch: l'app lo segnala.
- [ ] Gli archivi si aprono tutti (zip annidati, rar, 7z, Deflate64), e i nomi accentati restano giusti (NFC su iOS, Android 16).
- [ ] Copertina (SteamGridDB o `Graphics/Titles`) e titolo in Libreria. Per GBA e DS il titolo interno può essere sbagliato: si usa Rinomina, e "Pokémon" non va mai aggiunto in automatico.
- [ ] `mkxp.json` del gioco (se c'è): opzioni che il nostro motore ignora o deve rispettare.
- [ ] Gli script stanno in `Data/Scripts.rxdata`, in file `.rb` o in un archivio proprio (come Xenoverse con `Scripts.xvd`)? Le correzioni vanno applicate dove li legge il gioco.

## 2. Controllo statico (sul PC, senza avviare)

Strumenti: `engine/ios/test/compat/static`.

- [ ] Ogni immagine e suono citato da mappe, eventi e script esiste nello zip: maiuscole, estensione, nomi simili (`assets.py`, `near.py`).
- [ ] MIDI: c'è un SoundFont nel gioco, altrimenti si usa quello di riserva (`mid.py`).
- [ ] Gli script degli eventi compilano, anche con Ruby 1.8 (`evs.py`; casi noti: `_I` a capo, `:le/ft`, `:INTL`). Si correggono con `EVENT_SLIPS`.
- [ ] Nessuna chiamata a funzioni Windows senza sostituto (Win32API, `Game.ini`, F-key, `system`, `openssl`, rete e Discord).
- [ ] Essentials 20 e 21: tempi legati al delta (`RetrodexDelta`) e vecchie API usate dai plugin (`RetrodexOldApi`).

## 3. Prova automatica nel gioco

Strumenti: `engine/ios/test/compat/ingame`, su Android con `run.sh`, `all.sh` e `seq.sh`, su iPhone con `qa_ios.sh` dentro `ios-games.yml`.

- [ ] `names`: ogni metodo o costante usato dagli script esiste (Ruby, RGSS, mkxp-z).
- [ ] `maps`: tutte le mappe, con screenshot, senza chiusure e senza blocchi oltre 150 s. Ripartire dalla mappa dopo se il gioco si chiude.
- [ ] `play`: lotte selvatiche e con allenatori, menu, Borsa, negozio, PC (deposito di Pokémon e strumenti, Ritira, Getta, Ordina, Annulla), nomi, uova, evoluzione.
- [ ] `data`, `audio`, `images`: ogni sprite di specie e strumento, ogni BGM, ME, BGS e SE, ogni immagine.
- [ ] `snap` e `strip`: cattura dello schermo (effetti di inizio lotta) e sprite animati o bitmap molto grandi.
- [ ] Salvataggio: salva, chiudi, riapri e carica. Funziona anche con un salvataggio di un'altra versione del gioco (`RetrodexSaveCheck`, un solo messaggio chiaro). Su RPG il file si scrive sia nella cartella salvataggi sia accanto a `Game.ini`.
- [ ] Uscita in Libreria e secondo avvio dello stesso gioco, poi di un altro gioco (iOS: un solo processo, Ruby va ripulito).
- [ ] Mappe di prova irraggiungibili lasciate dagli autori: si segnalano, non si correggono.

## 4. Prova severa a mano (Nello, 20/12)

- [ ] Aprire OGNI menu e sottomenu. Dopo ogni uscita, verificare che tutti i tasti rispondano ancora (caso GS Vitro: tasti bloccati dopo PC > Strumenti).
- [ ] Testo libero (nomi, appunti): A conferma, B cancella, e la tastiera del telefono funziona.
- [ ] Minigiochi, mappa della regione, zoom, Box del PC, pagina successiva.
- [ ] Rotazione del telefono durante il gioco e ritorno alla Libreria dal menu ☰.

## 5. Tasti e comandi

- [ ] Ogni tasto PC usato dal gioco ha un tasto del telefono: F-key, JUMPUP/JUMPDOWN, tasti lettera. Elenco nel preload del gioco, con le correzioni comuni DOPO le patch del gioco.
- [ ] I TESTI del gioco che nominano un tasto parlano del tasto del telefono (`RetrodexKeyTexts`).
- [ ] La pagina "Comandi" del gioco (`RetrodexKeysPage`) ha le sue righe nelle 4 lingue (it, en, es, fr). Compare al primo avvio su un dispositivo, poi con F1 o dal menu.
- [ ] Le schermate dei controlli PC del gioco sono sostituite da quella dei tasti del telefono (Opalo, Reborn, Fire Ash).
- [ ] Con un controller collegato i tasti sono gli stessi del telefono, e i testi seguono quello che si sta usando.
- [ ] Controllare che la frase sostituita con `RetrodexSource.apply` compaia una volta sola: si sostituisce solo la PRIMA.

## 6. Solo GBA e DS

- [ ] Importazione con la patch, CRC della ROM base giusta (Unbound: Fire Red U 1.0).
- [ ] Gioco a 60 fps, audio, 3 slot di stato rapido con miniatura, "Continua" che riprende da dove eri, "Ricomincia da capo".
- [ ] Uscire MENTRE il gioco salva non lascia un file a metà (`engine/handheld/test/slow-save.s`).
- [ ] DS: rotazione libera anche durante il caricamento, touch nel punto giusto in verticale e in orizzontale. Gli eventi a orario (RTC) funzionano.

## 7. iPhone

- [ ] Cifrare il gioco con la chiave 2 e caricarlo SOLO nel repo privato `retrodex-test-files`, release `ios-test-games`.
- [ ] Aggiungere lo slug a `engine/ios/test/GAMES`. La prova gira su al massimo 2 Mac, 3 giochi per Mac.
- [ ] Rivedere screenshot, log e `problems.txt` (release `ios-games-shots`) e i crash (`ips_summary.py`).
- [ ] Problemi solo iOS già visti: Ruby senza openssl, nomi NFD, cartelle vuote negli zip, `/private/var` contro `/var`.

## 8. Prima di dire "fatto"

- [ ] Passare la lista `/controllo-completo.md` della memoria del progetto: dispositivi, comandi, stati vuoti, errori, chi gioca già, lingue, coerenza, crediti.
- [ ] Un test automatico per ogni bug corretto (`modules/retrodex-engine/test/retrodex_games_test.rb`).
- [ ] Correzione solo JS o preload: OTA (android e ios, canale preview). Correzione nativa: nuova APK, AAB e TestFlight dallo stesso commit.
- [ ] Dopo l'OTA, segnare come risolti i rapporti errori (`retrodex.resolve`).
- [ ] Elenco delle prove fatte e di quelle NON fatte, scritto a Nello in parole semplici.

## Stato dei giochi

Aggiornare a ogni giro di prove. ✓ = prova completa superata.

| Gioco | Tipo | Android | iPhone |
|---|---|---|---|
| Re:Union | Essentials 20/21 | ✓ | ✓ (lotte con allenatori da provare a mano) |
| Opalo | Essentials + installatore | ✓ | ✓ |
| Reborn | Essentials 19 | ✓ | ✓ |
| Fire Ash | Essentials | ✓ | ✓ |
| Unbreakable Ties | Essentials | ✓ | ✓ |
| Xenoverse | Essentials (Scripts.xvd) | ✓ | ✓ |
| Z | Essentials | ✓ | ✓ |
| Desolation | Essentials | ✓ | ✓ |
| GS Vitro | Essentials | ✓ | ✓ |
| This Gym of Mine | Essentials 20 | ✓ | ✓ |
| This Gym of Mine RankUp | Essentials 20 | ✓ | ✓ |
| Unbound | GBA + UPS | ✓ | ✓ |
| Origin HG | DS | ✓ | ✓ |

Ultimo giro iPhone in corso il 22/12 (nuovo `ios-games.yml`): la colonna va riconfermata a fine giro.
