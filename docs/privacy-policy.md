# Retrodex – Privacy Policy

_Last updated: 27 December 2026 (iPhone and iPad)_ · [Italiano più sotto](#informativa-sulla-privacy-italiano)

Retrodex is a free, open-source app (GPL v3) for playing games made with
RPG Maker XP, GBA and DS games that you already own. It is developed by niohammer as a hobby
project. This page explains which data the app sends over the internet and why.

## In short

- No ads, no tracking, nothing that follows what you do. No account is needed.
- Your games and patches stay on your device. They are never uploaded.
- Your saves stay on your device too, unless **you** choose to sign in to keep a
  copy in the cloud and continue on another device. You can delete it any time.
- The app sends only anonymous technical error reports (you can turn them off),
  how smoothly RPG Maker games run on your phone model (you can turn it off),
  an anonymous "I'm online" signal for the players counter (you can turn it off),
  game titles to find cover art, and update checks.
- On iPhone and iPad, in an up-to-date app, error reports, smoothness and the online signal
  start only if **you** say yes to the question at the first start.
- Notifications on the phone arrive only if **you** say yes. You can turn them off.

## What the app sends

### 1. Error reports (optional)

When something goes wrong (a game that does not start, a failed import, a crash),
Retrodex sends a technical report so the problem can be fixed. A report contains:

- the error message and the last lines of the technical log;
- what you write, if you choose "Report a problem" in a game's menu (this one is sent even with automatic reports turned off);
- the name of the game folder, the game title and the name of the translation patch, if any;
- the versions of the app, of the update and of the game engine;
- the phone model (for example "OPPO CPH2659" or "iPhone13,3") and the version of Android, iOS or iPadOS (on a PC, only the Windows version);
- a random installation ID, created by the app, that is not linked to you,
  your Google or Apple account or your phone's hardware identifiers.

Reports **never** contain your saves, game files, name, e-mail, contacts,
location, Google or Apple account. They are sent over an encrypted connection (HTTPS)
and stored in a database hosted by Supabase, which processes them on our behalf.
Only the developer can read them. Reports are used only to fix bugs and are
never sold or shared with anyone.

You can turn error reports off at any time in **Settings → Error reports**.

### 2. Cover art

To show a cover for your games, Retrodex sends the **game title** to our server,
which looks it up on [SteamGridDB](https://www.steamgriddb.com/) and returns the
pictures. Only the title is sent. You can also pick a cover from your phone instead.

### 3. Players online counter (optional)

Settings shows how many people have Retrodex open right now. While the app or
a game is open it sends, about once a minute, only:

- a random code created each time the app starts (different from the
  installation ID of error reports), kept on the phone only while you are in a
  game, so the app can close that session when you come back;
- whether you are inside a game.

Nothing else is sent: no game names, phone model or other data. The server keeps
only that code, the "in a game" flag and the time of the last signal, and
deletes it when you leave the app or at the latest 3 hours later. You can turn
it off in **Settings → Players online → Count me too**; the counter stays visible.

### 4. App updates

Retrodex checks for small updates of the app (Expo EAS Update). The update server
receives the app version and the platform (Android or iOS), as with any app download.
New versions come from Google Play or the App Store, if you got Retrodex there.

The Windows and Mac apps look on GitHub for newer versions and corrections and download
them from there. GitHub receives only what any download sends, such as the IP address.

If you turn on the subtitles of a game, the app downloads the files of that language from GitHub, once.
The translation is made on your device: the words of your games are not sent anywhere.

### 5. Account and cloud saves (only if you sign in)

Signing in is optional: without it nothing in this section is sent and the app
works in full. If you sign in with Google or Apple, our server keeps:

- your **e-mail address**, as given by Google or Apple (with Apple you can hide the
  real one): it is only shown to you in the app, so you know which account you
  are using. We never write to you and never give it to anyone;
- a code made from your Google or Apple account number, to recognise you at the
  next sign-in. We never see your password, contacts or anything else;
- **copies of your save files**: the last one and up to five earlier ones, plus the last one of each device, for each
  game, with the game's title, a technical fingerprint of its version and patch,
  the date and the kind of device they come from;
- for each device you signed in on: its kind (for example "Android phone") and
  the last day it was used. Sign-ins not used for 180 days are deleted.

The data travels over HTTPS and is stored by Cloudflare, which processes it on our
behalf. It is used only to give you your saves back, and is never sold or shared.

### 6. Notifications on the phone (only if you say yes)

Retrodex can send you a notification when there is news on a problem you had (one you
reported, or an error that Retrodex sent us by itself) and, separately, when a new version is out (Android only). It asks you first, and
nothing in this section is kept before you say yes. If you do, our database at
Supabase keeps:

- the **notification code** of the app on your phone, which is needed to deliver
  the notification;
- the installation ID of error reports, to know which reports came from your phone;
- the language, the time zone difference (so nothing arrives at night), the
  version of the app and where it comes from (GitHub, Google Play or App Store);
- which of the two notifications you want.

Each notification goes from our database to **Expo**, which hands it to **Google**
(Firebase Cloud Messaging) on Android or to **Apple** on iPhone, and they deliver it.
They receive the notification code and the text, which never contains the name of the game or
what you wrote. To create the code, Google's service also uses an identifier of this
installation and technical data such as the version of the app and of Android.

There is no advertising in notifications. You can turn them off in
**Settings → Notifications**: when both are off, our database deletes the code of your phone.
Codes of phones that have not opened Retrodex for 180 days are deleted too, and the
list of notifications sent is deleted after 30 days.

As for any internet connection, the servers above see your IP address; it is not
stored together with error reports, with the smoothness of the games or with your account.

### 7. How smooth the games are (optional, phones and tablets)

A test computer cannot tell whether a game is slow on a real phone. After you play an
RPG Maker game for at least a minute, Retrodex sends only:

- the title that the game gives itself (never a name you gave it);
- the phone model (for example "OPPO CPH2659" or "iPhone13,3") and the version of the app;
- how many frames were drawn in how much playing time, in total, while walking and in
  battles, and how many of them came late.

It does **not** send the installation ID, any other code, your saves, where you are in the
game or the time you played. Our database at Supabase does not even keep the single session:
it adds the numbers to a total for that day, game, phone model and app version. We use the
totals only to find and fix slow games, and never sell or share them. They are deleted
after 90 days.

You can turn it off at any time in **Settings → Error reports → Send how smooth games are**.
If you had already turned error reports off, this starts turned off too.

## Permissions

- **Internet**: error reports, how smooth the games are, players online counter, cover art, updates and, if you sign in, cloud saves.
- **Notifications**: asked only if you want to know when a problem you had is fixed or a new version is out.
- **Vibration**: feedback of the on-screen buttons.
- **Bluetooth** (iPhone and iPad): only to connect wireless game controllers.
- Games, patches and covers are chosen by you with the system's file picker; the app
  has no access to your other files.

## Children

Retrodex is not directed to children under 13 and does not knowingly collect
data from them.

## Deleting your data

Retrodex (on Google Play and the App Store: "Retrodex: Retro RPG Player") keeps on its side only the
error reports described above, the daily totals of how smooth the games are (which cannot be
traced back to anyone), for at most 3 hours the anonymous code of the
players counter, if you said yes to notifications the code of your phone and, if you
signed in, your account and your cloud saves.

- **Delete your account**: in the app, **Settings → Account → Delete account**, or
  from the web page "Delete your Retrodex account" linked on Google Play. The
  e-mail, the sign-ins and every save in the cloud, earlier versions included, are
  deleted at once and for good. The saves on your devices stay where they are.

- **Automatic deletion**: every error report is deleted automatically 90 days
  after it is received, and so are the totals of how smooth the games are.
- **Stop sending reports**: turn off **Settings → Error reports** in the app.
  Nothing more is sent from that moment.
- **Stop notifications**: turn both off in **Settings → Notifications**. The code of
  your phone is deleted.
- **Ask to delete your reports now**: write to the developer e-mail shown on the
  Google Play page of Retrodex, with your phone model and the approximate date of
  the problem. All matching error reports are deleted within 30 days and we
  confirm by e-mail.

For any other question, write to the same e-mail or open an issue on
[GitHub](https://github.com/nelloascioneweb/retrodex/issues).

## Changes

If this policy changes, the new version will be published on this page with a
new date.

---

# Informativa sulla privacy (italiano)

_Ultimo aggiornamento: 27 dicembre 2026 (iPhone e iPad)_

Retrodex è un'app gratuita e open source (GPL v3) per giocare ai giochi creati con
RPG Maker XP e ai giochi GBA e DS che possiedi già. È sviluppata da niohammer come progetto amatoriale.
Questa pagina spiega quali dati l'app invia su internet e perché.

## In breve

- Nessuna pubblicità, nessun tracciamento, niente che segua quello che fai. L'account non è necessario.
- Giochi e patch restano sul tuo dispositivo e non vengono mai caricati.
- Anche i salvataggi restano sul tuo dispositivo, a meno che **tu** non scelga di
  accedere per tenerne una copia nel cloud e continuare su un altro dispositivo.
  Puoi cancellarla quando vuoi.
- L'app invia solo rapporti di errore tecnici anonimi (disattivabili), quanto sono
  fluidi i giochi RPG Maker sul tuo modello di telefono (disattivabile), un segnale
  anonimo "sono online" per il contatore dei giocatori (disattivabile), i titoli
  dei giochi per cercare le copertine e i controlli degli aggiornamenti.
- Su iPhone e iPad, con l'app aggiornata, rapporti di errore, fluidità e segnale
  "sono online" partono solo se **tu** dici di sì alla domanda del primo avvio.
- Le notifiche sul telefono arrivano solo se **tu** dici di sì. Puoi spegnerle.

## Cosa invia l'app

### 1. Rapporti di errore (facoltativi)

Quando qualcosa va storto (un gioco che non parte, un'importazione fallita, una
chiusura improvvisa), Retrodex invia un rapporto tecnico per poter correggere il
problema. Contiene:

- il messaggio di errore e le ultime righe del log tecnico;
- quello che scrivi tu, se scegli «Segnala un problema» nel menu di un gioco (parte anche con i rapporti automatici spenti);
- il nome della cartella del gioco, il titolo del gioco e il nome dell'eventuale patch di traduzione;
- le versioni dell'app, dell'aggiornamento e del motore di gioco;
- il modello del telefono (per esempio "OPPO CPH2659" o "iPhone13,3") e la versione di Android, iOS o iPadOS (su PC solo la versione di Windows);
- un codice di installazione casuale, creato dall'app, non collegato a te, al tuo
  account Google o Apple o agli identificativi del telefono.

I rapporti **non** contengono mai salvataggi, file dei giochi, nome, e-mail,
contatti, posizione, account Google o Apple. Viaggiano su connessione cifrata (HTTPS) e
sono conservati in un database ospitato da Supabase, che li tratta per nostro
conto. Solo lo sviluppatore può leggerli. Servono solo a correggere gli errori e
non vengono mai venduti né condivisi.

Puoi disattivarli in qualsiasi momento in **Impostazioni → Rapporti di errore**.

### 2. Copertine

Per mostrare la copertina dei giochi, Retrodex invia il **titolo del gioco** al
nostro server, che la cerca su [SteamGridDB](https://www.steamgriddb.com/) e
restituisce le immagini. Viene inviato solo il titolo. Puoi anche scegliere una
copertina dal telefono.

### 3. Contatore dei giocatori online (facoltativo)

Le Impostazioni mostrano quante persone hanno Retrodex aperta in questo momento.
Mentre l'app o un gioco sono aperti invia, circa una volta al minuto, solo:

- un codice casuale creato a ogni avvio dell'app (diverso dal codice di
  installazione dei rapporti di errore), salvato sul telefono solo mentre sei in
  un gioco, per chiudere quella sessione quando torni nell'app;
- se sei dentro un gioco.

Non viene inviato nient'altro: niente nomi dei giochi, modello del telefono o
altri dati. Il server conserva solo quel codice, l'indicazione "in gioco" e l'ora
dell'ultimo segnale, e li cancella quando esci dall'app o al massimo dopo 3 ore.
Puoi disattivarlo in **Impostazioni → Giocatori online → Conta anche me**; il
contatore resta visibile.

### 4. Aggiornamenti

Retrodex controlla i piccoli aggiornamenti dell'app (Expo EAS Update). Il server
riceve la versione dell'app e la piattaforma (Android o iOS), come per qualsiasi
download. Le versioni nuove arrivano da Google Play o dall'App Store, se hai preso Retrodex lì.

Le app per Windows e Mac cercano su GitHub versioni più recenti e correzioni e le
scaricano da lì. GitHub riceve solo ciò che ogni download invia, come l'indirizzo IP.

Se accendi i sottotitoli di un gioco, l'app scarica da GitHub i file di quella lingua, una volta sola.
La traduzione avviene sul tuo dispositivo: le parole dei tuoi giochi non vengono inviate a nessuno.

### 5. Account e salvataggi nel cloud (solo se accedi)

L'accesso è facoltativo: senza, niente di quanto scritto qui viene inviato e l'app
funziona per intero. Se accedi con Google o Apple, il nostro server conserva:

- il tuo **indirizzo e-mail**, come lo dà Google o Apple (con Apple puoi nascondere
  quello vero): serve solo a mostrarti nell'app quale account stai usando. Non ti
  scriviamo mai e non lo diamo a nessuno;
- un codice ricavato dal numero del tuo account Google o Apple, per riconoscerti
  all'accesso successivo. Non vediamo mai la password, i contatti o altro;
- le **copie dei tuoi salvataggi**: l'ultima e fino a cinque precedenti, più l'ultima di ogni dispositivo, per ogni
  gioco, con il titolo del gioco, un'impronta tecnica della versione e della patch,
  la data e il tipo di dispositivo da cui arrivano;
- per ogni dispositivo da cui hai fatto l'accesso: il tipo (per esempio "Telefono
  Android") e l'ultimo giorno di uso. Gli accessi non usati per 180 giorni vengono
  cancellati.

I dati viaggiano su HTTPS e sono conservati da Cloudflare, che li tratta per nostro
conto. Servono solo a ridarti i tuoi salvataggi e non vengono mai venduti né condivisi.

### 6. Notifiche sul telefono (solo se dici di sì)

Retrodex può mandarti una notifica quando ci sono novità su un problema che hai avuto
(segnalato da te, o un errore che Retrodex ci ha inviato da solo) e, separatamente, quando esce una nuova versione (solo su Android). Te lo chiede prima, e
finché non dici di sì non viene conservato niente di quanto scritto qui. Se accetti, il nostro
database su Supabase conserva:

- il **codice per le notifiche** dell'app sul tuo telefono, necessario per consegnarle;
- il codice di installazione dei rapporti di errore, per sapere quali rapporti arrivano dal tuo telefono;
- la lingua, la differenza di fuso orario (così non arriva niente di notte), la
  versione dell'app e da dove arriva (GitHub, Google Play o App Store);
- quali delle due notifiche vuoi.

Ogni notifica va dal nostro database a **Expo**, che la passa a **Google** (Firebase
Cloud Messaging) su Android o ad **Apple** su iPhone, e sono loro a consegnarla. Ricevono il
codice per le notifiche e il testo, che non contiene mai il nome del gioco né quello che hai
scritto. Per creare il codice, il servizio di Google usa anche un identificativo di questa
installazione e dati tecnici come la versione dell'app e di Android.

Nelle notifiche non c'è pubblicità. Puoi spegnerle in **Impostazioni → Notifiche**:
quando sono spente tutte e due, il nostro database cancella il codice del tuo telefono. Vengono
cancellati anche i codici dei telefoni che non aprono Retrodex da 180 giorni, e l'elenco delle
notifiche inviate viene cancellato dopo 30 giorni.

Come per ogni connessione a internet, i server vedono il tuo indirizzo IP, che non
viene salvato insieme ai rapporti di errore, alla fluidità dei giochi né all'account.

### 7. Fluidità dei giochi (facoltativa, telefoni e tablet)

Un computer di prova non sa dire se un gioco è lento su un telefono vero. Dopo che hai
giocato per almeno un minuto a un gioco RPG Maker, Retrodex invia solo:

- il titolo che il gioco si dà da solo (mai un nome dato da te);
- il modello del telefono (per esempio "OPPO CPH2659" o "iPhone13,3") e la versione dell'app;
- quante immagini sono state disegnate in quanto tempo di gioco, in tutto, camminando e in
  lotta, e quante sono arrivate in ritardo.

**Non** invia il codice di installazione né altri codici, i salvataggi, a che punto sei del
gioco o l'orario in cui hai giocato. Il nostro database su Supabase non conserva nemmeno la
singola partita: aggiunge i numeri al totale di quel giorno, gioco, modello di telefono e
versione dell'app. I totali servono solo a trovare e sistemare i giochi lenti e non vengono
mai venduti né condivisi. Vengono cancellati dopo 90 giorni.

Puoi disattivarla in qualsiasi momento in **Impostazioni → Rapporti di errore → Invia la
fluidità dei giochi**. Se avevi già spento i rapporti di errore, parte spenta anche questa.

## Permessi

- **Internet**: rapporti di errore, fluidità dei giochi, contatore dei giocatori online, copertine, aggiornamenti e, se accedi, salvataggi nel cloud.
- **Notifiche**: chieste solo se vuoi sapere quando un problema che hai avuto è risolto o esce una nuova versione.
- **Vibrazione**: risposta dei tasti sullo schermo.
- **Bluetooth** (iPhone e iPad): solo per collegare i controller senza fili.
- Giochi, patch e copertine li scegli tu con il selettore file del sistema; l'app
  non accede agli altri tuoi file.

## Minori

Retrodex non è rivolta ai minori di 13 anni e non raccoglie consapevolmente i loro dati.

## Cancellazione dei dati

Retrodex (su Google Play e App Store: "Retrodex: Retro RPG Player") conserva solo i rapporti di
errore descritti sopra, i totali giornalieri della fluidità dei giochi (che non si possono
ricondurre a nessuno), per al massimo 3 ore il codice anonimo del contatore dei
giocatori, se hai detto sì alle notifiche il codice del tuo telefono e, se hai fatto
l'accesso, il tuo account e i tuoi salvataggi nel cloud.

- **Eliminare l'account**: nell'app, **Impostazioni → Account → Elimina account**,
  oppure dalla pagina web "Elimina il tuo account Retrodex" indicata su Google Play.
  L'e-mail, gli accessi e tutti i salvataggi nel cloud, versioni precedenti
  comprese, vengono cancellati subito e per sempre. I salvataggi sui tuoi
  dispositivi restano dove sono.

- **Cancellazione automatica**: ogni rapporto di errore viene cancellato in
  automatico 90 giorni dopo essere stato ricevuto, e così i totali della fluidità dei giochi.
- **Smettere di inviare rapporti**: disattiva **Impostazioni → Rapporti di errore**
  nell'app. Da quel momento non viene più inviato nulla.
- **Smettere di ricevere notifiche**: spegnile tutte e due in **Impostazioni →
  Notifiche**. Il codice del tuo telefono viene cancellato.
- **Chiedere di cancellare subito i tuoi rapporti**: scrivi all'e-mail dello
  sviluppatore indicata nella pagina Google Play di Retrodex, con il modello del
  telefono e la data approssimativa del problema. Tutti i rapporti corrispondenti
  vengono cancellati entro 30 giorni e te lo confermiamo per e-mail.

Per qualsiasi altra domanda scrivi alla stessa e-mail oppure apri una
segnalazione su [GitHub](https://github.com/nelloascioneweb/retrodex/issues).

## Modifiche

Se questa informativa cambia, la nuova versione sarà pubblicata in questa pagina
con una nuova data.
