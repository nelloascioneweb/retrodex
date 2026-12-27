# Aggiornamento vero 0.2.21 → 0.2.22: due giochi con cartella interna «Game»

File pronti in `/mnt/project-files/0.2.22/prova-aggiornamento/`: `Prova Rossa.zip`, `Prova Blu.zip` e `stato.sh` (solo lettura). I due giochi sono nostri, fatti di uno script: a ogni partita aggiungono 1 al salvataggio («plays 1», «plays 2»…) e si chiudono da soli. Cartella interna «Game» in tutti e due, titoli diversi.

## Prima di iniziare
- Solo su un emulatore, mai su un telefono o su `emulator` con dati di Nello. Se Retrodex è già installato con giochi o partite, usare un altro emulatore: **non disinstallare e non cancellare i dati**.
- Nessun accesso al cloud nell'app.
- Serve `adb root` (immagine «Google APIs»; quella «Google Play» lo rifiuta). Senza root le cartelle non si leggono: vedi «Senza root».
- Con più dispositivi collegati aggiungere sempre `-s <seriale>` ad adb. In Git Bash prima: `export MSYS_NO_PATHCONV=1`.
- I due APK, 0.2.21 pubblicata e 0.2.22 finale, devono avere la stessa firma (`apksigner verify --print-certs`).

## A. Con la 0.2.21
1. `adb install retrodex-0.2.21.apk` (su un emulatore x86_64: `adb install --abi arm64-v8a …`).
2. `adb push "Prova Rossa.zip" /sdcard/Download/` e lo stesso con `"Prova Blu.zip"`; `adb push stato.sh /data/local/tmp/`.
3. Dall'app: Aggiungi → Prova Rossa.zip → Importa, poi Gioca. Se si apre la pagina dei comandi, un tocco la chiude. Aspettare che il gioco si chiuda da solo.
4. Lo stesso con Prova Blu, poi ancora una partita con Prova Rossa.
5. Chiudere l'app: `adb shell am force-stop io.github.nelloascioneweb.retrodex`.
6. `adb root`, poi `adb shell sh /data/local/tmp/stato.sh > prima.txt`.

**Deve risultare** (è il difetto, e conferma che la prova è valida): nessun `save-folders.txt`; una sola cartella `saves/Game`, con «plays 3»; copie solo in `save-backups/Game`. Se il numero non è 3 o le cartelle sono due, la prova non è valida: rifare la parte A.

## B. Aggiornamento
1. `adb install -r retrodex-0.2.22.apk` (stesso `--abi` di prima). Mai `uninstall`, mai `pm clear`.
2. Aprire l'app, aspettare che la Libreria mostri i due giochi, circa 10 secondi. Non giocare ancora.
3. Force-stop, poi `stato.sh > dopo.txt`.

**Deve risultare:**
- `save-folders.txt` con due righe: `Prova Blu` → `Game` e `Prova Rossa` → `Game 2`.
- `saves/Game` e `saves/Game 2` con gli stessi file, tutti e due «plays 3».
- `save-backups/Game` e `save-backups/Game 2` con le stesse copie, stesso numero di `prima.txt`.
- `art`: se in `prima.txt` c'era `art/Game`, ora anche `art/Game 2` con gli stessi file. Se era vuota, si salta.
- Ogni riga di `prima.txt` in `saves` e `save-backups` c'è ancora identica (impronta, dimensione, data), e la sua copia in `Game 2` ha impronta, dimensione e data uguali.
- Nessuna cartella che finisce con `.part`, nessun `Game 3`.

## C. I due giochi sono davvero separati
1. Una partita con Prova Rossa, force-stop, `stato.sh > rossa.txt`: `saves/Game 2` «plays 4», `saves/Game` ancora «plays 3».
2. Una partita con Prova Blu, force-stop, `stato.sh > blu.txt`: `saves/Game` «plays 4», `saves/Game 2` ancora «plays 4».
3. `save-folders.txt` uguale a quello di `dopo.txt`.

## È un fallimento se
- un gioco riparte da «plays 1», o un numero scende;
- una riga di `prima.txt` in `saves` o `save-backups` manca o è cambiata in `dopo.txt`;
- una partita in un gioco cambia il numero dell'altro;
- resta una cartella `.part` o compaiono altre cartelle dopo riaperture dell'app;
- la Libreria non si apre, manca un gioco, o un gioco non parte;
- un salvataggio dice `bad …`: è un errore del motore, copiare il testo.

In questi casi fermarsi, tenere l'emulatore com'è e mandare i quattro file di testo a «Separare i salvataggi dei giochi omonimi».

## Senza root
Il numero si vede anche nel gioco: all'avvio scrive «Played N times», con N uguale alle partite già salvate. Dopo l'aggiornamento Prova Rossa deve dire «Played 3 times» e poi Prova Blu ancora «Played 3 times» (se dice 4, dividono ancora). Le copie si vedono in ⋯ → «Copie di sicurezza» di ogni gioco. Date e cartelle così non sono verificate: scriverlo nell'esito.

## Pulizia
Solo se l'emulatore era vuoto all'inizio: eliminare i due giochi dall'app. Togliere i due zip da Download e `stato.sh` da `/data/local/tmp`.

_Non provato prima: i passi vengono dal codice delle due versioni e dalla prova automatica «same-names», che ricrea a mano la situazione della 0.2.21._
