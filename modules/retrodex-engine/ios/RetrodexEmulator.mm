// GBA / GB / GBC and DS games on iPhone and iPad: a libretro frontend for the
// mGBA (MPL-2.0) and melonDS DS (GPL-3.0) cores, the iOS twin of the Android
// HandheldActivity (same screen layouts, buttons, saves and 3 state slots).
//
// The cores are dynamic frameworks inside the app (Frameworks/), opened one
// at a time with dlopen: both define the same retro_* functions. iOS gives
// apps no JIT, so melonDS runs its interpreter.
//
// Threads: the core runs on its own thread ("retrodex-emu"); everything that
// touches the core (save states, cartridge save, options) is queued to that
// thread and done between two frames. Video frames are copied to a buffer
// and shown by a CADisplayLink on the main thread; sound goes through a ring
// buffer to AVAudioEngine, whose fill level also paces the core.
#import "RetrodexEmulator.h"
#import "RetrodexCheats.h"
#import "RetrodexEmuSpeed.h"
#import "RetrodexFilter.h"
#import "RetrodexGameLauncher.h"
#import "RetrodexSubtitles.h"
#include "RetrodexWords.h"
#import "RetrodexGamepad.h"
#import "RetrodexPadEditor.h"

#import <AVFoundation/AVFoundation.h>
#import <GameController/GameController.h>
#import <QuartzCore/QuartzCore.h>
#import <UIKit/UIKit.h>
#include <atomic>
#include <dlfcn.h>
#include <fcntl.h>
#include <mach/mach_time.h>
#include <map>
#include <memory>
#include <mutex>
#include <stdarg.h>
#include <string>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>
#include <vector>

#include "libretro.h"

// A controller hides the touch pad. The simulator always reports a virtual
// one, which would hide the pad in every test screenshot: ignore it there.
static BOOL RetrodexEmuControllerConnected(void)
{
#if TARGET_OS_SIMULATOR
  return NO;
#else
  return GCController.controllers.count > 0;
#endif
}


static NSString *const kSramFile = @"game.sav";
// Where the player left, kept when leaving the game (as on Android).
static NSString *const kResumeFile = @"resume.state";
// It ends with a mark of game.sav as it was then: a save made after wins, whatever
// the clock said. The same as ResumePoint.java and engine/handheld/main.cpp.
static const char kResumeName[] = "RDXSAVE1";
static const NSUInteger kResumeTail = 16;
// Files of before, without it: a resume state this much older than the save still counts.
static const NSTimeInterval kResumeSlack = 5;
static const int kSlots = 3;
// The states of the two buttons on the screen, as slots: 0 is the last one, which
// the button loads, -1 and -2 the two before it. The same files as on Android.
static const int kQuick = 0, kQuicks = 3;
static const int kNoSlot = 99;
static const CGFloat kButtonAlpha = 0.55;
static const CGFloat kThumbMax = 320;
static const NSTimeInterval kAutosave = 3;

#pragma mark - Texts

// The same words as the Android strings (values-*/strings.xml), in the app's
// language (RETRODEX_LANG, set from the preload before every game).
static NSString *T(NSString *key)
{
  static NSDictionary<NSString *, NSDictionary<NSString *, NSString *> *> *table;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    table = @{
      @"it": @{
        @"filter": @"Filtro", @"filterOn": @"Filtro: %@", @"filter-none": @"Nessuno", @"filter-noneNote": @"L'immagine del gioco, così com'è", @"filter-smooth": @"Morbido (xBRZ)", @"filter-smoothNote": @"Arrotonda le scalette, come un disegno", @"filter-lcd": @"LCD", @"filter-lcdNote": @"La griglia di una console portatile", @"filter-crt": @"CRT", @"filter-crtNote": @"Le righe di una vecchia TV",
        @"cheatsTitle": @"Cheat", @"cheatsNone": @"Nessun cheat. Per aggiungerne uno torna alla Libreria: tocca ⋯ sul gioco e poi Cheat. La partita riprende da qui.", @"cheats": @"Cheat (accesi: %d)", @"cheatsOn": @"Cheat accesi: %d", @"cheatsNote": @"Per aggiungerne altri torna alla Libreria: il gioco riprende da qui.", @"cheatsBack": @"Torna al gioco", @"cheatsWarnTitle": @"Prima di accendere", @"cheatsWarn": @"Un cheat cambia il gioco mentre giochi: un codice sbagliato può bloccarlo o rovinare il salvataggio.\n\nRetrodex fa ora una copia del salvataggio: la trovi nella Libreria, in «Copie di sicurezza» del gioco.\n\nI codici scritti per il gioco originale possono non funzionare sulle hack.", @"cheatsWarnGo": @"Fai la copia e accendi", @"cheatsError": @"Cheat non cambiato: memoria piena?",
        @"speed": @"Velocità: %dx", @"speedTitle": @"Velocità di gioco", @"speedNormal": @"%dx (normale)",
        @"report": @"Segnala un problema", @"reported": @"Segnalazione salvata: verrà inviata quando torni alla Libreria.",
        @"continue": @"Continua", @"save": @"Salva stato", @"load": @"Carica stato",
        @"swap": @"Scambia schermi", @"library": @"Torna alla libreria",
        @"saved": @"Stato salvato nello slot %d", @"loaded": @"Caricato lo slot %d",
        @"none": @"Nessuno stato salvato", @"error": @"Impossibile salvare o caricare la partita",
        @"saveTitle": @"Salva in quale slot?", @"loadTitle": @"Carica quale slot?",
        @"slot": @"Slot %d", @"empty": @"Vuoto", @"today": @"oggi %@",
        @"replaceTitle": @"Sostituire lo slot %d?",
        @"replaceBody": @"Il salvataggio di prima in questo slot verrà sostituito.",
        @"replace": @"Sostituisci", @"cancel": @"Annulla",
        @"startError": @"Non è stato possibile avviare questo gioco",
        @"restart": @"Riavvia il gioco", @"restartTitle": @"Riavviare il gioco?",
        @"restartBody": @"Il gioco riparte dal titolo, come spegnere e riaccendere la console. Il salvataggio fatto nel gioco e gli slot restano. Si perde solo quello che non hai salvato.",
        @"quickSave": @"Salva stato rapido", @"quickLoad": @"Carica stato rapido", @"quickSaved": @"Stato rapido salvato", @"quickLoaded": @"Stato rapido caricato",
        @"quickNone": @"Nessuno stato rapido: tocca prima il tasto per salvare", @"slotQuick": @"Rapido", @"slotQuickBefore": @"Rapido −%d",
        @"undoLoad": @"Annulla l'ultimo caricamento", @"loadUndone": @"Sei tornato a prima del caricamento", @"quickOn": @"Tasti di stato rapido: accesi", @"quickOff": @"Tasti di stato rapido: spenti",
        @"resumed": @"Ripreso da dove eri rimasto", @"finishing": @"Finisco di salvare la partita…",
        @"notSaved": @"Memoria piena: il salvataggio non è scritto. Libera spazio prima di uscire.",
        @"fullTitle": @"Il salvataggio non è ancora scritto", @"fullAgain": @"Riprova", @"fullLeave": @"Esci senza salvare",
        @"fullBody": @"La memoria è piena. Vai alla schermata Home senza chiudere Retrodex, elimina qualcosa, poi torna qui e tocca Riprova.", @"menu": @"Menu",
      },
      @"en": @{
        @"filter": @"Filter", @"filterOn": @"Filter: %@", @"filter-none": @"None", @"filter-noneNote": @"The game's picture, just as it is", @"filter-smooth": @"Smooth (xBRZ)", @"filter-smoothNote": @"Rounds the jagged edges, like a drawing", @"filter-lcd": @"LCD", @"filter-lcdNote": @"The grid of a handheld console", @"filter-crt": @"CRT", @"filter-crtNote": @"The lines of an old TV",
        @"cheatsTitle": @"Cheats", @"cheatsNone": @"No cheats. To add one go back to the Library: tap ⋯ on the game, then Cheats. The game goes on from here.", @"cheats": @"Cheats (on: %d)", @"cheatsOn": @"Cheats on: %d", @"cheatsNote": @"To add more go back to the Library: the game goes on from here.", @"cheatsBack": @"Back to the game", @"cheatsWarnTitle": @"Before you turn it on", @"cheatsWarn": @"A cheat changes the game while you play: a wrong code can block it or ruin your save.\n\nRetrodex now makes a copy of your save: you find it in the Library, in the game's “Safety copies”.\n\nCodes written for the original game may not work on hacks of it.", @"cheatsWarnGo": @"Make the copy and turn it on", @"cheatsError": @"Cheat not changed: is the storage full?",
        @"speed": @"Speed: %dx", @"speedTitle": @"Game speed", @"speedNormal": @"%dx (normal)",
        @"report": @"Report a problem", @"reported": @"Report saved: it will be sent when you go back to the Library.",
        @"continue": @"Continue", @"save": @"Save state", @"load": @"Load state",
        @"swap": @"Swap screens", @"library": @"Back to library",
        @"saved": @"State saved in slot %d", @"loaded": @"Slot %d loaded",
        @"none": @"No saved state yet", @"error": @"Could not save or load the game state",
        @"saveTitle": @"Save in which slot?", @"loadTitle": @"Load which slot?",
        @"slot": @"Slot %d", @"empty": @"Empty", @"today": @"today %@",
        @"replaceTitle": @"Replace slot %d?",
        @"replaceBody": @"The state saved in this slot before will be replaced.",
        @"replace": @"Replace", @"cancel": @"Cancel",
        @"startError": @"This game could not be started",
        @"restart": @"Restart the game", @"restartTitle": @"Restart the game?",
        @"restartBody": @"The game goes back to its title screen, like turning the console off and on. Your in-game save and the slots stay. Only what you have not saved is lost.",
        @"quickSave": @"Save quick state", @"quickLoad": @"Load quick state", @"quickSaved": @"Quick state saved", @"quickLoaded": @"Quick state loaded",
        @"quickNone": @"No quick state yet: touch the save button first", @"slotQuick": @"Quick", @"slotQuickBefore": @"Quick −%d",
        @"undoLoad": @"Undo the last load", @"loadUndone": @"Back to before the load", @"quickOn": @"Quick state buttons: on", @"quickOff": @"Quick state buttons: off",
        @"resumed": @"Back where you left off", @"finishing": @"Finishing your save…",
        @"notSaved": @"Storage full: your save is not written. Free some space before you leave.",
        @"fullTitle": @"Your save is not written yet", @"fullAgain": @"Try again", @"fullLeave": @"Leave without saving",
        @"fullBody": @"The storage is full. Go to the Home screen without closing Retrodex, delete something, then come back here and tap Try again.", @"menu": @"Menu",
      },
      @"es": @{
        @"filter": @"Filtro", @"filterOn": @"Filtro: %@", @"filter-none": @"Ninguno", @"filter-noneNote": @"La imagen del juego, tal como es", @"filter-smooth": @"Suave (xBRZ)", @"filter-smoothNote": @"Redondea los bordes, como un dibujo", @"filter-lcd": @"LCD", @"filter-lcdNote": @"La rejilla de una consola portátil", @"filter-crt": @"CRT", @"filter-crtNote": @"Las líneas de una tele antigua",
        @"cheatsTitle": @"Trucos", @"cheatsNone": @"Ningún truco. Para añadir uno vuelve a la Biblioteca: toca ⋯ en el juego y luego Trucos. La partida sigue desde aquí.", @"cheats": @"Trucos (activos: %d)", @"cheatsOn": @"Trucos activos: %d", @"cheatsNote": @"Para añadir más vuelve a la Biblioteca: el juego sigue desde aquí.", @"cheatsBack": @"Volver al juego", @"cheatsWarnTitle": @"Antes de activarlo", @"cheatsWarn": @"Un truco cambia el juego mientras juegas: un código equivocado puede bloquearlo o estropear la partida.\n\nRetrodex hace ahora una copia de la partida: la encuentras en la Biblioteca, en «Copias de seguridad» del juego.\n\nLos códigos del juego original pueden no funcionar en los hacks.", @"cheatsWarnGo": @"Hacer la copia y activarlo", @"cheatsError": @"Truco sin cambiar: ¿memoria llena?",
        @"speed": @"Velocidad: %dx", @"speedTitle": @"Velocidad del juego", @"speedNormal": @"%dx (normal)",
        @"report": @"Informar de un problema", @"reported": @"Informe guardado: se enviará cuando vuelvas a la Biblioteca.",
        @"continue": @"Continuar", @"save": @"Guardar estado", @"load": @"Cargar estado",
        @"swap": @"Intercambiar pantallas", @"library": @"Volver a la biblioteca",
        @"saved": @"Estado guardado en la ranura %d", @"loaded": @"Ranura %d cargada",
        @"none": @"Aún no hay estados guardados", @"error": @"No se pudo guardar ni cargar la partida",
        @"saveTitle": @"¿En qué ranura guardar?", @"loadTitle": @"¿Qué ranura cargar?",
        @"slot": @"Ranura %d", @"empty": @"Vacía", @"today": @"hoy %@",
        @"replaceTitle": @"¿Reemplazar la ranura %d?",
        @"replaceBody": @"Se reemplazará el estado guardado antes en esta ranura.",
        @"replace": @"Reemplazar", @"cancel": @"Cancelar",
        @"startError": @"No se pudo iniciar este juego",
        @"restart": @"Reiniciar el juego", @"restartTitle": @"¿Reiniciar el juego?",
        @"restartBody": @"El juego vuelve a la pantalla de título, como apagar y encender la consola. Tu partida guardada y las ranuras se quedan. Solo se pierde lo que no has guardado.",
        @"quickSave": @"Guardar estado rápido", @"quickLoad": @"Cargar estado rápido", @"quickSaved": @"Estado rápido guardado", @"quickLoaded": @"Estado rápido cargado",
        @"quickNone": @"Aún no hay estado rápido: toca antes el botón de guardar", @"slotQuick": @"Rápido", @"slotQuickBefore": @"Rápido −%d",
        @"undoLoad": @"Deshacer la última carga", @"loadUndone": @"Has vuelto a antes de la carga", @"quickOn": @"Botones de estado rápido: encendidos", @"quickOff": @"Botones de estado rápido: apagados",
        @"resumed": @"Has vuelto a donde lo dejaste", @"finishing": @"Terminando de guardar la partida…",
        @"notSaved": @"Memoria llena: la partida no está guardada. Libera espacio antes de salir.",
        @"fullTitle": @"La partida aún no está guardada", @"fullAgain": @"Reintentar", @"fullLeave": @"Salir sin guardar",
        @"fullBody": @"La memoria está llena. Ve a la pantalla de inicio sin cerrar Retrodex, elimina algo, vuelve aquí y toca Reintentar.", @"menu": @"Menú",
      },
      @"fr": @{
        @"filter": @"Filtre", @"filterOn": @"Filtre : %@", @"filter-none": @"Aucun", @"filter-noneNote": @"L'image du jeu, telle quelle", @"filter-smooth": @"Doux (xBRZ)", @"filter-smoothNote": @"Arrondit les contours, comme un dessin", @"filter-lcd": @"LCD", @"filter-lcdNote": @"La grille d'une console portable", @"filter-crt": @"CRT", @"filter-crtNote": @"Les lignes d'une vieille télé",
        @"cheatsTitle": @"Cheats", @"cheatsNone": @"Aucun cheat. Pour en ajouter un, retourne à la Bibliothèque : touche ⋯ sur le jeu, puis Cheats. La partie reprendra d’ici.", @"cheats": @"Cheats (activés : %d)", @"cheatsOn": @"Cheats activés : %d", @"cheatsNote": @"Pour en ajouter, retourne à la Bibliothèque : le jeu reprendra d'ici.", @"cheatsBack": @"Retour au jeu", @"cheatsWarnTitle": @"Avant de l'activer", @"cheatsWarn": @"Un cheat modifie le jeu pendant que tu joues : un mauvais code peut le bloquer ou abîmer ta sauvegarde.\n\nRetrodex fait maintenant une copie de la sauvegarde : tu la trouves dans la Bibliothèque, dans « Copies de sécurité » du jeu.\n\nLes codes du jeu original peuvent ne pas marcher sur les hacks.", @"cheatsWarnGo": @"Faire la copie et l'activer", @"cheatsError": @"Cheat non modifié : mémoire pleine ?",
        @"speed": @"Vitesse : %dx", @"speedTitle": @"Vitesse du jeu", @"speedNormal": @"%dx (normale)",
        @"report": @"Signaler un problème", @"reported": @"Signalement enregistré : il sera envoyé quand tu reviendras à la Bibliothèque.",
        @"continue": @"Continuer", @"save": @"Sauvegarder l'état", @"load": @"Charger un état",
        @"swap": @"Inverser les écrans", @"library": @"Retour à la bibliothèque",
        @"saved": @"État sauvegardé dans l'emplacement %d", @"loaded": @"Emplacement %d chargé",
        @"none": @"Aucun état sauvegardé", @"error": @"Impossible de sauvegarder ou de charger la partie",
        @"saveTitle": @"Sauvegarder dans quel emplacement ?", @"loadTitle": @"Charger quel emplacement ?",
        @"slot": @"Emplacement %d", @"empty": @"Vide", @"today": @"aujourd'hui %@",
        @"replaceTitle": @"Remplacer l'emplacement %d ?",
        @"replaceBody": @"L'état sauvegardé avant dans cet emplacement sera remplacé.",
        @"replace": @"Remplacer", @"cancel": @"Annuler",
        @"startError": @"Impossible de lancer ce jeu",
        @"restart": @"Redémarrer le jeu", @"restartTitle": @"Redémarrer le jeu ?",
        @"restartBody": @"Le jeu revient à l'écran titre, comme éteindre et rallumer la console. Ta sauvegarde du jeu et les emplacements restent. Seul ce que tu n'as pas sauvegardé est perdu.",
        @"quickSave": @"Sauvegarder l'état rapide", @"quickLoad": @"Charger l'état rapide", @"quickSaved": @"État rapide sauvegardé", @"quickLoaded": @"État rapide chargé",
        @"quickNone": @"Pas encore d'état rapide : touche d'abord le bouton de sauvegarde", @"slotQuick": @"Rapide", @"slotQuickBefore": @"Rapide −%d",
        @"undoLoad": @"Annuler le dernier chargement", @"loadUndone": @"Tu es revenu à avant le chargement", @"quickOn": @"Boutons d'état rapide : activés", @"quickOff": @"Boutons d'état rapide : désactivés",
        @"resumed": @"De retour là où tu t'étais arrêté", @"finishing": @"Fin de la sauvegarde en cours…",
        @"notSaved": @"Mémoire pleine : sauvegarde non écrite. Libère de la place avant de quitter.",
        @"fullTitle": @"Ta sauvegarde n’est pas encore écrite", @"fullAgain": @"Réessayer", @"fullLeave": @"Quitter sans sauvegarder",
        @"fullBody": @"La mémoire est pleine. Va à l’écran d’accueil sans fermer Retrodex, supprime quelque chose, puis reviens ici et touche Réessayer.", @"menu": @"Menu",
      },
    };
  });
  const char *env = getenv("RETRODEX_LANG");
  NSDictionary *t = table[env ? @(env) : @"en"] ?: table[@"en"];
  return t[key] ?: table[@"en"][key] ?: key;
}

// The emulator's last log lines and the ROM's name and size, for "Report a problem".
static NSString *gEmuLogLines = @"";
static NSObject *gEmuLogLock = [NSObject new];
static NSString *gRomName;
static long long gRomBytes = -1;
static void EmuLog(NSString *format, ...) NS_FORMAT_FUNCTION(1, 2);
static void EmuLog(NSString *format, ...)
{
  va_list args;
  va_start(args, format);
  NSString *text = [[NSString alloc] initWithFormat:format arguments:args];
  va_end(args);
  // stdout too: the simulator checks read it.
  printf("[retrodex-emu] %s\n", text.UTF8String);
  // The last lines, for "Report a problem".
  static NSMutableArray<NSString *> *lines;
  static dispatch_once_t once;
  dispatch_once(&once, ^{ lines = [NSMutableArray array]; });
  @synchronized(gEmuLogLock) {
    [lines addObject:[NSString stringWithFormat:@"%@ %@", [NSDate date], text]];
    if (lines.count > 200) [lines removeObjectAtIndex:0];
    gEmuLogLines = [lines componentsJoinedByString:@"\n"];
  }
  fflush(stdout);
  NSLog(@"[retrodex-emu] %@", text);
}

#pragma mark - The core (one game at a time)

struct Core {
  void *handle = nullptr;
  void (*init)(void);
  void (*deinit)(void);
  void (*get_system_info)(struct retro_system_info *);
  void (*get_system_av_info)(struct retro_system_av_info *);
  void (*set_environment)(retro_environment_t);
  void (*set_video_refresh)(retro_video_refresh_t);
  void (*set_audio_sample)(retro_audio_sample_t);
  void (*set_audio_sample_batch)(retro_audio_sample_batch_t);
  void (*set_input_poll)(retro_input_poll_t);
  void (*set_input_state)(retro_input_state_t);
  void (*set_controller_port_device)(unsigned, unsigned);
  void (*run)(void);
  void (*reset)(void);
  size_t (*serialize_size)(void);
  bool (*serialize)(void *, size_t);
  bool (*unserialize)(const void *, size_t);
  bool (*load_game)(const struct retro_game_info *);
  void (*unload_game)(void);
  void (*cheat_reset)(void);
  void (*cheat_set)(unsigned, bool, const char *);
  void *(*get_memory_data)(unsigned);
  size_t (*get_memory_size)(unsigned);
};

static Core gCore;
static bool gCoreInited = false;
static retro_pixel_format gPixelFormat = RETRO_PIXEL_FORMAT_0RGB1555;
static std::string gSystemDir, gSaveDir;
// Core options: changed only on the core thread (queued), read by the core.
static std::map<std::string, std::string> gVars;
static bool gVarsChanged = false;

// Video: the last frame as 32-bit BGRX (what Core Graphics draws directly).
static std::mutex gVideoLock;
static std::vector<uint32_t> gFrame;
static unsigned gFrameW = 0, gFrameH = 0;
static bool gFrameNew = false;
static float gAspect = 0; // from the core's geometry; 0 = width / height

// Sound: stereo 16-bit ring, written by the core thread, read by the audio thread.
static const size_t kRing = 1 << 15; // frames
static int16_t gRing[kRing * 2];
static std::atomic<size_t> gRingWrite{0}, gRingRead{0};
static double gSampleRate = 32768;
static double gFps = 60;
// 1, 2 or 3 times the console's speed: the player's choice, 1 at every start.
static std::atomic<int> gSpeed{1};

// Input.
static std::atomic<uint32_t> gTouchButtons{0}, gPadButtons{0};
static std::atomic<int> gPointerX{0}, gPointerY{0};
static std::atomic<bool> gPointerDown{false};

// Thread state.
static std::atomic<bool> gRunning{false}, gPaused{false};
static std::mutex gTaskLock;
static NSMutableArray<dispatch_block_t> *gTasks;
static NSThread *gThread;
static std::atomic<bool> gThreadDone{true};

// The mapped ROM, for cores that read it from memory.
static void *gRomMap = nullptr;
static size_t gRomSize = 0;

static size_t RingFill(void)
{
  return gRingWrite.load(std::memory_order_acquire) - gRingRead.load(std::memory_order_acquire);
}

static void CoreLog(enum retro_log_level level, const char *fmt, ...)
{
#if !TARGET_OS_SIMULATOR
  if (level < RETRO_LOG_WARN)
    return;
#else
  if (level < RETRO_LOG_INFO)
    return;
#endif
  char buf[1024];
  va_list args;
  va_start(args, fmt);
  vsnprintf(buf, sizeof buf, fmt, args);
  va_end(args);
  size_t n = strlen(buf);
  while (n > 0 && (buf[n - 1] == '\n' || buf[n - 1] == '\r'))
    buf[--n] = 0;
  // Noise: mGBA logs every DMA, melonDS DS every option it does not get.
  if (!strncmp(buf, "GBA DMA", 7) || !strncmp(buf, "Failed to get value", 19))
    return;
  EmuLog(@"core: %s", buf);
}

static void ApplyGeometry(const struct retro_game_geometry &g)
{
  std::lock_guard<std::mutex> lock(gVideoLock);
  gAspect = g.aspect_ratio > 0 ? g.aspect_ratio : 0;
}

static bool Environment(unsigned cmd, void *data)
{
  switch (cmd & ~(RETRO_ENVIRONMENT_EXPERIMENTAL | RETRO_ENVIRONMENT_PRIVATE)) {
    case RETRO_ENVIRONMENT_GET_CAN_DUPE:
      if (data) *(bool *)data = true;
      return true;
    case RETRO_ENVIRONMENT_SET_PIXEL_FORMAT: {
      auto f = *(const enum retro_pixel_format *)data;
      if (f != RETRO_PIXEL_FORMAT_0RGB1555 && f != RETRO_PIXEL_FORMAT_XRGB8888 && f != RETRO_PIXEL_FORMAT_RGB565)
        return false;
      gPixelFormat = f;
      return true;
    }
    case RETRO_ENVIRONMENT_GET_SYSTEM_DIRECTORY:
      *(const char **)data = gSystemDir.c_str();
      return true;
    case RETRO_ENVIRONMENT_GET_SAVE_DIRECTORY:
      *(const char **)data = gSaveDir.c_str();
      return true;
    case RETRO_ENVIRONMENT_GET_VARIABLE: {
      auto *v = (struct retro_variable *)data;
      if (!v || !v->key)
        return false;
      auto it = gVars.find(v->key);
      if (it == gVars.end()) {
        v->value = nullptr;
        return false;
      }
      v->value = it->second.c_str();
      return true;
    }
    case RETRO_ENVIRONMENT_GET_VARIABLE_UPDATE:
      *(bool *)data = gVarsChanged;
      gVarsChanged = false;
      return true;
    case RETRO_ENVIRONMENT_GET_CORE_OPTIONS_VERSION:
      *(unsigned *)data = 2;
      return true;
    case RETRO_ENVIRONMENT_SET_VARIABLES:
    case RETRO_ENVIRONMENT_SET_CORE_OPTIONS:
    case RETRO_ENVIRONMENT_SET_CORE_OPTIONS_INTL:
    case RETRO_ENVIRONMENT_SET_CORE_OPTIONS_V2:
    case RETRO_ENVIRONMENT_SET_CORE_OPTIONS_V2_INTL:
    case RETRO_ENVIRONMENT_SET_CORE_OPTIONS_DISPLAY:
    case RETRO_ENVIRONMENT_SET_CORE_OPTIONS_UPDATE_DISPLAY_CALLBACK:
    case RETRO_ENVIRONMENT_SET_INPUT_DESCRIPTORS:
    case RETRO_ENVIRONMENT_SET_CONTROLLER_INFO:
    case RETRO_ENVIRONMENT_SET_MEMORY_MAPS:
    case RETRO_ENVIRONMENT_SET_SUBSYSTEM_INFO:
    case RETRO_ENVIRONMENT_SET_SUPPORT_ACHIEVEMENTS:
    case RETRO_ENVIRONMENT_SET_SERIALIZATION_QUIRKS:
    case RETRO_ENVIRONMENT_SET_MINIMUM_AUDIO_LATENCY:
    case RETRO_ENVIRONMENT_SET_PERFORMANCE_LEVEL:
    case RETRO_ENVIRONMENT_SET_CONTENT_INFO_OVERRIDE:
    case RETRO_ENVIRONMENT_SET_SUPPORT_NO_GAME:
      return true;
    case RETRO_ENVIRONMENT_GET_LOG_INTERFACE:
      ((struct retro_log_callback *)data)->log = CoreLog;
      return true;
    case RETRO_ENVIRONMENT_GET_INPUT_BITMASKS:
      return true;
    case RETRO_ENVIRONMENT_GET_AUDIO_VIDEO_ENABLE:
      if (data) *(int *)data = 3;
      return true;
    case RETRO_ENVIRONMENT_SET_GEOMETRY:
      ApplyGeometry(*(const struct retro_game_geometry *)data);
      return true;
    case RETRO_ENVIRONMENT_SET_SYSTEM_AV_INFO: {
      auto *av = (const struct retro_system_av_info *)data;
      ApplyGeometry(av->geometry);
      if (av->timing.fps > 1) gFps = av->timing.fps;
      return true;
    }
    case RETRO_ENVIRONMENT_GET_MESSAGE_INTERFACE_VERSION:
      *(unsigned *)data = 1;
      return true;
    case RETRO_ENVIRONMENT_SET_MESSAGE:
      // melonDS DS sends an empty message every frame to clear its notice.
      if (data && ((const struct retro_message *)data)->msg && *((const struct retro_message *)data)->msg)
        EmuLog(@"core message: %s", ((const struct retro_message *)data)->msg);
      return true;
    case RETRO_ENVIRONMENT_SET_MESSAGE_EXT:
      if (data && ((const struct retro_message_ext *)data)->msg && *((const struct retro_message_ext *)data)->msg)
        EmuLog(@"core message: %s", ((const struct retro_message_ext *)data)->msg);
      return true;
    case RETRO_ENVIRONMENT_GET_LANGUAGE: {
      const char *env = getenv("RETRODEX_LANG");
      std::string lang = env ? env : "en";
      unsigned v = RETRO_LANGUAGE_ENGLISH;
      if (lang == "it") v = RETRO_LANGUAGE_ITALIAN;
      else if (lang == "es") v = RETRO_LANGUAGE_SPANISH;
      else if (lang == "fr") v = RETRO_LANGUAGE_FRENCH;
      *(unsigned *)data = v;
      return true;
    }
    case RETRO_ENVIRONMENT_GET_FASTFORWARDING:
      if (data) *(bool *)data = false;
      return true;
    default:
      return false;
  }
}

static inline uint32_t From565(uint16_t c)
{
  uint32_t r = (c >> 11) & 31, g = (c >> 5) & 63, b = c & 31;
  return ((r << 3 | r >> 2) << 16) | ((g << 2 | g >> 4) << 8) | (b << 3 | b >> 2);
}

static inline uint32_t From1555(uint16_t c)
{
  uint32_t r = (c >> 10) & 31, g = (c >> 5) & 31, b = c & 31;
  return ((r << 3 | r >> 2) << 16) | ((g << 3 | g >> 2) << 8) | (b << 3 | b >> 2);
}

static void VideoRefresh(const void *data, unsigned width, unsigned height, size_t pitch)
{
  if (!data || !width || !height)
    return; // same frame as before
  std::lock_guard<std::mutex> lock(gVideoLock);
  gFrame.resize((size_t)width * height);
  uint32_t *out = gFrame.data();
  const uint8_t *row = (const uint8_t *)data;
  for (unsigned y = 0; y < height; y++, row += pitch, out += width) {
    switch (gPixelFormat) {
      case RETRO_PIXEL_FORMAT_XRGB8888:
        memcpy(out, row, width * 4);
        break;
      case RETRO_PIXEL_FORMAT_RGB565: {
        const uint16_t *in = (const uint16_t *)row;
        for (unsigned x = 0; x < width; x++) out[x] = From565(in[x]);
        break;
      }
      default: {
        const uint16_t *in = (const uint16_t *)row;
        for (unsigned x = 0; x < width; x++) out[x] = From1555(in[x]);
        break;
      }
    }
  }
  gFrameW = width;
  gFrameH = height;
  gFrameNew = true;
}

static size_t AudioBatch(const int16_t *data, size_t frames)
{
  size_t w = gRingWrite.load(std::memory_order_relaxed);
  size_t r = gRingRead.load(std::memory_order_acquire);
  size_t room = kRing - (w - r);
  size_t n = frames < room ? frames : room; // a full ring drops the newest sound
  for (size_t i = 0; i < n; i++) {
    size_t at = ((w + i) & (kRing - 1)) * 2;
    gRing[at] = data[i * 2];
    gRing[at + 1] = data[i * 2 + 1];
  }
  gRingWrite.store(w + n, std::memory_order_release);
  return frames;
}

static void AudioSample(int16_t left, int16_t right)
{
  int16_t pair[2] = { left, right };
  AudioBatch(pair, 1);
}

static void InputPoll(void) {}

static int16_t InputState(unsigned port, unsigned device, unsigned index, unsigned key)
{
  if (port != 0)
    return 0;
  switch (device) {
    case RETRO_DEVICE_JOYPAD: {
      uint32_t mask = gTouchButtons.load() | gPadButtons.load();
      if (key == RETRO_DEVICE_ID_JOYPAD_MASK)
        return (int16_t)mask;
      return (mask >> key) & 1;
    }
    case RETRO_DEVICE_POINTER:
      if (index != 0)
        return 0;
      switch (key) {
        case RETRO_DEVICE_ID_POINTER_X: return (int16_t)gPointerX.load();
        case RETRO_DEVICE_ID_POINTER_Y: return (int16_t)gPointerY.load();
        case RETRO_DEVICE_ID_POINTER_PRESSED: return gPointerDown.load() ? 1 : 0;
        case RETRO_DEVICE_ID_POINTER_COUNT: return gPointerDown.load() ? 1 : 0;
      }
      return 0;
  }
  return 0;
}

static NSString *FrameworkPath(NSString *name)
{
  return [NSBundle.mainBundle.privateFrameworksPath
    stringByAppendingPathComponent:[NSString stringWithFormat:@"%@.framework/%@", name, name]];
}

static NSString *CoreName(NSString *system)
{
  return [system isEqualToString:@"nds"] ? @"melondsds_libretro" : @"mgba_libretro";
}

static bool LoadCore(NSString *name, NSString **error)
{
  void *h = dlopen(FrameworkPath(name).fileSystemRepresentation, RTLD_NOW | RTLD_LOCAL);
  if (!h) {
    if (error) *error = [NSString stringWithFormat:@"dlopen %@: %s", name, dlerror()];
    return false;
  }
  Core c;
  c.handle = h;
  bool ok = true;
#define SYM(field, symbol) \
  do { \
    *(void **)&c.field = dlsym(h, #symbol); \
    if (!c.field) ok = false; \
  } while (0)
  SYM(init, retro_init);
  SYM(deinit, retro_deinit);
  SYM(get_system_info, retro_get_system_info);
  SYM(get_system_av_info, retro_get_system_av_info);
  SYM(set_environment, retro_set_environment);
  SYM(set_video_refresh, retro_set_video_refresh);
  SYM(set_audio_sample, retro_set_audio_sample);
  SYM(set_audio_sample_batch, retro_set_audio_sample_batch);
  SYM(set_input_poll, retro_set_input_poll);
  SYM(set_input_state, retro_set_input_state);
  SYM(set_controller_port_device, retro_set_controller_port_device);
  SYM(run, retro_run);
  SYM(reset, retro_reset);
  SYM(serialize_size, retro_serialize_size);
  SYM(serialize, retro_serialize);
  SYM(unserialize, retro_unserialize);
  SYM(load_game, retro_load_game);
  SYM(unload_game, retro_unload_game);
  SYM(cheat_reset, retro_cheat_reset);
  SYM(cheat_set, retro_cheat_set);
  SYM(get_memory_data, retro_get_memory_data);
  SYM(get_memory_size, retro_get_memory_size);
#undef SYM
  if (!ok) {
    if (error) *error = [NSString stringWithFormat:@"%@: missing libretro functions", name];
    dlclose(h);
    return false;
  }
  gCore = c;
  return true;
}

// Runs [block] on the core thread between two frames and waits for it.
static void RunOnCore(dispatch_block_t block)
{
  if (gThreadDone.load()) {
    block();
    return;
  }
  dispatch_semaphore_t done = dispatch_semaphore_create(0);
  {
    std::lock_guard<std::mutex> lock(gTaskLock);
    [gTasks addObject:^{
      block();
      dispatch_semaphore_signal(done);
    }];
  }
  dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC));
}

static void DrainTasks(void)
{
  NSArray<dispatch_block_t> *tasks;
  {
    std::lock_guard<std::mutex> lock(gTaskLock);
    if (gTasks.count == 0)
      return;
    tasks = [gTasks copy];
    [gTasks removeAllObjects];
  }
  for (dispatch_block_t t in tasks)
    t();
}

static void WarnNotSaved(void);

/// The last save did not fit on the storage: it is tried again.
static bool gNotSaved = false; // core thread only

/// Before a quick state brings back an older save: the current one is kept
/// among the safety copies of the game (RetrodexCloudSaves.swift).
/// NO when there is a save and it could not be copied.
static BOOL KeepCartridgeCopy(NSString *saveDir)
{
  NSFileManager *fm = NSFileManager.defaultManager;
  NSString *save = [saveDir stringByAppendingPathComponent:kSramFile];
  if (![fm fileExistsAtPath:save])
    return YES;
  NSString *copies = [[[saveDir stringByDeletingLastPathComponent] stringByDeletingLastPathComponent]
      stringByAppendingPathComponent:[@"save-backups" stringByAppendingPathComponent:saveDir.lastPathComponent]];
  NSString *part = [copies stringByAppendingPathComponent:@"part"];
  [fm removeItemAtPath:part error:nil];
  [fm createDirectoryAtPath:part withIntermediateDirectories:YES attributes:nil error:nil];
  if (![fm copyItemAtPath:save toPath:[part stringByAppendingPathComponent:kSramFile] error:nil])
    return NO;
  long long now = (long long)(NSDate.date.timeIntervalSince1970 * 1000);
  return [fm moveItemAtPath:part toPath:[copies stringByAppendingPathComponent:@(now).stringValue] error:nil];
}

// The player's cheats, in the game's folder (RetrodexCheats.h).
static NSString *gCheatsFile;

static retrodex::Cheats ReadCheats(void)
{
  NSString *text = gCheatsFile ? [NSString stringWithContentsOfFile:gCheatsFile encoding:NSUTF8StringEncoding error:nil] : nil;
  return retrodex::Cheats::parse(text.UTF8String ?: "");
}

static NSString *CheatsTitle(const retrodex::Cheats &cheats)
{
  return cheats.on() ? [NSString stringWithFormat:T(@"cheats"), cheats.on()] : T(@"cheatsTitle");
}

/// Core thread only.
static void ApplyCheatsOnCore(const retrodex::Cheats &cheats)
{
  if (!gCore.cheat_reset || !gCore.cheat_set) return;
  cheats.apply(gCore.cheat_reset, gCore.cheat_set);
  EmuLog(@"cheats on: %d", cheats.on());
}

/// Core thread only: writes game.sav when the core keeps the cartridge save
/// in memory (mGBA). melonDS DS writes its own file in the save folder.
// A little space kept aside for the saves: when the storage is full it is given
// back, and the save still fits. The same as SaveRoom.java and engine/handheld/main.cpp.
static NSString *RoomPath(void)
{
  NSString *dir = NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES).firstObject;
  [NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
  return [dir stringByAppendingPathComponent:@"save-room"];
}

static void KeepSaveRoom(void)
{
  const NSUInteger size = 2 * 1024 * 1024;
  NSFileManager *fm = NSFileManager.defaultManager;
  if ([fm attributesOfItemAtPath:RoomPath() error:nil].fileSize >= size) return;
  // Not zeros: they might not be given any space.
  NSMutableData *data = [NSMutableData dataWithLength:size];
  arc4random_buf(data.mutableBytes, size);
  if (![data writeToFile:RoomPath() options:NSDataWritingAtomic error:nil]) [fm removeItemAtPath:RoomPath() error:nil];
}

static bool WriteSave(NSData *data, NSString *path)
{
  if ([data writeToFile:path options:NSDataWritingAtomic error:nil]) return true;
  if (![NSFileManager.defaultManager removeItemAtPath:RoomPath() error:nil]) return false;
  for (int i = 0; i < 4; i++) {
    usleep(200000); // the space of a deleted file can take a moment to be free
    if ([data writeToFile:path options:NSDataWritingAtomic error:nil]) return true;
  }
  return false;
}

static void SaveSramOnCore(void)
{
  if (!gCoreInited)
    return;
  size_t size = gCore.get_memory_size(RETRO_MEMORY_SAVE_RAM);
  void *mem = gCore.get_memory_data(RETRO_MEMORY_SAVE_RAM);
  if (!size || !mem)
    return;
  NSData *data = [NSData dataWithBytes:mem length:size];
  NSString *path = [@(gSaveDir.c_str()) stringByAppendingPathComponent:kSramFile];
  NSData *old = [NSData dataWithContentsOfFile:path];
  // Nothing was ever saved: no file, or it would look like a save.
  if (!old && !memcmp(mem, (const char *)mem + 1, size - 1))
    return;
  if ([old isEqualToData:data])
    return;
  bool ok = WriteSave(data, path);
  if (ok) KeepSaveRoom();
  // The game believes it has saved: the player must know.
  if (!ok && !gNotSaved)
    WarnNotSaved();
  gNotSaved = !ok;
}

// A game takes seconds to write its save: a file copied half way through is a
// damaged save. It is whole once the memory has been still for gStill seconds
// of the game (not of the clock: a paused game writes nothing). Games that
// never stop writing are not waited for longer than kSavingMax.
static const double kSavingMax = 30;
static double gStill = 2; // DS games stop for seconds between the parts of a save: 6
static uint64_t gFramesRun = 0; // core thread only
static struct {
  std::vector<uint8_t> seen;
  uint64_t changed = 0, since = 0;
  bool writing = false;
} gCartridge;

/// Core thread only: is the game writing its save right now?
static bool CartridgeWriting(void)
{
  if (!gCoreInited)
    return false;
  auto &c = gCartridge;
  size_t size = gCore.get_memory_size(RETRO_MEMORY_SAVE_RAM);
  const uint8_t *mem = (const uint8_t *)gCore.get_memory_data(RETRO_MEMORY_SAVE_RAM);
  if (!size || !mem)
    return false;
  if (c.seen.size() != size || memcmp(c.seen.data(), mem, size)) {
    c.seen.assign(mem, mem + size);
    c.changed = gFramesRun;
    if (!c.writing) c.since = gFramesRun;
    c.writing = true;
  } else if (gFramesRun - c.changed >= gStill * gFps) {
    c.writing = false;
  }
  return c.writing && gFramesRun - c.since < kSavingMax * gFps;
}

/// Core thread only, when leaving: a second of the game, as fast as it goes,
/// for the save it is writing. False when there is nothing left to wait for.
static bool FinishCartridgeStep(void)
{
  for (int i = 0; i < gFps; i++) {
    if (!CartridgeWriting())
      return false;
    gCore.run();
    gFramesRun++;
  }
  return true;
}

/// Core thread only, every kAutosave: a save made in the game reaches the
/// storage within seconds.
static void WatchSramOnCore(void)
{
  bool before = gCartridge.writing;
  CartridgeWriting();
  if ((before || gNotSaved) && !gCartridge.writing)
    SaveSramOnCore();
}

static void LoadSramOnCore(void)
{
  size_t size = gCore.get_memory_size(RETRO_MEMORY_SAVE_RAM);
  void *mem = gCore.get_memory_data(RETRO_MEMORY_SAVE_RAM);
  NSData *data = [NSData dataWithContentsOfFile:[@(gSaveDir.c_str()) stringByAppendingPathComponent:kSramFile]];
  gCartridge = {};
  if (!size || !mem)
    return;
  memcpy(mem, data.bytes, MIN(size, data.length));
  gCartridge.seen.assign((uint8_t *)mem, (uint8_t *)mem + size);
  if (data.length == 0)
    return;
  EmuLog(@"cartridge save loaded (%lu bytes)", (unsigned long)data.length);
}

// The resume point is written only once the start has tried to load it.
static std::atomic<bool> gResumeChecked{false};

static NSString *ResumePath(void)
{
  return [@(gSaveDir.c_str()) stringByAppendingPathComponent:kResumeFile];
}

// Newest cartridge save in the game's folder (ours, or the core's own files).
static NSDate *NewestCartridgeSave(void)
{
  NSString *dir = @(gSaveDir.c_str());
  NSDate *newest = NSDate.distantPast;
  for (NSString *name in [NSFileManager.defaultManager contentsOfDirectoryAtPath:dir error:nil]) {
    if ([name hasSuffix:@".state"] || [name hasSuffix:@".png"] || [name hasSuffix:@"part"]) continue;
    NSDictionary *a = [NSFileManager.defaultManager attributesOfItemAtPath:[dir stringByAppendingPathComponent:name] error:nil];
    if ([a.fileType isEqualToString:NSFileTypeRegular] && [a.fileModificationDate compare:newest] == NSOrderedDescending)
      newest = a.fileModificationDate;
  }
  return newest;
}

// FNV-1a of the save of the game; 0 without one.
static uint64_t SaveMark(void)
{
  NSData *save = [NSData dataWithContentsOfFile:[@(gSaveDir.c_str()) stringByAppendingPathComponent:kSramFile]];
  if (save.length == 0) return 0;
  uint64_t hash = 0xcbf29ce484222325ull;
  const uint8_t *b = (const uint8_t *)save.bytes;
  for (NSUInteger i = 0; i < save.length; i++) hash = (hash ^ b[i]) * 0x100000001b3ull;
  return hash;
}

static void WriteResume(NSData *state)
{
  NSMutableData *d = [state mutableCopy];
  uint64_t mark = CFSwapInt64HostToBig(SaveMark());
  [d appendBytes:kResumeName length:8];
  [d appendBytes:&mark length:8];
  [d writeToFile:ResumePath() options:NSDataWritingAtomic error:nil];
}

// The resume state, unless the game saved after (then it starts normally).
static NSData *UsableResume(void)
{
  NSDictionary *a = [NSFileManager.defaultManager attributesOfItemAtPath:ResumePath() error:nil];
  if (!a || a.fileSize == 0) return nil;
  NSData *data = [NSData dataWithContentsOfFile:ResumePath()];
  const uint8_t *tail = data.length > kResumeTail ? (const uint8_t *)data.bytes + data.length - kResumeTail : NULL;
  const bool marked = tail && !memcmp(tail, kResumeName, 8);
  uint64_t then = 0;
  const uint64_t now = SaveMark();
  for (int i = 8; marked && i < 16; i++) then = then << 8 | tail[i];
  const bool late = marked && (then || now)
    ? then != now
    : [a.fileModificationDate timeIntervalSinceDate:NewestCartridgeSave()] < -kResumeSlack;
  if (late) {
    EmuLog(@"resume state older than the cartridge save: normal start");
    return nil;
  }
  if (marked) return [data subdataWithRange:NSMakeRange(0, data.length - kResumeTail)];
  // From now on a save made after wins, even if this point is dated tomorrow.
  WriteResume(data);
  return data;
}

static void SaveResumeOnCore(void)
{
  if (!gResumeChecked.load() || !gCore.serialize) return;
  size_t size = gCore.serialize_size();
  NSMutableData *d = [NSMutableData dataWithLength:size];
  if (size && gCore.serialize(d.mutableBytes, size)) {
    WriteResume(d);
  } else EmuLog(@"resume state not saved");
}

@interface RetrodexEmuThread : NSObject
+ (void)main:(id)unused;
@end

@implementation RetrodexEmuThread

+ (void)main:(id)unused
{
  uint64_t frames = 0, lastFrames = 0;
  mach_timebase_info_data_t tb;
  mach_timebase_info(&tb);
  auto toNs = [&](uint64_t t) { return (double)t * tb.numer / tb.denom; };
  uint64_t next = mach_absolute_time();
  CFTimeInterval lastReport = CACurrentMediaTime();
  while (gRunning.load()) {
    @autoreleasepool {
      DrainTasks();
      if (gPaused.load()) {
        usleep(10000);
        next = mach_absolute_time();
        continue;
      }
      gCore.run();
      gFramesRun++;
      frames++;
      // Paced by the clock at the chosen speed, corrected by the sound that waits.
      const int speed = gSpeed.load();
      const size_t fill = RingFill();
      const double frameNs = 1e9 * retrodex::frameSeconds(gFps > 1 ? gFps : 60, speed, true, fill, gSampleRate);
      next += (uint64_t)(frameNs * tb.denom / tb.numer);
      uint64_t now = mach_absolute_time();
      if (next > now) {
        mach_wait_until(next);
      } else if (toNs(now - next) > 100e6) {
        next = now; // too slow to keep up: don't try to catch up
      }
      CFTimeInterval t = CACurrentMediaTime();
      if (t - lastReport >= 10) {
        EmuLog(@"fps=%.1f speed=%dx sound=%.0f ms", (frames - lastFrames) / (t - lastReport), speed,
               retrodex::soundWaiting(fill, gSampleRate, speed) * 1000);
        lastFrames = frames;
        lastReport = t;
      }
    }
  }
  DrainTasks();
  gThreadDone.store(true);
}

@end

#pragma mark - Sound

@interface RetrodexEmuAudio : NSObject
@property (nonatomic, strong) AVAudioEngine *engine;
@property (nonatomic, strong) AVAudioSourceNode *source;
@end

@implementation RetrodexEmuAudio

- (BOOL)start
{
  AVAudioSession *session = AVAudioSession.sharedInstance;
  [session setCategory:AVAudioSessionCategoryAmbient error:nil];
  [session setActive:YES error:nil];
  AVAudioFormat *format = [[AVAudioFormat alloc] initStandardFormatWithSampleRate:gSampleRate channels:2];
  _engine = [AVAudioEngine new];
  __block retrodex::SpeedSound sound;
  _source = [[AVAudioSourceNode alloc] initWithFormat:format renderBlock:^OSStatus(
      BOOL *isSilence, const AudioTimeStamp *ts, AVAudioFrameCount count, AudioBufferList *out) {
    float *l = (float *)out->mBuffers[0].mData;
    float *r = out->mNumberBuffers > 1 ? (float *)out->mBuffers[1].mData : nullptr;
    size_t rd = gRingRead.load(std::memory_order_relaxed);
    size_t avail = gRingWrite.load(std::memory_order_acquire) - rd;
    size_t used = sound.read(gRing, kRing, rd, avail, gSampleRate, gSpeed.load(), count, [l, r](size_t i, int16_t left, int16_t right) {
      l[i] = left / 32768.0f;
      if (r) r[i] = right / 32768.0f;
    });
    gRingRead.store(rd + used, std::memory_order_release);
    return noErr;
  }];
  [_engine attachNode:_source];
  [_engine connect:_source to:_engine.mainMixerNode format:format];
  NSError *error = nil;
  if (![_engine startAndReturnError:&error]) {
    EmuLog(@"sound off: %@", error);
    return NO;
  }
  return YES;
}

- (void)resume
{
  if (_engine && !_engine.isRunning)
    [_engine startAndReturnError:nil];
}

- (void)pause
{
  [_engine pause];
}

- (void)stop
{
  [_engine stop];
  _engine = nil;
  _source = nil;
}

@end

#pragma mark - On-screen buttons

@interface RetrodexEmuButton : UIView
@property (nonatomic, copy) NSString *label;
@property (nonatomic) BOOL round;
@property (nonatomic) int retroId; // -1 = action button
@property (nonatomic, copy, nullable) void (^action)(void);
@property (nonatomic) BOOL pressed;
@property (nonatomic) BOOL lit; // the speed button while the game goes faster
@property (nonatomic, copy, nullable) NSString *padId; // its name in the layout, when it is not its label
@end

@implementation RetrodexEmuButton

- (instancetype)initWithLabel:(NSString *)label retroId:(int)retroId round:(BOOL)round
{
  if ((self = [super initWithFrame:CGRectZero])) {
    _label = [label copy];
    _retroId = retroId;
    _round = round;
    self.opaque = NO;
    self.backgroundColor = UIColor.clearColor;
    self.contentMode = UIViewContentModeRedraw;
    self.alpha = kButtonAlpha;
  }
  return self;
}

- (void)setPressed:(BOOL)pressed
{
  if (_pressed == pressed)
    return;
  _pressed = pressed;
  if (_retroId >= 0) {
    if (pressed) gTouchButtons.fetch_or(1u << _retroId);
    else gTouchButtons.fetch_and(~(1u << _retroId));
  }
  if (pressed)
    [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];
  [self setNeedsDisplay];
}

- (void)setLabel:(NSString *)label
{
  _label = [label copy];
  [self setNeedsDisplay];
}

- (void)setLit:(BOOL)lit
{
  _lit = lit;
  self.alpha = lit ? 0.9 : kButtonAlpha;
  [self setNeedsDisplay];
}

- (void)drawRect:(CGRect)rect
{
  CGRect r = CGRectInset(self.bounds, 1.5, 1.5);
  UIColor *mint = [UIColor colorWithRed:0x7C / 255.0 green:0xFF / 255.0 blue:0xC4 / 255.0 alpha:1];
  UIColor *violet = [UIColor colorWithRed:0x5B / 255.0 green:0x3F / 255.0 blue:0xD9 / 255.0 alpha:1];
  UIBezierPath *shape = _round ? [UIBezierPath bezierPathWithOvalInRect:r]
                               : [UIBezierPath bezierPathWithRoundedRect:r cornerRadius:r.size.height / 2];
  [_lit && !_pressed ? violet : [UIColor colorWithWhite:_pressed ? 0.55 : 0.15 alpha:0.85] setFill];
  [shape fill];
  [_lit ? mint : [UIColor colorWithWhite:1 alpha:0.9] setStroke];
  shape.lineWidth = 2;
  [shape stroke];
  CGFloat size = _round ? r.size.height * 0.42 : MIN(r.size.height * 0.5, r.size.width / MAX(3.0, _label.length * 0.75));
  NSDictionary *attrs = @{
    NSFontAttributeName: [UIFont systemFontOfSize:size weight:UIFontWeightBold],
    NSForegroundColorAttributeName: _lit ? mint : UIColor.whiteColor,
  };
  CGSize text = [_label sizeWithAttributes:attrs];
  [_label drawAtPoint:CGPointMake(CGRectGetMidX(r) - text.width / 2, CGRectGetMidY(r) - text.height / 2) withAttributes:attrs];
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { self.pressed = YES; }
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event
{
  BOOL was = _pressed;
  self.pressed = NO;
  if (was && _action) _action();
}
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { self.pressed = NO; }

@end

// 8 directions; diagonals only near 45° so a thumb slightly off the axis
// still walks straight.
@interface RetrodexEmuDPad : UIView
@property (nonatomic) uint32_t held;
@end

@implementation RetrodexEmuDPad

- (instancetype)init
{
  if ((self = [super initWithFrame:CGRectZero])) {
    self.opaque = NO;
    self.backgroundColor = UIColor.clearColor;
    self.contentMode = UIViewContentModeRedraw;
    self.alpha = kButtonAlpha;
  }
  return self;
}

- (void)setHeld:(uint32_t)held
{
  if (_held == held)
    return;
  uint32_t all = (1u << RETRO_DEVICE_ID_JOYPAD_UP) | (1u << RETRO_DEVICE_ID_JOYPAD_DOWN) |
                 (1u << RETRO_DEVICE_ID_JOYPAD_LEFT) | (1u << RETRO_DEVICE_ID_JOYPAD_RIGHT);
  gTouchButtons.fetch_and(~all);
  gTouchButtons.fetch_or(held);
  if (held && (held & ~_held))
    [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];
  _held = held;
  [self setNeedsDisplay];
}

- (void)track:(UITouch *)touch
{
  CGPoint p = [touch locationInView:self];
  CGFloat dx = p.x - CGRectGetMidX(self.bounds), dy = p.y - CGRectGetMidY(self.bounds);
  if (hypot(dx, dy) < self.bounds.size.width * 0.08) {
    self.held = 0;
    return;
  }
  double angle = atan2(-dy, dx) * 180 / M_PI; // 0 = right, 90 = up
  if (angle < 0) angle += 360;
  uint32_t up = 1u << RETRO_DEVICE_ID_JOYPAD_UP, down = 1u << RETRO_DEVICE_ID_JOYPAD_DOWN;
  uint32_t left = 1u << RETRO_DEVICE_ID_JOYPAD_LEFT, right = 1u << RETRO_DEVICE_ID_JOYPAD_RIGHT;
  const double d = 20; // half-width of the diagonal sectors
  uint32_t held;
  if (fabs(angle - 45) < d) held = up | right;
  else if (fabs(angle - 135) < d) held = up | left;
  else if (fabs(angle - 225) < d) held = down | left;
  else if (fabs(angle - 315) < d) held = down | right;
  else if (angle < 45 || angle >= 315) held = right;
  else if (angle < 135) held = up;
  else if (angle < 225) held = left;
  else held = down;
  self.held = held;
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { [self track:touches.anyObject]; }
- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { [self track:touches.anyObject]; }
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { self.held = 0; }
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { self.held = 0; }

- (void)drawRect:(CGRect)rect
{
  CGFloat s = self.bounds.size.width, arm = s / 3;
  UIBezierPath *cross = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(1.5, arm, s - 3, arm) cornerRadius:6];
  [cross appendPath:[UIBezierPath bezierPathWithRoundedRect:CGRectMake(arm, 1.5, arm, s - 3) cornerRadius:6]];
  cross.usesEvenOddFillRule = NO;
  [[UIColor colorWithWhite:0.15 alpha:0.85] setFill];
  [cross fill];
  [[UIColor colorWithWhite:0.55 alpha:0.9] setFill];
  if (_held & (1u << RETRO_DEVICE_ID_JOYPAD_UP)) UIRectFill(CGRectInset(CGRectMake(arm, 0, arm, arm), 2, 2));
  if (_held & (1u << RETRO_DEVICE_ID_JOYPAD_DOWN)) UIRectFill(CGRectInset(CGRectMake(arm, 2 * arm, arm, arm), 2, 2));
  if (_held & (1u << RETRO_DEVICE_ID_JOYPAD_LEFT)) UIRectFill(CGRectInset(CGRectMake(0, arm, arm, arm), 2, 2));
  if (_held & (1u << RETRO_DEVICE_ID_JOYPAD_RIGHT)) UIRectFill(CGRectInset(CGRectMake(2 * arm, arm, arm, arm), 2, 2));
  UIBezierPath *outline = [UIBezierPath bezierPath];
  CGFloat a = arm, b = 2 * arm, e = s - 1.5, o = 1.5;
  CGPoint pts[] = { {a, o}, {b, o}, {b, a}, {e, a}, {e, b}, {b, b}, {b, e}, {a, e}, {a, b}, {o, b}, {o, a}, {a, a} };
  [outline moveToPoint:pts[0]];
  for (int i = 1; i < 12; i++) [outline addLineToPoint:pts[i]];
  [outline closePath];
  outline.lineWidth = 2;
  [[UIColor colorWithWhite:1 alpha:0.9] setStroke];
  [outline stroke];
}

@end

#pragma mark - Save state slots

@interface RetrodexEmuSlotsController : UIViewController
@property (nonatomic) BOOL saving;
@property (nonatomic, copy) NSString *saveDir;
@property (nonatomic, copy) void (^picked)(int slot); // kNoSlot = cancelled
@end

static NSString *StatePath(NSString *dir, int slot)
{
  // Slot 1 keeps the name of the single quick save of Android 0.2.15.
  if (slot <= kQuick) return [dir stringByAppendingPathComponent:[NSString stringWithFormat:@"rapid-%d.state", 1 - slot]];
  return [dir stringByAppendingPathComponent:slot == 1 ? @"quick.state" : [NSString stringWithFormat:@"state-%d.state", slot]];
}

static NSString *ThumbPath(NSString *dir, int slot)
{
  if (slot <= kQuick) return [dir stringByAppendingPathComponent:[NSString stringWithFormat:@"rapid-%d.png", 1 - slot]];
  return [dir stringByAppendingPathComponent:[NSString stringWithFormat:@"state-%d.png", slot]];
}

static NSString *SlotName(int slot)
{
  if (slot == kQuick) return T(@"slotQuick");
  return [NSString stringWithFormat:T(slot < kQuick ? @"slotQuickBefore" : @"slot"), abs(slot)];
}

// The moment before the last state was loaded, to go back to after a wrong touch. Only of this run of the game.
static NSString *BeforeLoadPath(NSString *dir) { return [dir stringByAppendingPathComponent:@"before-load.state"]; }

static NSString *SavedAt(NSDate *date)
{
  NSDateFormatter *f = [NSDateFormatter new];
  const char *env = getenv("RETRODEX_LANG");
  f.locale = [NSLocale localeWithLocaleIdentifier:env ? @(env) : @"en"];
  if ([NSCalendar.currentCalendar isDateInToday:date]) {
    f.dateStyle = NSDateFormatterNoStyle;
    f.timeStyle = NSDateFormatterShortStyle;
    return [NSString stringWithFormat:T(@"today"), [f stringFromDate:date]];
  }
  f.dateStyle = NSDateFormatterMediumStyle;
  f.timeStyle = NSDateFormatterShortStyle;
  return [f stringFromDate:date];
}

@implementation RetrodexEmuSlotsController

- (void)viewDidLoad
{
  [super viewDidLoad];
  self.view.backgroundColor = [UIColor colorWithWhite:0 alpha:0.6];
  BOOL landscape = self.view.bounds.size.width > self.view.bounds.size.height;

  UIView *panel = [UIView new];
  panel.backgroundColor = [UIColor colorWithRed:0x16 / 255.0 green:0x0B / 255.0 blue:0x3A / 255.0 alpha:1];
  panel.layer.cornerRadius = 18;
  panel.translatesAutoresizingMaskIntoConstraints = NO;
  [self.view addSubview:panel];

  UILabel *title = [UILabel new];
  title.text = T(_saving ? @"saveTitle" : @"loadTitle");
  title.textColor = UIColor.whiteColor;
  title.font = [UIFont systemFontOfSize:19 weight:UIFontWeightBold];

  UIStackView *cards = [UIStackView new];
  cards.axis = landscape ? UILayoutConstraintAxisHorizontal : UILayoutConstraintAxisVertical;
  cards.spacing = 10;
  cards.distribution = UIStackViewDistributionFillEqually;
  NSFileManager *fm = NSFileManager.defaultManager;
  // To load: also the quick states of the two buttons, when there are.
  NSMutableArray<NSNumber *> *shown = [NSMutableArray new];
  if (!_saving)
    for (int q = 0; q < kQuicks; q++)
      if ([fm fileExistsAtPath:StatePath(_saveDir, kQuick - q)]) [shown addObject:@(kQuick - q)];
  for (int slot = 1; slot <= kSlots; slot++) [shown addObject:@(slot)];
  BOOL many = shown.count > kSlots; // smaller, so that they all fit
  for (NSNumber *number in shown) {
    int slot = number.intValue;
    NSString *path = StatePath(_saveDir, slot);
    BOOL full = [fm fileExistsAtPath:path];
    BOOL enabled = _saving || full;
    UIControl *card = [UIControl new];
    card.tag = slot + 10;
    card.enabled = enabled;
    card.alpha = enabled ? 1 : 0.45;
    card.backgroundColor = enabled ? [UIColor colorWithRed:0x26 / 255.0 green:0x1B / 255.0 blue:0x57 / 255.0 alpha:1]
                                   : [UIColor colorWithRed:0x1B / 255.0 green:0x13 / 255.0 blue:0x40 / 255.0 alpha:1];
    card.layer.cornerRadius = 14;
    card.layer.borderWidth = 2;
    card.layer.borderColor = (enabled ? [UIColor colorWithRed:0x7A / 255.0 green:0x62 / 255.0 blue:0xF0 / 255.0 alpha:1]
                                      : [UIColor colorWithRed:0x33 / 255.0 green:0x26 / 255.0 blue:0x6E / 255.0 alpha:1]).CGColor;
    [card addTarget:self action:@selector(cardTapped:) forControlEvents:UIControlEventTouchUpInside];

    UIImageView *thumb = [UIImageView new];
    thumb.contentMode = UIViewContentModeScaleAspectFit;
    thumb.backgroundColor = [UIColor colorWithRed:0x0F / 255.0 green:0x0A / 255.0 blue:0x24 / 255.0 alpha:1];
    thumb.layer.cornerRadius = 8;
    thumb.clipsToBounds = YES;
    thumb.layer.magnificationFilter = kCAFilterNearest;
    if (full) thumb.image = [UIImage imageWithContentsOfFile:ThumbPath(_saveDir, slot)];
    CGFloat tw = many ? 72 : landscape ? 132 : 96;
    [thumb.widthAnchor constraintEqualToConstant:tw].active = YES;
    [thumb.heightAnchor constraintEqualToConstant:tw * 2 / 3].active = YES;

    UILabel *name = [UILabel new];
    name.text = SlotName(slot);
    name.textColor = UIColor.whiteColor;
    name.font = [UIFont systemFontOfSize:many && landscape ? 13 : 15 weight:UIFontWeightBold];
    name.adjustsFontSizeToFitWidth = YES;
    name.minimumScaleFactor = 0.7;
    UILabel *when = [UILabel new];
    NSDate *date = [[fm attributesOfItemAtPath:path error:nil] fileModificationDate];
    when.text = full && date ? SavedAt(date) : T(@"empty");
    when.textColor = [UIColor colorWithRed:0xB9 / 255.0 green:0xB0 / 255.0 blue:0xE0 / 255.0 alpha:1];
    when.font = [UIFont systemFontOfSize:many && landscape ? 11 : 13];
    when.adjustsFontSizeToFitWidth = YES;
    when.minimumScaleFactor = 0.7;
    UIStackView *texts = [[UIStackView alloc] initWithArrangedSubviews:@[ name, when ]];
    texts.axis = UILayoutConstraintAxisVertical;
    texts.spacing = 2;

    UIStackView *inner = [[UIStackView alloc] initWithArrangedSubviews:@[ thumb, texts ]];
    inner.axis = landscape ? UILayoutConstraintAxisVertical : UILayoutConstraintAxisHorizontal;
    inner.alignment = landscape ? UIStackViewAlignmentLeading : UIStackViewAlignmentCenter;
    inner.spacing = landscape ? 6 : 12;
    inner.userInteractionEnabled = NO;
    inner.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:inner];
    [NSLayoutConstraint activateConstraints:@[
      [inner.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:10],
      [inner.trailingAnchor constraintLessThanOrEqualToAnchor:card.trailingAnchor constant:-10],
      [inner.topAnchor constraintEqualToAnchor:card.topAnchor constant:10],
      [inner.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-10],
    ]];
    [cards addArrangedSubview:card];
  }

  UIButton *cancel = [UIButton buttonWithType:UIButtonTypeSystem];
  [cancel setTitle:T(@"cancel") forState:UIControlStateNormal];
  [cancel setTitleColor:[UIColor colorWithRed:0x7C / 255.0 green:0xFF / 255.0 blue:0xC4 / 255.0 alpha:1] forState:UIControlStateNormal];
  cancel.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
  [cancel addTarget:self action:@selector(cancelTapped) forControlEvents:UIControlEventTouchUpInside];

  UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[ title, cards, cancel ]];
  stack.axis = UILayoutConstraintAxisVertical;
  stack.spacing = 14;
  stack.alignment = UIStackViewAlignmentFill;
  stack.translatesAutoresizingMaskIntoConstraints = NO;
  [panel addSubview:stack];
  UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
  CGFloat wideAt = !landscape ? 420 : many ? 760 : 560;
  [NSLayoutConstraint activateConstraints:@[
    [panel.centerXAnchor constraintEqualToAnchor:safe.centerXAnchor],
    [panel.centerYAnchor constraintEqualToAnchor:safe.centerYAnchor],
    [panel.widthAnchor constraintLessThanOrEqualToAnchor:safe.widthAnchor constant:-24],
    [panel.widthAnchor constraintLessThanOrEqualToConstant:wideAt],
    [panel.heightAnchor constraintLessThanOrEqualToAnchor:safe.heightAnchor constant:-16],
    [stack.leadingAnchor constraintEqualToAnchor:panel.leadingAnchor constant:16],
    [stack.trailingAnchor constraintEqualToAnchor:panel.trailingAnchor constant:-16],
    [stack.topAnchor constraintEqualToAnchor:panel.topAnchor constant:16],
    [stack.bottomAnchor constraintEqualToAnchor:panel.bottomAnchor constant:-10],
  ]];
  NSLayoutConstraint *wide = [panel.widthAnchor constraintEqualToConstant:wideAt];
  wide.priority = UILayoutPriorityDefaultHigh;
  wide.active = YES;
}

- (void)cardTapped:(UIControl *)card
{
  int slot = (int)card.tag - 10;
  void (^picked)(int) = _picked;
  [self dismissViewControllerAnimated:YES completion:^{ picked(slot); }];
}

- (void)cancelTapped
{
  void (^picked)(int) = _picked;
  [self dismissViewControllerAnimated:YES completion:^{ picked(kNoSlot); }];
}

@end

#pragma mark - The game screen

static NSString *const kQuickKeysOff = @"RetrodexQuickKeysOff";
// The picture filter of the games, chosen in the Settings or in a game's menu: one for all of them.
static NSString *const kFilter = @"RetrodexPictureFilter";
static NSArray<NSString *> *Filters(void) { return @[ @"none", @"smooth", @"lcd", @"crt" ]; }
static retrodex::Filter ChosenFilter(void)
{
  return retrodex::filterNamed([NSUserDefaults.standardUserDefaults stringForKey:kFilter].UTF8String ?: "");
}
static NSString *FilterTitle(void)
{
  NSString *name = @(retrodex::filterName(ChosenFilter()));
  if ([name isEqualToString:@"none"]) return T(@"filter");
  return [NSString stringWithFormat:T(@"filterOn"), T([@"filter-" stringByAppendingString:name])];
}

/// A screen of the game through the filter.
struct FilteredScreen {
  retrodex::FilteredPicture picture;
  std::vector<uint32_t> out;
};

static BOOL QuickKeys(void) { return ![NSUserDefaults.standardUserDefaults boolForKey:kQuickKeysOff]; }

// GBAPortrait: a GBA or Game Boy game with the phone upright, the choice of the Settings.
typedef NS_ENUM(NSInteger, RetrodexEmuMode) { RetrodexEmuModeGBA, RetrodexEmuModeGBAPortrait, RetrodexEmuModeDSPortrait, RetrodexEmuModeDSLandscape };

@interface RetrodexEmuViewController : UIViewController
@property (nonatomic, copy) NSString *system;
@property (nonatomic, copy) NSString *gameTitle;
@property (nonatomic, copy) NSString *saveDir;
@property (nonatomic, copy, nullable) NSString *rom;
@property (nonatomic, copy, nullable) void (^onExit)(void);
@property (nonatomic) BOOL leaving; // the app behind is upright: so is this screen, from now
// "Button and screen layout" from the Settings: no game runs, a sample picture
// is in its place and the page is open; closing it closes the screen.
@property (nonatomic) BOOL setup;
@property (nonatomic) BOOL setupUpright; // the player's choice in the Settings
@property (nonatomic, readonly) BOOL isDS;
// The other games, when the player chose to hold the phone upright.
@property (nonatomic, readonly) BOOL isUpright;
@end

@interface RetrodexEmuWindow : UIWindow
@end
@implementation RetrodexEmuWindow
@end

static __weak RetrodexEmuViewController *gScreen;
#if TARGET_OS_SIMULATOR
static UIInterfaceOrientationMask gTestTurn; // 0 = as always
#endif

@implementation RetrodexEmuViewController {
  CALayer *_screen;
  CALayer *_lower;            // DS: the touch screen; _screen is then the upper one
  UIView *_controls;
  UIButton *_menuButton;
  RetrodexEmuMode _mode;
  __weak RetrodexEmuButton *_speedButton;
  BOOL _canUndoLoad;            // before-load.state is of this run
  BOOL _stateBusy;              // a state is being written or read: a second touch of the quick buttons waits
  BOOL _menuOpen;
  BOOL _exiting;
  CGRect _gameRect;             // GBA: where the picture may go
  retrodex::DsScreens _dsHome;  // DS: the screens where the app puts them, in _area; upright GBA: its picture
  retrodex::DsScreens _ds;      // and where they are
  CADisplayLink *_link;
  NSTimer *_autosave, *_subtitles;
  RetrodexEmuAudio *_audio;
  UITouch *_pointerTouch;
  unsigned _shownW, _shownH;
  float _shownAspect;
  UILabel *_toast;
  retrodex::Filter _filter;
  FilteredScreen _filtered[2]; // the picture, or the two screens of a DS
  UIView *_filterPage;
  NSMutableArray *_observers;
  RetrodexPadEditor *_editor; // open while the player moves the buttons
  retrodex::PadLayout _home;  // the buttons where the app puts them
  CGRect _area;               // where _home is in the view
  BOOL _setupWaited;          // from the Settings, the turn did not come: see relayout
}

- (BOOL)isDS { return [_system isEqualToString:@"nds"]; }
// "Button and screen layout" from the Settings, for the RPG Maker games.
- (BOOL)isRPG { return _setup && [_system isEqualToString:@"rpg"]; }
- (BOOL)isUpright { return !self.isDS && (_setup ? _setupUpright : RetrodexGameLauncher.upright); }
// The player can move the picture: the two screens of a DS, the one of an upright game.
- (BOOL)placesScreens { return self.isDS || self.isUpright; }

- (UIInterfaceOrientationMask)supportedInterfaceOrientations
{
#if TARGET_OS_SIMULATOR
  if (gTestTurn) return gTestTurn;
  if (getenv("RETRODEX_TEST_TURN")) return UIInterfaceOrientationMaskLandscape;
#endif
  if (_leaving) return UIInterfaceOrientationMaskPortrait;
  // GBA in landscape (either way), or upright by choice; DS turns freely, like on Android.
  if (self.isUpright)
    return UIInterfaceOrientationMaskPortrait;
  if (self.isDS)
    return UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPad ? UIInterfaceOrientationMaskAll
                                                                                : UIInterfaceOrientationMaskAllButUpsideDown;
  return UIInterfaceOrientationMaskLandscape;
}

- (BOOL)prefersStatusBarHidden { return YES; }
- (BOOL)prefersHomeIndicatorAutoHidden { return YES; }
- (UIRectEdge)preferredScreenEdgesDeferringSystemGestures { return UIRectEdgeAll; }

- (void)viewDidLoad
{
  [super viewDidLoad];
  self.view.backgroundColor = UIColor.blackColor;
  self.view.multipleTouchEnabled = YES;
  _screen = [CALayer layer];
  _lower = [CALayer layer];
  for (CALayer *screen in @[_screen, _lower]) {
    screen.magnificationFilter = kCAFilterNearest;
    screen.minificationFilter = kCAFilterLinear;
    [self.view.layer addSublayer:screen];
  }
  _controls = [[UIView alloc] initWithFrame:self.view.bounds];
  _controls.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
  _controls.multipleTouchEnabled = YES;
  [self.view addSubview:_controls];

  _menuButton = [UIButton buttonWithType:UIButtonTypeSystem];
  [_menuButton setImage:[UIImage systemImageNamed:@"line.3.horizontal.circle.fill"] forState:UIControlStateNormal];
  _menuButton.tintColor = UIColor.whiteColor;
  // The drawing as big as the button, also on an iPad.
  _menuButton.contentHorizontalAlignment = UIControlContentHorizontalAlignmentFill;
  _menuButton.contentVerticalAlignment = UIControlContentVerticalAlignmentFill;
  _menuButton.alpha = kButtonAlpha;
  _menuButton.accessibilityLabel = T(@"menu");
  [_menuButton addTarget:self action:@selector(openMenu) forControlEvents:UIControlEventTouchUpInside];
  [self.view addSubview:_menuButton];

  gScreen = self;
  if (self.isRPG) {
    // The buttons of an RPG Maker game are a view of their own, with its page.
    for (UIView *v in @[_controls, _menuButton]) v.hidden = YES;
    __weak RetrodexEmuViewController *weak = self;
    UIView *pad = [RetrodexGamepad setupViewUpright:_setupUpright onClose:^{ [weak closeSetup]; }];
    pad.frame = self.view.bounds;
    [self.view addSubview:pad];
#if TARGET_OS_SIMULATOR
    [self startSetupTest];
#endif
    return;
  }
  if (_setup) {
    // Nothing runs: the sample is the picture, for good.
    _screen.contents = (__bridge id)RetrodexSampleGame(self.isDS ? 256 : 240, self.isDS ? 192 : 160, 0).CGImage;
    if (self.isDS)
      _lower.contents = (__bridge id)RetrodexSampleGame(256, 192, 1).CGImage;
#if TARGET_OS_SIMULATOR
    [self startSetupTest];
#endif
    return;
  }

  [self takeFilter];
  _link = [CADisplayLink displayLinkWithTarget:self selector:@selector(showFrame)];
  [_link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
  _autosave = [NSTimer scheduledTimerWithTimeInterval:kAutosave repeats:YES block:^(NSTimer *t) {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{ RunOnCore(^{ WatchSramOnCore(); }); });
  }];

  _audio = [RetrodexEmuAudio new];
  [_audio start];
  [self startSubtitles];

  _observers = [NSMutableArray new];
  NSNotificationCenter *nc = NSNotificationCenter.defaultCenter;
  __weak RetrodexEmuViewController *weak = self;
  [_observers addObject:[nc addObserverForName:UIApplicationWillResignActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n) {
    [weak appPaused];
  }]];
  [_observers addObject:[nc addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n) {
    [weak appResumed];
  }]];
  [_observers addObject:[nc addObserverForName:AVAudioSessionInterruptionNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n) {
    if ([n.userInfo[AVAudioSessionInterruptionTypeKey] unsignedIntegerValue] == AVAudioSessionInterruptionTypeEnded)
      [weak appResumed];
  }]];
  [_observers addObject:[nc addObserverForName:GCControllerDidConnectNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n) {
    [weak attachControllers];
  }]];
  [_observers addObject:[nc addObserverForName:GCControllerDidDisconnectNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n) {
    [weak attachControllers];
  }]];
  [self attachControllers];
#if TARGET_OS_SIMULATOR
  [self startTestScript];
#endif
}

- (void)dealloc
{
  for (id o in _observers)
    [NSNotificationCenter.defaultCenter removeObserver:o];
}

#pragma mark Subtitles

/// Some ten times a second: a copy of the console's memory between two frames,
/// the words looked for elsewhere, then told to the strip over the picture.
- (void)startSubtitles
{
  const bool ds = self.isDS;
  if (!_rom || (!ds && ![_system isEqualToString:@"gba"]))
    return;
  [RetrodexSubtitles startForGame:_rom.stringByDeletingLastPathComponent];
  __weak RetrodexEmuViewController *weak = self;
  NSString *rom = _rom;
  dispatch_queue_t queue = dispatch_queue_create("retrodex-words", DISPATCH_QUEUE_SERIAL);
  __block std::shared_ptr<retrodex::GbaText> gba;
  __block std::shared_ptr<retrodex::DsText> nds;
  __block BOOL busy = NO, begun = NO;
  __block NSString *last = @"";
  _subtitles = [NSTimer timerWithTimeInterval:0.1 repeats:YES block:^(NSTimer *t) {
    RetrodexEmuViewController *me = weak;
    if (!me || me->_exiting)
      return;
    [RetrodexSubtitles placeInView:me.view picture:me->_screen.frame under:me->_controls];
    if (busy || me->_stateBusy || gPaused.load() || !gResumeChecked.load() || !RetrodexSubtitles.reading)
      return;
    busy = YES;
    dispatch_async(queue, ^{
      if (!begun) {
        begun = YES;
        std::string names;
        if (ds) {
          NSFileHandle *file = [NSFileHandle fileHandleForReadingAtPath:rom];
          NSData *head = [file readDataOfLength:16];
          [file closeFile];
          const std::string code = head.length == 16 ? std::string((const char *)head.bytes + 12, 4) : "";
          if (retrodex::DsText::reads(code)) nds = std::make_shared<retrodex::DsText>(code);
          NSURL *assets = [[NSBundle bundleForClass:RetrodexGameLauncher.class] URLForResource:@"RetrodexEngineAssets" withExtension:@"bundle"];
          NSString *list = [NSString stringWithContentsOfURL:[assets URLByAppendingPathComponent:@"species.txt"] encoding:NSUTF8StringEncoding error:nil];
          names = [[list componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet] componentsJoinedByString:@"\x1f"].UTF8String ?: "";
        } else if (NSData *all = [NSData dataWithContentsOfFile:rom options:NSDataReadingMappedIfSafe error:nil]) {
          const uint8_t *bytes = (const uint8_t *)all.bytes;
          gba = std::make_shared<retrodex::GbaText>(std::vector<uint8_t>(bytes, bytes + all.length));
          for (const auto &name : gba->names()) names += (names.empty() ? "" : "\x1f") + retrodex::utf8(name);
        }
        NSString *told = @(retrodex::base64(names).c_str());
        dispatch_async(dispatch_get_main_queue(), ^{ if (weak) [RetrodexSubtitles names:told]; });
      }
      if (!gba && !nds)
        return; // a game that is not read: "busy" for good
      __block NSData *memory = nil, *picture = nil;
      RunOnCore(^{
        if (!gRunning.load())
          return;
        if (!ds) {
          NSMutableData *state = [NSMutableData dataWithLength:gCore.serialize_size()];
          if (gCore.serialize(state.mutableBytes, state.length)) memory = state;
          return;
        }
        const void *ram = gCore.get_memory_data(RETRO_MEMORY_SYSTEM_RAM);
        if (ram) memory = [NSData dataWithBytes:ram length:MIN(gCore.get_memory_size(RETRO_MEMORY_SYSTEM_RAM), (size_t)0x400000)];
        // A small picture of the upper screen: the core draws one above the other.
        std::lock_guard<std::mutex> lock(gVideoLock);
        if (gFrameW < 64 || gFrameH < 96 || gFrame.size() < (size_t)gFrameW * gFrameH) return;
        std::vector<uint32_t> small(retrodex::DsText::WIDE * retrodex::DsText::HIGH);
        for (size_t y = 0; y < 48; y++)
          for (size_t x = 0; x < 64; x++) small[y * 64 + x] = gFrame[(4 * y + 1) * gFrameH / 384 * gFrameW + (4 * x + 1) * gFrameW / 256];
        picture = [NSData dataWithBytes:small.data() length:small.size() * 4];
      });
      if (memory && ds) {
        nds->look((const uint8_t *)memory.bytes, memory.length);
        if (picture) nds->seen((const uint32_t *)picture.bytes);
      } else if (memory) gba->look((const uint8_t *)memory.bytes, memory.length);
      const retrodex::Words &words = ds ? (const retrodex::Words &)*nds : *gba;
      NSString *now = @(words.told().c_str());
      const BOOL fight = words.fight;
      dispatch_async(dispatch_get_main_queue(), ^{
        busy = NO;
        if (!weak || [now isEqualToString:last])
          return;
        last = now;
        [RetrodexSubtitles say:now fight:fight];
      });
    });
  }];
  [NSRunLoop.mainRunLoop addTimer:_subtitles forMode:NSRunLoopCommonModes];
}

- (void)showSubtitles
{
  __weak RetrodexEmuViewController *weak = self;
  [RetrodexSubtitles openSettingsFrom:self closed:^{ [weak closeMenu]; }];
}

#pragma mark Layout

- (RetrodexEmuMode)currentMode
{
  if (!self.isDS)
    return self.isUpright ? RetrodexEmuModeGBAPortrait : RetrodexEmuModeGBA;
  CGSize s = self.view.bounds.size;
  return s.height >= s.width ? RetrodexEmuModeDSPortrait : RetrodexEmuModeDSLandscape;
}

- (void)viewDidLayoutSubviews
{
  [super viewDidLayoutSubviews];
  [self relayout];
}

- (void)viewWillTransitionToSize:(CGSize)size withTransitionCoordinator:(id<UIViewControllerTransitionCoordinator>)coordinator
{
  [super viewWillTransitionToSize:size withTransitionCoordinator:coordinator];
  [coordinator animateAlongsideTransition:nil completion:^(id ctx) {
    [self relayout];
    if (self->_filterPage) [self showFilters];
  }];
}

- (void)relayout
{
  if (self.isRPG)
    return; // the pad lays itself out
  CGRect safe = UIEdgeInsetsInsetRect(self.view.bounds, self.view.safeAreaInsets);
  CGFloat w = safe.size.width, h = safe.size.height, ox = safe.origin.x, oy = safe.origin.y;
  if (w <= 0 || h <= 0)
    return;
  RetrodexEmuMode mode = [self currentMode];
  _mode = mode;
  _area = safe;
  for (UIView *v in _controls.subviews.copy)
    [v removeFromSuperview];
  // From the Settings the buttons are placed also with a controller connected.
  BOOL controller = !_setup && RetrodexEmuControllerConnected();
  _controls.hidden = controller;

  // Sizes from the approved Android layout, drawn for a 380 pt tall landscape
  // screen (or a 380 pt wide portrait one), scaled to this one.
  switch (mode) {
    case RetrodexEmuModeGBA: {
      CGFloat s = h / 380;
      CGFloat band = controller ? 0 : 124 * s;
      CGFloat frame = MIN(MIN(h * 1.5, w - 2 * band), w);
      _gameRect = CGRectMake(ox + (w - frame) / 2, oy + (h - frame / 1.5) / 2, frame, frame / 1.5);
      auto right = ^CGFloat(CGFloat x, CGFloat size) { return ox + w - (x + size) * s; };
      [self button:@"L" key:RETRO_DEVICE_ID_JOYPAD_L frame:CGRectMake(ox + 14 * s, oy + 14 * s, 96 * s, 32 * s) round:NO];
      [self button:@"R" key:RETRO_DEVICE_ID_JOYPAD_R frame:CGRectMake(right(14, 96), oy + 14 * s, 96 * s, 32 * s) round:NO];
      [self dpad:CGRectMake(ox + 14 * s, oy + 198 * s, 102 * s, 102 * s)];
      [self button:@"A" key:RETRO_DEVICE_ID_JOYPAD_A frame:CGRectMake(right(12, 54), oy + 194 * s, 54 * s, 54 * s) round:YES];
      [self button:@"B" key:RETRO_DEVICE_ID_JOYPAD_B frame:CGRectMake(right(64, 54), oy + 250 * s, 54 * s, 54 * s) round:YES];
      [self button:@"SELECT" key:RETRO_DEVICE_ID_JOYPAD_SELECT frame:CGRectMake(ox + 18 * s, oy + 332 * s, 90 * s, 28 * s) round:NO];
      [self button:@"START" key:RETRO_DEVICE_ID_JOYPAD_START frame:CGRectMake(right(18, 90), oy + 332 * s, 90 * s, 28 * s) round:NO];
      [self speedButton:CGRectMake(right(32, 60), oy + 60 * s, 60 * s, 26 * s)];
      [self quickButtons:CGRectMake(ox + 14 * s, oy + 104 * s, 44 * s, 40 * s) load:CGRectMake(right(14, 44), oy + 104 * s, 44 * s, 40 * s)];
      CGFloat m = 30 * s;
      _menuButton.frame = CGRectMake(ox + w / 2 - m / 2, oy + 4 * s, m, m);
      break;
    }
    case RetrodexEmuModeGBAPortrait: {
      // The buttons of a DS held upright, without X and Y; the picture above them.
      CGFloat s = w / 380;
      auto y = ^CGFloat(CGFloat top) { return oy + h - (780 - top) * s; };
      auto right = ^CGFloat(CGFloat x, CGFloat size) { return ox + w - (x + size) * s; };
      // A Game Boy is almost square.
      _dsHome = retrodex::DsScreens::upright(w, h, 0, [_system isEqualToString:@"gba"] ? 2.0 / 3 : 0.9);
      [self button:@"L" key:RETRO_DEVICE_ID_JOYPAD_L frame:CGRectMake(ox + 14 * s, y(584), 84 * s, 30 * s) round:NO];
      [self button:@"R" key:RETRO_DEVICE_ID_JOYPAD_R frame:CGRectMake(right(14, 84), y(584), 84 * s, 30 * s) round:NO];
      [self dpad:CGRectMake(ox + 24 * s, y(626), 120 * s, 120 * s)];
      [self button:@"A" key:RETRO_DEVICE_ID_JOYPAD_A frame:CGRectMake(right(18, 56), y(640), 56 * s, 56 * s) round:YES];
      [self button:@"B" key:RETRO_DEVICE_ID_JOYPAD_B frame:CGRectMake(right(70, 56), y(690), 56 * s, 56 * s) round:YES];
      [self button:@"SELECT" key:RETRO_DEVICE_ID_JOYPAD_SELECT frame:CGRectMake(ox + 132 * s, y(722), 54 * s, 24 * s) round:NO];
      [self button:@"START" key:RETRO_DEVICE_ID_JOYPAD_START frame:CGRectMake(ox + 194 * s, y(722), 54 * s, 24 * s) round:NO];
      [self speedButton:CGRectMake(ox + 162 * s, y(640), 56 * s, 26 * s)];
      [self quickButtons:CGRectMake(ox + 106 * s, y(584), 40 * s, 30 * s) load:CGRectMake(right(106, 40), y(584), 40 * s, 30 * s)];
      CGFloat m = 30 * s;
      _menuButton.frame = controller ? CGRectMake(ox + w - m - 6, oy + 6, m, m)
                                     : CGRectMake(ox + w / 2 - m / 2, y(584), m, m);
      break;
    }
    case RetrodexEmuModeDSPortrait: {
      CGFloat s = w / 380;
      auto y = ^CGFloat(CGFloat top) { return oy + h - (780 - top) * s; };
      auto right = ^CGFloat(CGFloat x, CGFloat size) { return ox + w - (x + size) * s; };
      // The two screens fill the width, above the buttons.
      CGFloat bottom = controller ? oy + h : y(574);
      CGFloat wide = MIN(w, MAX(bottom - oy, h * 0.4) / 1.5);
      _dsHome = retrodex::DsScreens(w, h, s, 0);
      _dsHome.setHome(retrodex::DsScreens::kUpper, (w - wide) / 2, 0, wide);
      _dsHome.setHome(retrodex::DsScreens::kTouch, (w - wide) / 2, wide * 0.75, wide);
      [self button:@"L" key:RETRO_DEVICE_ID_JOYPAD_L frame:CGRectMake(ox + 14 * s, y(584), 84 * s, 30 * s) round:NO];
      [self button:@"R" key:RETRO_DEVICE_ID_JOYPAD_R frame:CGRectMake(right(14, 84), y(584), 84 * s, 30 * s) round:NO];
      [self dpad:CGRectMake(ox + 24 * s, y(626), 120 * s, 120 * s)];
      [self button:@"X" key:RETRO_DEVICE_ID_JOYPAD_X frame:CGRectMake(right(62, 44), y(620), 44 * s, 44 * s) round:YES];
      [self button:@"Y" key:RETRO_DEVICE_ID_JOYPAD_Y frame:CGRectMake(right(110, 44), y(664), 44 * s, 44 * s) round:YES];
      [self button:@"A" key:RETRO_DEVICE_ID_JOYPAD_A frame:CGRectMake(right(14, 44), y(664), 44 * s, 44 * s) round:YES];
      [self button:@"B" key:RETRO_DEVICE_ID_JOYPAD_B frame:CGRectMake(right(62, 44), y(708), 44 * s, 44 * s) round:YES];
      [self button:@"SELECT" key:RETRO_DEVICE_ID_JOYPAD_SELECT frame:CGRectMake(ox + 132 * s, y(722), 54 * s, 24 * s) round:NO];
      [self button:@"START" key:RETRO_DEVICE_ID_JOYPAD_START frame:CGRectMake(ox + 194 * s, y(722), 54 * s, 24 * s) round:NO];
      [self speedButton:CGRectMake(ox + 162 * s, y(640), 56 * s, 26 * s)];
      [self quickButtons:CGRectMake(ox + 106 * s, y(584), 40 * s, 30 * s) load:CGRectMake(right(106, 40), y(584), 40 * s, 30 * s)];
      CGFloat m = 30 * s;
      _menuButton.frame = controller ? CGRectMake(ox + w - m - 6, oy + 6, m, m)
                                     : CGRectMake(ox + w / 2 - m / 2, y(584), m, m);
      break;
    }
    case RetrodexEmuModeDSLandscape: {
      CGFloat s = h / 380;
      CGFloat band = controller ? 0 : 150 * s;
      CGFloat frame = MIN(MIN(h * 16 / 9, w - band), w);
      CGFloat fh = frame * 9 / 16;
      // On a screen less wide than usual (iPad, iPhone SE) the picture is lower, and
      // so is the touch screen: L, SELECT and the swap button need room above it, and
      // so do the two of the quick state, beside L and R as on a long phone.
      CGFloat top = controller ? 0 : MIN(MAX(frame / 4 < 150 * s ? 46 * s : 0, 112 * s - fh / 3), MAX(0, h - fh));
      CGFloat column = frame / 4;
      CGFloat touch = top + fh / 3;
      // An iPad: the places Nello gave it. The game in the middle of the screen,
      // between two bands as wide as the d-pad with its margins, the touch screen
      // filling the left one, and the buttons the same at both sides.
      BOOL middle = !controller && w < h * 1.65;
      if (middle) {
        fh = MIN((w - 248 * s) * 0.75, 232 * s);
        column = (w - fh / 0.75) / 2;
        top = (h - fh) / 2;
        touch = h / 2 - 16 * s - column * 0.375;
      }
      // The big screen, and the touch screen in the middle of the column at its left.
      _dsHome = retrodex::DsScreens(w, h, s, 0);
      _dsHome.setHome(retrodex::DsScreens::kUpper, column, top, fh / 0.75);
      _dsHome.setHome(retrodex::DsScreens::kTouch, 0, touch, column);
      auto right = ^CGFloat(CGFloat x, CGFloat size) { return ox + w - (x + size) * s; };
      [self button:@"L" key:RETRO_DEVICE_ID_JOYPAD_L frame:CGRectMake(ox + 14 * s, oy + 12 * s, 96 * s, 30 * s) round:NO];
      [self button:@"R" key:RETRO_DEVICE_ID_JOYPAD_R frame:CGRectMake(right(14, 96), oy + 12 * s, 96 * s, 30 * s) round:NO];
      [self button:@"SELECT" key:RETRO_DEVICE_ID_JOYPAD_SELECT frame:CGRectMake(ox + 18 * s, oy + 50 * s, 90 * s, 26 * s) round:NO];
      [self button:@"START" key:RETRO_DEVICE_ID_JOYPAD_START frame:CGRectMake(right(18, 90), oy + 50 * s, 90 * s, 26 * s) round:NO];
      CGFloat row = middle ? oy + 82 * s : oy + touch - 36 * s;
      // The quick state beside L and R, as far from them as the picture allows.
      CGFloat qx = middle ? 114 * s : MIN(MAX(114 * s, MIN(column, w - frame) - 41 * s), 120 * s), qy = oy + 12 * s;
      RetrodexEmuButton *swap = [self button:@"⇄" key:-1 frame:middle ? CGRectMake(ox + 43 * s, row, 40 * s, 30 * s) : CGRectMake(ox + 5 * s, row, column - 10 * s, 30 * s) round:NO];
      __weak RetrodexEmuViewController *weak = self;
      swap.action = ^{ [weak swapScreens]; };
      // At the bottom, as on a long phone: on an iPad, right under the touch
      // screen, the d-pad would cover the text of the game.
      CGFloat padTop = middle || column < 150 * s ? h - 110 * s : MIN(top + fh * 2 / 3 + 11 * s, h - 110 * s);
      [self dpad:CGRectMake(ox + 22 * s, oy + padTop - (middle ? 9 * s : 0), 102 * s, 102 * s)]; // on an iPad level with X, Y, A, B
      CGFloat dy = oy + padTop - 20 * s;
      [self button:@"X" key:RETRO_DEVICE_ID_JOYPAD_X frame:CGRectMake(right(52, 40), dy, 40 * s, 40 * s) round:YES];
      [self button:@"Y" key:RETRO_DEVICE_ID_JOYPAD_Y frame:CGRectMake(right(96, 40), dy + 42 * s, 40 * s, 40 * s) round:YES];
      [self button:@"A" key:RETRO_DEVICE_ID_JOYPAD_A frame:CGRectMake(right(8, 40), dy + 42 * s, 40 * s, 40 * s) round:YES];
      [self button:@"B" key:RETRO_DEVICE_ID_JOYPAD_B frame:CGRectMake(right(52, 40), dy + 84 * s, 40 * s, 40 * s) round:YES];
      // On an iPad both under START, as the swap button is under SELECT.
      [self speedButton:CGRectMake(right(middle ? 33 : 45, 60), oy + (middle ? 118 : 136) * s, 60 * s, 26 * s)];
      [self quickButtons:CGRectMake(ox + qx, qy, 40 * s, 30 * s) load:CGRectMake(ox + w - qx - 40 * s, qy, 40 * s, 30 * s)];
      CGFloat m = 30 * s;
      _menuButton.frame = middle ? CGRectMake(right(48, 30), row, m, m)
                                 : CGRectMake(ox + w - band / 2 - m / 2 - (controller ? m : 0), oy + 92 * s, m, m);
      break;
    }
  }
  if (self.placesScreens) {
    _ds = _dsHome;
    _ds.load(RetrodexPadSaved(RetrodexPadScreens([self padKind])));
    [self placeScreens];
  }
  _shownW = 0; // place the picture again
  [self placeImage];
  BOOL tall = mode == RetrodexEmuModeDSPortrait || mode == RetrodexEmuModeGBAPortrait;
  [self putButtonsIn:safe unit:(tall ? w : h) / 380 controller:controller];
  // Not on the screen as it was a moment before the turn (the Settings stand):
  // places read at that size would not be the saved ones, and the page would
  // ask to save them. A screen that does not turn gets the page all the same.
  if (_setup && !_editor) {
    if (self.isDS || (h > w) == self.isUpright || _setupWaited) {
      [self moveButtons];
    } else {
      __weak RetrodexEmuViewController *weak = self;
      dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        RetrodexEmuViewController *me = weak;
        if (!me || me->_exiting) return;
        me->_setupWaited = YES;
        [me relayout];
      });
    }
  }
}

- (NSString *)padKind
{
  switch (_mode) {
    case RetrodexEmuModeGBA: return RetrodexPadGBA;
    case RetrodexEmuModeGBAPortrait: return RetrodexPadGBAPortrait;
    case RetrodexEmuModeDSPortrait: return RetrodexPadDSPortrait;
    case RetrodexEmuModeDSLandscape: return RetrodexPadDSLandscape;
  }
}

// The buttons are where relayout put them: moves those the player moved.
- (void)putButtonsIn:(CGRect)area unit:(CGFloat)unit controller:(BOOL)controller
{
  _home = retrodex::PadLayout(area.size.width, area.size.height, unit);
  NSArray<UIView *> *views = _controls.subviews;
  for (UIView *v in views) {
    RetrodexEmuButton *b = [v isKindOfClass:RetrodexEmuButton.class] ? (RetrodexEmuButton *)v : nil;
    CGRect r = CGRectOffset(v.frame, -area.origin.x, -area.origin.y);
    _home.add(!b ? "+" : b.padId ? b.padId.UTF8String : b == _speedButton ? "SPEED" : b.retroId < 0 ? "SWAP" : b.label.UTF8String, r.origin.x, r.origin.y, r.size.width, r.size.height, b.round);
  }
  // With a controller the menu button is elsewhere, and the buttons are not there.
  if (!controller) {
    CGRect m = CGRectOffset(_menuButton.frame, -area.origin.x, -area.origin.y);
    _home.setMenu(m.origin.x, m.origin.y, m.size.width, m.size.height);
  }
  std::string saved = RetrodexPadSaved([self padKind]);
  if (!saved.empty()) {
    retrodex::PadLayout now = _home;
    now.load(saved);
    for (NSUInteger i = 0; i < views.count; i++) {
      const retrodex::PadKey &k = now.keys[i];
      views[i].frame = CGRectMake(area.origin.x + k.x - k.w / 2, area.origin.y + k.y - k.h / 2, k.w, k.h);
    }
    // Where the player had moved another button before there was this one: the
    // menu has the speed too, and "Button layout" shows both to part them.
    // The same for the two of the quick state, newer still.
    for (const std::string &pair : now.clashes()) {
      const std::string in = "|" + pair + "|";
      if (in.find("|SPEED|") != std::string::npos) _speedButton.hidden = YES;
      for (UIView *v in views) {
        RetrodexEmuButton *b = [v isKindOfClass:RetrodexEmuButton.class] ? (RetrodexEmuButton *)v : nil;
        if (b.padId && in.find("|" + std::string(b.padId.UTF8String) + "|") != std::string::npos) b.hidden = YES;
      }
    }
  }
  if (_editor) {
    _controls.hidden = YES;
    [self showEditor];
  }
}

- (void)showEditor
{
  [_editor showKind:[self padKind] layout:_home area:_area screens:self.placesScreens ? &_dsHome : nullptr];
}

// The two screens of a DS game, each in its place; upright, the room for the
// picture of another game.
- (void)placeScreens
{
  if (!self.isDS) {
    const retrodex::DsRect &r = _ds.get(retrodex::DsScreens::kUpper);
    _gameRect = CGRectMake(_area.origin.x + r.x, _area.origin.y + r.y, r.w, r.h());
    _shownW = 0;
    [self placeImage];
    return;
  }
  // On whole pixels: sharper, and no line between two screens that touch.
  CGFloat scale = UIScreen.mainScreen.scale;
  auto pixel = ^CGFloat(CGFloat v) { return round(v * scale) / scale; };
  auto rect = ^CGRect(const retrodex::DsRect &r) {
    CGFloat x = pixel(self->_area.origin.x + r.x), y = pixel(self->_area.origin.y + r.y);
    return CGRectMake(x, y, pixel(self->_area.origin.x + r.right()) - x, pixel(self->_area.origin.y + r.bottom()) - y);
  };
  [CATransaction begin];
  [CATransaction setDisableActions:YES];
  _screen.frame = rect(_ds.get(retrodex::DsScreens::kUpper));
  _lower.frame = rect(_ds.get(retrodex::DsScreens::kTouch));
  [CATransaction commit];
}

// From the menu: the game stays paused until the page closes.
- (void)moveButtons
{
  if (_editor || _exiting)
    return;
  __weak RetrodexEmuViewController *weak = self;
  _editor = [[RetrodexPadEditor alloc] initWithFrame:self.view.bounds onClose:^{
    RetrodexEmuViewController *me = weak;
    if (!me) return;
    me->_editor = nil;
    if (me->_setup) {
      [me closeSetup];
      return;
    }
    me->_menuButton.enabled = YES;
    [me relayout];
    [me closeMenu];
  }];
  _editor.onScreens = ^(const retrodex::DsScreens &screens) {
    RetrodexEmuViewController *me = weak;
    if (!me) return;
    me->_ds = screens;
    [me placeScreens];
  };
  _controls.hidden = YES;
  _menuButton.enabled = NO;
  [self.view addSubview:_editor];
  [self showEditor];
}

// From the Settings: the page closed, and with it this screen.
- (void)closeSetup
{
  if (_exiting) return;
  _exiting = YES;
  if (_onExit) _onExit();
}

- (void)restoreButtons
{
  __weak RetrodexEmuViewController *weak = self;
  UIAlertController *ask = RetrodexPadRestoreAlert([self padKind], ^{
    [weak relayout];
    [weak closeMenu];
    [weak toast:RetrodexPadText(weak.isDS ? @"screens_all_restored" : weak.isUpright ? @"screen_all_restored" : @"restored")];
  }, ^{ [weak closeMenu]; });
  [self presentViewController:ask animated:YES completion:nil];
}

- (RetrodexEmuButton *)button:(NSString *)label key:(int)retroId frame:(CGRect)frame round:(BOOL)round
{
  RetrodexEmuButton *b = [[RetrodexEmuButton alloc] initWithLabel:label retroId:retroId round:round];
  b.frame = frame;
  [_controls addSubview:b];
  return b;
}

// Save at the left and load at the right, at the outer edges, unless the player turned them off in the menu.
- (void)quickButtons:(CGRect)save load:(CGRect)load
{
  if (!QuickKeys()) return;
  __weak RetrodexEmuViewController *weak = self;
  RetrodexEmuButton *s = [self button:@"↓" key:-1 frame:save round:NO];
  s.padId = @"SAVE";
  s.accessibilityLabel = T(@"quickSave");
  s.action = ^{ [weak saveState:kQuick]; };
  RetrodexEmuButton *l = [self button:@"↺" key:-1 frame:load round:NO];
  l.padId = @"LOAD";
  l.accessibilityLabel = T(@"quickLoad");
  l.action = ^{ [weak loadState:kQuick]; };
}

- (void)speedButton:(CGRect)frame
{
  RetrodexEmuButton *b = [self button:@"1x" key:-1 frame:frame round:NO];
  __weak RetrodexEmuViewController *weak = self;
  b.action = ^{ [weak changeSpeed:retrodex::nextSpeed(gSpeed.load())]; };
  _speedButton = b;
  [self showSpeed];
}

- (void)showSpeed
{
  int speed = gSpeed.load();
  _speedButton.label = [NSString stringWithFormat:@"%dx", speed];
  _speedButton.lit = speed > 1;
}

- (void)changeSpeed:(int)speed
{
  gSpeed.store(speed);
  EmuLog(@"speed %dx", speed);
  [self showSpeed];
}

- (void)pickSpeed
{
  UIAlertController *ask = [UIAlertController alertControllerWithTitle:T(@"speedTitle") message:nil
                                                        preferredStyle:UIAlertControllerStyleAlert];
  __weak RetrodexEmuViewController *weak = self;
  for (int speed = 1; speed <= retrodex::kMaxSpeed; speed++) {
    NSString *name = [NSString stringWithFormat:speed == 1 ? T(@"speedNormal") : @"%dx", speed];
    UIAlertAction *a = [UIAlertAction actionWithTitle:name style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
      [weak changeSpeed:speed];
      [weak closeMenu];
    }];
    [ask addAction:a];
    if (speed == gSpeed.load()) ask.preferredAction = a;
  }
  [ask addAction:[UIAlertAction actionWithTitle:T(@"cancel") style:UIAlertActionStyleCancel handler:^(UIAlertAction *x) {
    [weak closeMenu];
  }]];
  [self presentViewController:ask animated:YES completion:nil];
}

- (void)dpad:(CGRect)frame
{
  RetrodexEmuDPad *d = [RetrodexEmuDPad new];
  d.frame = frame;
  [_controls addSubview:d];
}

// GBA: fits the core's picture in _gameRect, centred.
- (void)placeImage
{
  if (self.isDS)
    return; // placeScreens
  unsigned fw, fh;
  float aspect;
  {
    std::lock_guard<std::mutex> lock(gVideoLock);
    fw = gFrameW;
    fh = gFrameH;
    aspect = gAspect;
  }
  if (!fw || !fh)
    return;
  if (fw == _shownW && fh == _shownH && aspect == _shownAspect)
    return;
  _shownW = fw;
  _shownH = fh;
  _shownAspect = aspect;
  double a = aspect > 0 ? aspect : (double)fw / fh;
  CGRect g = _gameRect;
  CGFloat iw = g.size.width, ih = iw / a;
  if (ih > g.size.height) {
    ih = g.size.height;
    iw = ih * a;
  }
  // Whole pixels look sharper; keep the picture on the pixel grid.
  CGFloat scale = UIScreen.mainScreen.scale;
  iw = floor(iw * scale) / scale;
  ih = floor(ih * scale) / scale;
  CGFloat x = g.origin.x + floor((g.size.width - iw) / 2 * scale) / scale;
  CGFloat y = g.origin.y + floor((g.size.height - ih) / 2 * scale) / scale;
  [CATransaction begin];
  [CATransaction setDisableActions:YES];
  _screen.frame = CGRectMake(x, y, iw, ih);
  [CATransaction commit];
}

- (void)showFrame
{
  NSData *pixels = nil;
  unsigned w = 0, h = 0;
  {
    std::lock_guard<std::mutex> lock(gVideoLock);
    if (!gFrameNew)
      return;
    gFrameNew = false;
    w = gFrameW;
    h = gFrameH;
    pixels = [NSData dataWithBytes:gFrame.data() length:gFrame.size() * 4];
  }
  [self placeImage];
  if (_filter != retrodex::Filter::None) {
    const uint32_t *from = (const uint32_t *)pixels.bytes;
    if (self.isDS) {
      [self show:from width:w height:h / 2 in:_screen through:_filtered[0]];
      [self show:from + (size_t)w * (h / 2) width:w height:h / 2 in:_lower through:_filtered[1]];
    } else {
      [self show:from width:w height:h in:_screen through:_filtered[0]];
    }
    return;
  }
  CGImageRef image = [self imageFrom:pixels width:w height:h];
  [CATransaction begin];
  [CATransaction setDisableActions:YES];
  if (self.isDS) {
    // The core draws one screen above the other. Cut, not contentsRect: that
    // blends in a line of the other screen at the edge.
    CGImageRef upper = CGImageCreateWithImageInRect(image, CGRectMake(0, 0, w, h / 2));
    CGImageRef lower = CGImageCreateWithImageInRect(image, CGRectMake(0, h / 2, w, h / 2));
    _screen.contents = (__bridge id)upper;
    _lower.contents = (__bridge id)lower;
    CGImageRelease(upper);
    CGImageRelease(lower);
  } else {
    _screen.contents = (__bridge id)image;
  }
  [CATransaction commit];
  CGImageRelease(image);
}

/// One screen through the filter. Nothing to do when its picture did not change.
- (void)show:(const uint32_t *)from width:(unsigned)w height:(unsigned)h in:(CALayer *)layer through:(FilteredScreen &)screen
{
  if (!w || !h) return;
  // Beyond 4 the grid and the lines get no better, and a big iPad would work for nothing.
  const int wide = (int)ceil(layer.bounds.size.width * UIScreen.mainScreen.scale);
  const int k = retrodex::filterScale(_filter, w, wide, 4);
  if (!screen.picture.take(_filter, from, w, h, w, 1, k)) return;
  const int ow = screen.picture.width(), oh = screen.picture.height();
  screen.out.resize((size_t)ow * oh);
  const int y0 = screen.picture.from(), rows = screen.picture.to() - y0, strip = 24;
  const retrodex::FilteredPicture *picture = &screen.picture;
  uint32_t *out = screen.out.data();
  dispatch_apply((rows + strip - 1) / strip, dispatch_get_global_queue(QOS_CLASS_USER_INTERACTIVE, 0), ^(size_t i) {
    const int y = y0 + (int)i * strip;
    picture->draw(out, y, std::min(y + strip, y0 + rows));
  });
  CGImageRef image = [self imageFrom:[NSData dataWithBytes:out length:screen.out.size() * 4] width:ow height:oh];
  [CATransaction begin];
  [CATransaction setDisableActions:YES];
  layer.contents = (__bridge id)image;
  [CATransaction commit];
  CGImageRelease(image);
}

- (void)takeFilter
{
  _filter = ChosenFilter();
  // The filtered picture is close to the size of the screen, and is brought to it softly.
  NSString *how = _filter == retrodex::Filter::None ? kCAFilterNearest : kCAFilterLinear;
  _screen.magnificationFilter = how;
  _lower.magnificationFilter = how;
  _filtered[0] = FilteredScreen();
  _filtered[1] = FilteredScreen();
  EmuLog(@"filter %s", retrodex::filterName(_filter));
}

/// Takes the player's choice, and draws the last picture again: the game is stopped behind its menu.
- (void)useFilter
{
  [self takeFilter];
  {
    std::lock_guard<std::mutex> lock(gVideoLock);
    if (!gFrame.empty()) gFrameNew = true;
  }
  [self showFrame];
}

- (CGImageRef)imageFrom:(NSData *)pixels width:(unsigned)w height:(unsigned)h CF_RETURNS_RETAINED
{
  CGDataProviderRef provider = CGDataProviderCreateWithCFData((__bridge CFDataRef)pixels);
  CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
  CGImageRef image = CGImageCreate(w, h, 8, 32, w * 4, space,
                                   kCGBitmapByteOrder32Little | (CGBitmapInfo)kCGImageAlphaNoneSkipFirst,
                                   provider, NULL, false, kCGRenderingIntentDefault);
  CGColorSpaceRelease(space);
  CGDataProviderRelease(provider);
  return image;
}

#pragma mark DS touch screen

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event
{
  if (!self.isDS || _pointerTouch)
    return;
  // Only a finger that comes down on the touch screen.
  int x, y;
  for (UITouch *t in touches)
    if ([self pointer:[t locationInView:self.view] x:&x y:&y]) _pointerTouch = t;
  if (_pointerTouch)
    [self trackPointer];
}

- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event
{
  if (_pointerTouch && [touches containsObject:_pointerTouch])
    [self trackPointer];
}

- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event
{
  if (_pointerTouch && [touches containsObject:_pointerTouch]) {
    _pointerTouch = nil;
    gPointerDown.store(false);
  }
}

- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event
{
  [self touchesEnded:touches withEvent:event];
}

// libretro pointer: -0x7fff..0x7fff across the core's picture, whose lower
// half is the touch screen, wherever that is drawn here.
- (BOOL)pointer:(CGPoint)p x:(int *)x y:(int *)y
{
  const retrodex::DsRect &r = _ds.get(retrodex::DsScreens::kTouch);
  if (r.w <= 0)
    return NO;
  double across = (p.x - _area.origin.x - r.x) / r.w, down = (p.y - _area.origin.y - r.y) / r.h();
  if (across < 0 || across > 1 || down < 0 || down > 1)
    return NO;
  *x = (int)lround((across * 2 - 1) * 0x7fff);
  *y = (int)lround(MAX(down, 0.002) * 0x7fff); // 0 is the edge with the upper screen
  return YES;
}

- (void)trackPointer
{
  // A finger that slides out of the touch screen stays at its edge.
  const retrodex::DsRect &r = _ds.get(retrodex::DsScreens::kTouch);
  CGPoint p = [_pointerTouch locationInView:self.view];
  p.x = MIN(MAX(p.x, _area.origin.x + r.x + 0.1), _area.origin.x + r.right() - 0.1);
  p.y = MIN(MAX(p.y, _area.origin.y + r.y + 0.1), _area.origin.y + r.bottom() - 0.1);
  int x, y;
  if (![self pointer:p x:&x y:&y])
    return;
  gPointerX.store(x);
  gPointerY.store(y);
  gPointerDown.store(true);
}

#pragma mark Controllers

- (void)attachControllers
{
  for (GCController *c in GCController.controllers) {
    GCExtendedGamepad *pad = c.extendedGamepad;
    if (!pad)
      continue;
    pad.valueChangedHandler = ^(GCExtendedGamepad *g, GCControllerElement *element) {
      uint32_t m = 0;
      auto set = [&](BOOL on, unsigned key) { if (on) m |= 1u << key; };
      // Nintendo layout: the right face button is A, the bottom one B.
      set(g.buttonB.isPressed, RETRO_DEVICE_ID_JOYPAD_A);
      set(g.buttonA.isPressed, RETRO_DEVICE_ID_JOYPAD_B);
      set(g.buttonY.isPressed, RETRO_DEVICE_ID_JOYPAD_X);
      set(g.buttonX.isPressed, RETRO_DEVICE_ID_JOYPAD_Y);
      set(g.leftShoulder.isPressed || g.leftTrigger.isPressed, RETRO_DEVICE_ID_JOYPAD_L);
      set(g.rightShoulder.isPressed || g.rightTrigger.isPressed, RETRO_DEVICE_ID_JOYPAD_R);
      set(g.buttonMenu.isPressed, RETRO_DEVICE_ID_JOYPAD_START);
      set(g.buttonOptions.isPressed, RETRO_DEVICE_ID_JOYPAD_SELECT);
      float sx = g.leftThumbstick.xAxis.value, sy = g.leftThumbstick.yAxis.value;
      set(g.dpad.up.isPressed || sy > 0.5, RETRO_DEVICE_ID_JOYPAD_UP);
      set(g.dpad.down.isPressed || sy < -0.5, RETRO_DEVICE_ID_JOYPAD_DOWN);
      set(g.dpad.left.isPressed || sx < -0.5, RETRO_DEVICE_ID_JOYPAD_LEFT);
      set(g.dpad.right.isPressed || sx > 0.5, RETRO_DEVICE_ID_JOYPAD_RIGHT);
      gPadButtons.store(m);
    };
  }
  if (!RetrodexEmuControllerConnected())
    gPadButtons.store(0);
  if (self.isViewLoaded)
    [self relayout];
}

#pragma mark Menu

- (void)releaseButtons
{
  gTouchButtons.store(0);
  gPointerDown.store(false);
  _pointerTouch = nil;
  for (UIView *v in _controls.subviews) {
    if ([v isKindOfClass:RetrodexEmuButton.class]) ((RetrodexEmuButton *)v).pressed = NO;
    if ([v isKindOfClass:RetrodexEmuDPad.class]) ((RetrodexEmuDPad *)v).held = 0;
  }
}

- (void)setGamePaused:(BOOL)paused
{
  gPaused.store(paused);
  if (paused) [_audio pause];
  else [_audio resume];
}

- (void)openMenu
{
  if (_menuOpen || _exiting)
    return;
  _menuOpen = YES;
  [self releaseButtons];
  [self setGamePaused:YES];
  [self showMainMenu];
}

- (void)closeMenu
{
  _menuOpen = NO;
  if (UIApplication.sharedApplication.applicationState == UIApplicationStateActive)
    [self setGamePaused:NO];
}

- (void)showMainMenu
{
  UIAlertController *menu = [UIAlertController alertControllerWithTitle:_gameTitle message:nil
                                                         preferredStyle:UIAlertControllerStyleAlert];
  __weak RetrodexEmuViewController *weak = self;
  [menu addAction:[UIAlertAction actionWithTitle:T(@"continue") style:UIAlertActionStyleCancel handler:^(UIAlertAction *a) {
    [weak closeMenu];
  }]];
  [menu addAction:[UIAlertAction actionWithTitle:T(@"save") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
    [weak showSlots:YES];
  }]];
  [menu addAction:[UIAlertAction actionWithTitle:T(@"load") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
    [weak showSlots:NO];
  }]];
  if (_canUndoLoad && [NSFileManager.defaultManager fileExistsAtPath:BeforeLoadPath(_saveDir)]) {
    [menu addAction:[UIAlertAction actionWithTitle:T(@"undoLoad") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
      [weak undoLoad];
    }]];
  }
  [menu addAction:[UIAlertAction actionWithTitle:[NSString stringWithFormat:T(@"speed"), gSpeed.load()] style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
    [weak pickSpeed];
  }]];
  [menu addAction:[UIAlertAction actionWithTitle:CheatsTitle(ReadCheats()) style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
    [weak showCheats];
  }]];
  [menu addAction:[UIAlertAction actionWithTitle:FilterTitle() style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
    [weak showFilters];
  }]];
  if (_subtitles) {
    [menu addAction:[UIAlertAction actionWithTitle:RetrodexSubtitles.menuTitle style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
      [weak showSubtitles];
    }]];
  }
  if ([self currentMode] == RetrodexEmuModeDSLandscape) {
    [menu addAction:[UIAlertAction actionWithTitle:T(@"swap") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
      [weak swapScreens];
      [weak closeMenu];
    }]];
  }
  [menu addAction:[UIAlertAction actionWithTitle:RetrodexPadText(self.placesScreens ? @"screens_title" : @"title") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
    [weak moveButtons];
  }]];
  if (!RetrodexPadSaved([self padKind]).empty() || (self.placesScreens && !RetrodexPadSaved(RetrodexPadScreens([self padKind])).empty())) {
    [menu addAction:[UIAlertAction actionWithTitle:RetrodexPadText(self.placesScreens ? @"screens_restore_menu" : @"restore_menu") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
      [weak restoreButtons];
    }]];
  }
  [menu addAction:[UIAlertAction actionWithTitle:T(QuickKeys() ? @"quickOn" : @"quickOff") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
    [NSUserDefaults.standardUserDefaults setBool:QuickKeys() forKey:kQuickKeysOff];
    [weak relayout];
    [weak closeMenu];
  }]];
  [menu addAction:[UIAlertAction actionWithTitle:T(@"restart") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
    [weak confirmRestart];
  }]];
  [menu addAction:[UIAlertAction actionWithTitle:T(@"report") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
    [weak reportProblem];
  }]];
  [menu addAction:[UIAlertAction actionWithTitle:T(@"library") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
    [weak exitGame];
  }]];
  [self presentViewController:menu animated:YES completion:nil];
}

/// The list of the filters, over the game: made again to mark the one picked.
- (void)showFilters
{
  [_filterPage removeFromSuperview];
  __weak RetrodexEmuViewController *weak = self;
  _filterPage = [RetrodexEmulator filterPageOver:self.view
      picked:^{
        [weak useFilter];
        [weak showFilters];
      }
      closed:^{ [weak closeFilters]; }];
}

- (void)pickFilter:(NSString *)name
{
  RetrodexEmulator.filter = name;
  [self useFilter];
  if (_filterPage) [self showFilters]; // with the new one marked
}

- (void)closeFilters
{
  [_filterPage removeFromSuperview];
  _filterPage = nil;
  [self closeMenu];
}

/// The player's cheats, to turn on and off: they are written in the Library. It stays open until "Back to the game".
- (void)showCheats
{
  const retrodex::Cheats cheats = ReadCheats();
  UIAlertController *list = [UIAlertController alertControllerWithTitle:CheatsTitle(cheats)
                                                                message:T(cheats.list.empty() ? @"cheatsNone" : @"cheatsNote")
                                                         preferredStyle:UIAlertControllerStyleAlert];
  __weak RetrodexEmuViewController *weak = self;
  for (size_t i = 0; i < cheats.list.size(); i++) {
    const BOOL on = cheats.list[i].on, ask = !on && !cheats.accepted;
    NSString *name = [NSString stringWithFormat:@"%@ %@", on ? @"✓" : @"○", @(cheats.list[i].name.c_str()) ?: @""];
    [list addAction:[UIAlertAction actionWithTitle:name style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
      if (ask) [weak warnCheats:i];
      else [weak turnCheat:i copyFirst:NO];
    }]];
  }
  [list addAction:[UIAlertAction actionWithTitle:T(@"cheatsBack") style:UIAlertActionStyleCancel handler:^(UIAlertAction *a) {
    [weak closeMenu];
  }]];
  [self presentViewController:list animated:YES completion:nil];
}

/// Once for each game: what a cheat can do, and a copy of the save as it is.
- (void)warnCheats:(size_t)index
{
  UIAlertController *ask = [UIAlertController alertControllerWithTitle:T(@"cheatsWarnTitle") message:T(@"cheatsWarn")
                                                        preferredStyle:UIAlertControllerStyleAlert];
  __weak RetrodexEmuViewController *weak = self;
  [ask addAction:[UIAlertAction actionWithTitle:T(@"cancel") style:UIAlertActionStyleCancel handler:^(UIAlertAction *a) {
    [weak showCheats];
  }]];
  [ask addAction:[UIAlertAction actionWithTitle:T(@"cheatsWarnGo") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
    [weak turnCheat:index copyFirst:YES];
  }]];
  [self presentViewController:ask animated:YES completion:nil];
}

/// In the file first, then in the game; the list comes back with the change.
- (void)turnCheat:(size_t)index copyFirst:(BOOL)copyFirst
{
  dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
    __block BOOL ok = NO;
    RunOnCore(^{
      retrodex::Cheats cheats = ReadCheats();
      if (index >= cheats.list.size()) return;
      if (copyFirst) {
        if (!CartridgeWriting()) SaveSramOnCore();
        if (!KeepCartridgeCopy(@(gSaveDir.c_str()))) return;
        cheats.accepted = true;
      }
      cheats.list[index].on = !cheats.list[index].on;
      NSData *text = [@(cheats.text().c_str()) dataUsingEncoding:NSUTF8StringEncoding];
      if (![text writeToFile:gCheatsFile options:NSDataWritingAtomic error:nil]) return;
      ApplyCheatsOnCore(cheats);
      ok = YES;
    });
    dispatch_async(dispatch_get_main_queue(), ^{
      if (ok) return [self showCheats];
      [self toast:T(@"cheatsError") seconds:4];
      [self closeMenu];
    });
  });
}

// "Report a problem", as in the RPG menu: the module saves it as a report of
// the player (RetrodexInGameMenu), sent from the Library. What helps for a
// GBA/DS game, never the ROM or the saves.
- (void)reportProblem
{
  CGRect b = self.view.bounds;
  NSDictionary *extra = @{
    @"console": _system ?: @"",
    @"core": [self isDS] ? @"melonDS DS" : @"mGBA",
    @"title": _gameTitle ?: @"",
    @"rom_name": gRomName ?: @"",
    @"rom_size": @(gRomBytes),
    @"layout": _mode == RetrodexEmuModeGBA ? @"GBA" : _mode == RetrodexEmuModeGBAPortrait ? @"GBA_PORTRAIT"
               : _mode == RetrodexEmuModeDSPortrait ? @"DS_PORTRAIT" : @"DS_LANDSCAPE",
    @"screens": self.placesScreens ? @(_ds.save().c_str()) : @"",
    @"speed": @(gSpeed.load()),
    @"filter": @(retrodex::filterName(_filter)),
    @"cheats_on": @(ReadCheats().on()),
    @"orientation": b.size.width > b.size.height ? @"landscape" : @"portrait",
    @"screen": [NSString stringWithFormat:@"%.0fx%.0f", b.size.width, b.size.height],
    @"fps": @(gFps),
  };
  NSString *log;
  @synchronized(gEmuLogLock) { log = gEmuLogLines; }
  [NSNotificationCenter.defaultCenter postNotificationName:@"RetrodexInGameMenu" object:self
                                                  userInfo:@{ @"action": @"report", @"extra": extra, @"log": log ?: @"" }];
  [self closeMenu];
  [self toast:T(@"reported") seconds:4];
}

- (void)showSlots:(BOOL)saving
{
  if (!saving) {
    BOOL any = NO;
    for (int i = kQuick - kQuicks + 1; i <= kSlots; i++) any |= [NSFileManager.defaultManager fileExistsAtPath:StatePath(_saveDir, i)];
    if (!any) {
      [self toast:T(@"none")];
      [self closeMenu];
      return;
    }
  }
  RetrodexEmuSlotsController *slots = [RetrodexEmuSlotsController new];
  slots.saving = saving;
  slots.saveDir = _saveDir;
  slots.modalPresentationStyle = UIModalPresentationOverFullScreen;
  slots.modalTransitionStyle = UIModalTransitionStyleCrossDissolve;
  __weak RetrodexEmuViewController *weak = self;
  slots.picked = ^(int slot) {
    RetrodexEmuViewController *me = weak;
    if (!me) return;
    if (slot == kNoSlot) {
      [me showMainMenu];
    } else if (!saving) {
      [me loadState:slot];
    } else if ([NSFileManager.defaultManager fileExistsAtPath:StatePath(me->_saveDir, slot)]) {
      [me confirmReplace:slot];
    } else {
      [me saveState:slot];
    }
  };
  [self presentViewController:slots animated:YES completion:nil];
}

- (void)confirmReplace:(int)slot
{
  UIAlertController *ask = [UIAlertController alertControllerWithTitle:[NSString stringWithFormat:T(@"replaceTitle"), slot]
                                                               message:T(@"replaceBody")
                                                        preferredStyle:UIAlertControllerStyleAlert];
  __weak RetrodexEmuViewController *weak = self;
  [ask addAction:[UIAlertAction actionWithTitle:T(@"cancel") style:UIAlertActionStyleCancel handler:^(UIAlertAction *a) {
    [weak showSlots:YES];
  }]];
  [ask addAction:[UIAlertAction actionWithTitle:T(@"replace") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
    [weak saveState:slot];
  }]];
  [self presentViewController:ask animated:YES completion:nil];
}

// Kept, like any other place the player gives them.
- (void)swapScreens
{
  _ds.flip();
  RetrodexPadSave(RetrodexPadScreens([self padKind]), _ds.save());
  [self placeScreens];
}

- (NSData *)thumbnailPNG
{
  NSData *pixels;
  unsigned w, h;
  {
    std::lock_guard<std::mutex> lock(gVideoLock);
    w = gFrameW;
    h = gFrameH;
    if (!w || !h) return nil;
    pixels = [NSData dataWithBytes:gFrame.data() length:gFrame.size() * 4];
  }
  CGImageRef image = [self imageFrom:pixels width:w height:h];
  CGFloat k = MIN(1.0, kThumbMax / MAX(w, h));
  CGSize size = CGSizeMake(MAX(1, round(w * k)), MAX(1, round(h * k)));
  UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
  format.scale = 1;
  UIGraphicsImageRenderer *r = [[UIGraphicsImageRenderer alloc] initWithSize:size format:format];
  NSData *png = [r PNGDataWithActions:^(UIGraphicsImageRendererContext *ctx) {
    CGContextSetInterpolationQuality(ctx.CGContext, kCGInterpolationHigh);
    [[UIImage imageWithCGImage:image] drawInRect:CGRectMake(0, 0, size.width, size.height)];
  }];
  CGImageRelease(image);
  return png;
}

- (void)saveState:(int)slot
{
  if (_stateBusy || _exiting) return;
  _stateBusy = YES;
  NSString *dir = _saveDir;
  NSData *png = [self thumbnailPNG];
  dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
    __block NSData *state = nil;
    RunOnCore(^{
      size_t size = gCore.serialize_size();
      NSMutableData *d = [NSMutableData dataWithLength:size];
      if (size && gCore.serialize(d.mutableBytes, size)) state = d;
    });
    NSFileManager *fm = NSFileManager.defaultManager;
    // The last quick states stay behind the new one: a touch at the wrong moment does not lose the good one.
    if (state && slot == kQuick) {
      for (int older = kQuick - kQuicks + 1; older < kQuick; older++) {
        if (![fm fileExistsAtPath:StatePath(dir, older + 1)]) continue;
        [fm removeItemAtPath:StatePath(dir, older) error:nil];
        [fm moveItemAtPath:StatePath(dir, older + 1) toPath:StatePath(dir, older) error:nil];
        [fm removeItemAtPath:ThumbPath(dir, older) error:nil];
        [fm moveItemAtPath:ThumbPath(dir, older + 1) toPath:ThumbPath(dir, older) error:nil];
      }
    }
    BOOL ok = state != nil && [state writeToFile:StatePath(dir, slot) options:NSDataWritingAtomic error:nil];
    if (ok) {
      if (png) [png writeToFile:ThumbPath(dir, slot) options:NSDataWritingAtomic error:nil];
      else [fm removeItemAtPath:ThumbPath(dir, slot) error:nil];
    }
    EmuLog(@"save state %d: %@ (%lu bytes)", slot, ok ? @"ok" : @"failed", (unsigned long)state.length);
    dispatch_async(dispatch_get_main_queue(), ^{
      self->_stateBusy = NO;
      [self toast:!ok ? T(@"error") : slot == kQuick ? T(@"quickSaved") : [NSString stringWithFormat:T(@"saved"), slot]];
      [self closeMenu];
    });
  });
}

- (void)loadState:(int)slot
{
  [self loadFrom:StatePath(_saveDir, slot) done:slot <= kQuick ? T(@"quickLoaded") : [NSString stringWithFormat:T(@"loaded"), slot]
            none:T(slot == kQuick ? @"quickNone" : @"none") undo:NO];
}

// Back to the moment before the last state was loaded.
- (void)undoLoad
{
  [self loadFrom:BeforeLoadPath(_saveDir) done:T(@"loadUndone") none:T(@"none") undo:YES];
}

- (void)loadFrom:(NSString *)path done:(NSString *)done none:(NSString *)none undo:(BOOL)undo
{
  if (_stateBusy || _exiting) return;
  NSData *state = [NSData dataWithContentsOfFile:path];
  if (!state) {
    [self toast:none];
    [self closeMenu];
    return;
  }
  _stateBusy = YES;
  NSString *before = BeforeLoadPath(_saveDir);
  dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
    __block BOOL ok = NO;
    __block NSData *now = nil;
    RunOnCore(^{
      // An older state brings its own cartridge save with it: the one of now stays as a safety copy.
      if (!CartridgeWriting()) SaveSramOnCore();
      KeepCartridgeCopy(@(gSaveDir.c_str()));
      // And the moment of now stays too, for "Undo the last load".
      size_t size = undo ? 0 : gCore.serialize_size();
      NSMutableData *d = [NSMutableData dataWithLength:size];
      if (size && gCore.serialize(d.mutableBytes, size)) now = d;
      ok = gCore.unserialize(state.bytes, state.length);
    });
    // Without room the state is loaded all the same, without the way back.
    BOOL kept = ok && now && [now writeToFile:before options:NSDataWritingAtomic error:nil];
    EmuLog(@"load state %@: %@", path.lastPathComponent, ok ? @"ok" : @"failed");
    dispatch_async(dispatch_get_main_queue(), ^{
      self->_stateBusy = NO;
      if (ok) self->_canUndoLoad = !undo && kept;
      [self toast:ok ? done : T(@"error")];
      [self closeMenu];
    });
  });
}

- (void)confirmRestart
{
  UIAlertController *ask = [UIAlertController alertControllerWithTitle:T(@"restartTitle") message:T(@"restartBody")
                                                        preferredStyle:UIAlertControllerStyleAlert];
  __weak RetrodexEmuViewController *weak = self;
  [ask addAction:[UIAlertAction actionWithTitle:T(@"cancel") style:UIAlertActionStyleCancel handler:^(UIAlertAction *a) {
    [weak closeMenu];
  }]];
  [ask addAction:[UIAlertAction actionWithTitle:T(@"restart") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
    [NSFileManager.defaultManager removeItemAtPath:ResumePath() error:nil];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
      RunOnCore(^{ if (gCore.reset) gCore.reset(); });
      dispatch_async(dispatch_get_main_queue(), ^{ [weak closeMenu]; });
    });
  }]];
  [self presentViewController:ask animated:YES completion:nil];
}

static void WarnNotSaved(void)
{
  EmuLog(@"cannot write the save");
  dispatch_async(dispatch_get_main_queue(), ^{ [gScreen toast:T(@"notSaved") seconds:8]; });
}

/// Leaving now would lose the last save: the player can make room first (YES: try again). Not on the main thread.
- (BOOL)askAgain
{
  __block BOOL again = NO;
  dispatch_semaphore_t answered = dispatch_semaphore_create(0);
  dispatch_async(dispatch_get_main_queue(), ^{
    UIAlertController *ask = [UIAlertController alertControllerWithTitle:T(@"fullTitle") message:T(@"fullBody")
                                                          preferredStyle:UIAlertControllerStyleAlert];
    [ask addAction:[UIAlertAction actionWithTitle:T(@"fullLeave") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
      dispatch_semaphore_signal(answered);
    }]];
    [ask addAction:[UIAlertAction actionWithTitle:T(@"fullAgain") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
      again = YES;
      dispatch_semaphore_signal(answered);
    }]];
    [self presentViewController:ask animated:YES completion:nil];
  });
  dispatch_semaphore_wait(answered, DISPATCH_TIME_FOREVER);
  return again;
}

- (void)toast:(NSString *)text { [self toast:text seconds:1.8]; }

- (void)toast:(NSString *)text seconds:(NSTimeInterval)seconds
{
  [_toast removeFromSuperview];
  UILabel *l = [UILabel new];
  l.text = text;
  l.numberOfLines = 0;
  l.textColor = UIColor.whiteColor;
  l.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
  l.backgroundColor = [UIColor colorWithWhite:0.1 alpha:0.85];
  l.layer.cornerRadius = 14;
  l.clipsToBounds = YES;
  l.textAlignment = NSTextAlignmentCenter;
  CGRect b = self.view.bounds;
  CGSize size = [l sizeThatFits:CGSizeMake(b.size.width - 64, CGFLOAT_MAX)];
  l.frame = CGRectMake((b.size.width - size.width - 28) / 2, b.size.height - self.view.safeAreaInsets.bottom - 47 - size.height,
                       size.width + 28, size.height + 13);
  [self.view addSubview:l];
  _toast = l;
  [UIView animateWithDuration:0.3 delay:seconds options:0 animations:^{ l.alpha = 0; } completion:^(BOOL f) {
    [l removeFromSuperview];
  }];
}

#pragma mark Lifecycle

- (void)appPaused
{
  if (_exiting) return;
  [self releaseButtons];
  [self setGamePaused:YES];
  // Half way through a save only the resume point is kept: from there the game finishes it.
  dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
    RunOnCore(^{
      if (!CartridgeWriting()) SaveSramOnCore();
      SaveResumeOnCore();
    });
  });
}

- (void)appResumed
{
  if (_exiting || _menuOpen) return;
  [self setGamePaused:NO];
}

- (void)exitGame
{
  if (_exiting) return;
  _exiting = YES;
  [_link invalidate];
  _link = nil;
  [_autosave invalidate];
  _autosave = nil;
  [_subtitles invalidate];
  _subtitles = nil;
  [RetrodexSubtitles stop];
  [self releaseButtons];
  void (^onExit)(void) = _onExit;
  RetrodexEmuAudio *audio = _audio;
  dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
    // The game may be writing its save: it finishes first, without sound.
    gPaused.store(true);
    __block bool writing = false;
    RunOnCore(^{ writing = CartridgeWriting(); });
    if (writing) {
      EmuLog(@"the game is saving: finishing first");
      dispatch_async(dispatch_get_main_queue(), ^{ [self toast:T(@"finishing") seconds:60]; });
      CFTimeInterval limit = CACurrentMediaTime() + 20;
      while (writing && CACurrentMediaTime() < limit)
        RunOnCore(^{ writing = FinishCartridgeStep(); });
    }
    __block bool lost = false;
    do {
      RunOnCore(^{ SaveSramOnCore(); lost = gNotSaved; });
    } while (lost && [self askAgain]);
    RunOnCore(^{ SaveResumeOnCore(); });
    gNotSaved = false;
    gResumeChecked.store(false);
    gPaused.store(false);
    gRunning.store(false);
    for (int i = 0; i < 300 && !gThreadDone.load(); i++) usleep(10000);
    // The core writes its own saves (melonDS DS) when the game is unloaded.
    gCore.unload_game();
    gCore.deinit();
    gCoreInited = false;
    if (gRomMap) {
      munmap(gRomMap, gRomSize);
      gRomMap = nullptr;
    }
    // The frameworks are linked to the app too: they stay loaded.
    dlclose(gCore.handle);
    gCore = Core();
    EmuLog(@"game closed");
    dispatch_async(dispatch_get_main_queue(), ^{
      [audio stop];
      if (onExit) onExit();
    });
  });
}

#if TARGET_OS_SIMULATOR
// Simulator checks (.github/workflows/ios-games.yml):
//   RETRODEX_TEST_EMU_PRESS = seconds during which START and A are pressed in
//     turn every 2 s (gets past the title screens);
//   RETRODEX_TEST_EMU_STATES = seconds after the start: save state 3, load it;
//   RETRODEX_TEST_EMU_SPEED = seconds after the start: the speed button, twice (3x);
//   RETRODEX_TEST_EMU_QUICK = seconds after the start: the quick state buttons' saves, load and undo;
//   RETRODEX_TEST_EMU_MANY = seconds after the start: 150 quick states, one after the
//     other, half of them at 3x; every fifth is loaded back;
//   RETRODEX_TEST_EMU_FILTERS = seconds after the start: the page of the filters
//     over the stopped game, each of them for 4 seconds, then none again;
//   RETRODEX_TEST_EMU_EXIT = seconds after the start: back to the Library;
//   RETRODEX_TEST_PAD = seconds after the start: moves the on-screen buttons;
//   RETRODEX_TEST_UPRIGHT = 1: the other games with the phone upright, as chosen
//     in the Settings (RetrodexEngineModule.swift);
//   RETRODEX_TEST_TURN = 1: a DS game on its side;
//   RETRODEX_TEST_TURNS = 1: a DS game turned again and again, from the start
//     and with "Button and screen layout" open.
//   RETRODEX_TEST_EMU_SCRIPT = a text file played line by line (runScript).
// A line: wait S | hold BUTTON S | keys BUTTONS [S between them] |
// mash S BUTTONS (at random) | load N | speed | shot NAME (the picture goes in
// the saves folder) | exit. Buttons: u d l r a b x y s(tart) e(select).
- (void)runScript:(NSString *)path
{
  NSString *text = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil];
  __weak RetrodexEmuViewController *weak = self;
  dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
    auto pause = [](double s) { usleep((useconds_t)(s * 1e6)); };
    auto hold = [&](unichar c, double s) {
      static const struct { char name; unsigned key; } names[] = {
        { 'u', RETRO_DEVICE_ID_JOYPAD_UP }, { 'd', RETRO_DEVICE_ID_JOYPAD_DOWN }, { 'l', RETRO_DEVICE_ID_JOYPAD_LEFT },
        { 'r', RETRO_DEVICE_ID_JOYPAD_RIGHT }, { 'a', RETRO_DEVICE_ID_JOYPAD_A }, { 'b', RETRO_DEVICE_ID_JOYPAD_B },
        { 's', RETRO_DEVICE_ID_JOYPAD_START }, { 'e', RETRO_DEVICE_ID_JOYPAD_SELECT },
        { 'x', RETRO_DEVICE_ID_JOYPAD_X }, { 'y', RETRO_DEVICE_ID_JOYPAD_Y } };
      for (const auto &n : names) if (n.name == c) gTouchButtons.store(1u << n.key);
      pause(s);
      gTouchButtons.store(0);
    };
    for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
      NSArray<NSString *> *w = [line componentsSeparatedByString:@" "];
      NSString *what = w[0], *arg = w.count > 1 ? w[1] : @"", *more = w.count > 2 ? w[2] : @"";
      if (!what.length) continue;
      if (!weak) break;
      printf("emu test: %s\n", line.UTF8String);
      fflush(stdout);
      if ([what isEqual:@"wait"]) pause(arg.doubleValue);
      else if ([what isEqual:@"hold"]) hold([arg characterAtIndex:0], more.doubleValue);
      else if ([what isEqual:@"keys"]) {
        for (NSUInteger i = 0; i < arg.length; i++) {
          hold([arg characterAtIndex:i], 0.12);
          pause(more.length ? more.doubleValue : 0.5);
        }
      } else if ([what isEqual:@"mash"]) {
        CFTimeInterval end = CACurrentMediaTime() + arg.doubleValue;
        while (weak && CACurrentMediaTime() < end) {
          unichar c = [more characterAtIndex:arc4random_uniform((uint32_t)more.length)];
          hold(c, strchr("udlr", c) ? 0.5 : 0.12);
          pause(0.25);
        }
      } else {
        dispatch_sync(dispatch_get_main_queue(), ^{
          RetrodexEmuViewController *me = weak;
          if ([what isEqual:@"load"]) [me loadState:arg.intValue];
          else if ([what isEqual:@"speed"]) [me changeSpeed:retrodex::nextSpeed(gSpeed.load())];
          else if ([what isEqual:@"exit"]) [me exitGame];
          else if ([what isEqual:@"shot"] && me)
            [[me thumbnailPNG] writeToFile:[me->_saveDir stringByAppendingFormat:@"/test-%@.png", arg] atomically:YES];
        });
        pause(0.5);
      }
    }
    printf("emu test: script done\n");
    fflush(stdout);
  });
}

- (void)testTurn:(BOOL)side
{
  gTestTurn = side ? UIInterfaceOrientationMaskLandscapeRight : UIInterfaceOrientationMaskPortrait;
  if (@available(iOS 16.0, *)) {
    [self setNeedsUpdateOfSupportedInterfaceOrientations];
    [self.view.window.windowScene requestGeometryUpdateWithPreferences:[[UIWindowSceneGeometryPreferencesIOS alloc] initWithInterfaceOrientations:gTestTurn]
                                                          errorHandler:^(NSError *e) { printf("turn test: refused, %s\n", e.localizedDescription.UTF8String); }];
  }
}

// The phone is that way up, the screens are where they were saved, apart and
// inside the phone, and the touch screen answers where it is.
- (void)testCheck:(const char *)what side:(BOOL)side
{
  using retrodex::DsScreens;
  CGRect b = self.view.bounds;
  BOOL turned = (b.size.width > b.size.height) == side;
  DsScreens at = _dsHome;
  at.load(RetrodexPadSaved(RetrodexPadScreens([self padKind])));
  BOOL placed = YES;
  for (int id = 0; id < 2; id++) {
    CGRect f = (id ? _lower : _screen).frame;
    const retrodex::DsRect &r = at.get(id);
    placed = placed && fabs(f.origin.x - _area.origin.x - r.x) < 1 && fabs(f.origin.y - _area.origin.y - r.y) < 1 &&
             fabs(f.size.width - r.w) < 1 && CGRectContainsRect(CGRectInset(b, -1, -1), f);
  }
  CGRect both = CGRectIntersection(_screen.frame, _lower.frame);
  BOOL apart = CGRectIsNull(both) || both.size.width < 2 || both.size.height < 2;
  int x = -1, y = -1, no;
  CGRect t = _lower.frame, u = _screen.frame;
  BOOL touch = [self pointer:CGPointMake(CGRectGetMidX(t), CGRectGetMidY(t)) x:&x y:&y] && abs(x) < 400 && abs(y - 0x4000) < 400 &&
               ![self pointer:CGPointMake(CGRectGetMidX(u), CGRectGetMidY(u)) x:&no y:&no];
  printf("turn test: %s %s turned %d placed %d apart %d touch %d (%s)\n", what, turned && placed && apart && touch ? "ok" : "WRONG",
         turned, placed, apart, touch, at.save().c_str());
  fflush(stdout);
}

- (void)testTurns
{
  __weak RetrodexEmuViewController *weak = self;
  __block int step = 0;
  __block std::string up, side;
  [self testTurn:YES]; // while the game starts
  [NSTimer scheduledTimerWithTimeInterval:3 repeats:YES block:^(NSTimer *timer) {
    RetrodexEmuViewController *me = weak;
    if (!me) { [timer invalidate]; return; }
    auto same = [&](const char *what, const std::string &was) {
      printf("turn test: %s %s (%s)\n", what, me->_editor && [me->_editor testPlaces] == was ? "ok" : "WRONG", was.c_str());
    };
    switch (step++) {
      case 0: [me testCheck:"start" side:YES]; [me testTurn:NO]; break;
      case 1:
        [me testCheck:"upright" side:NO];
        me->_menuOpen = YES;
        [me setGamePaused:YES];
        [me moveButtons];
        up = [me->_editor testScreens];
        [me testTurn:YES]; // with the page open
        break;
      case 2: side = [me->_editor testScreens]; [me testTurn:NO]; break;
      case 3: same("upright kept", up); [me testTurn:YES]; break;
      case 4: same("sideways kept", side); [me->_editor testSave]; break;
      case 5: [me testCheck:"saved sideways" side:YES]; [me testTurn:NO]; break;
      case 6: [me testCheck:"saved upright" side:NO]; [me swapScreens]; break;
      case 7:
        [me testCheck:"swapped" side:NO];
        for (int i = 0; i < 5; i++) // faster than a turn takes
          dispatch_after(dispatch_time(DISPATCH_TIME_NOW, i * 200 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ [weak testTurn:i % 2 == 0]; });
        break;
      case 8: break;
      case 9:
        [me testCheck:"many turns" side:YES];
        printf("turn test: done\n");
        fflush(stdout);
        [timer invalidate];
        break;
    }
  }];
}

// RETRODEX_TEST_PAD_SETUP (RetrodexEngineModule.swift opens the page as the
// Settings do): the page's own test moves and saves, which closes it; then the
// app is back.
static RetrodexPadEditor *PageIn(UIView *view)
{
  if ([view isKindOfClass:RetrodexPadEditor.class]) return (RetrodexPadEditor *)view;
  for (UIView *v in view.subviews)
    if (RetrodexPadEditor *page = PageIn(v)) return page;
  return nil;
}

- (void)startSetupTest
{
  __weak RetrodexEmuViewController *weak = self;
  if (!getenv("RETRODEX_TEST_PAD_SETUP"))
    return;
  NSString *kind = self.isRPG ? @"rpg" : self.isDS ? @"ds" : @"gba";
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 4 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
    RetrodexEmuViewController *me = weak;
    if (!me) return;
    RetrodexPadEditor *page = PageIn(me.view);
    CGSize all = me.view.bounds.size;
    BOOL tall = all.height > all.width;
    BOOL right = me.isDS || tall == me.isUpright;
    printf("pad setup test: %s open %s page %d window %.0fx%.0f picture %d\n", kind.UTF8String, page && right ? "ok" : "WRONG", page != nil,
           all.width, all.height, me.isRPG || me->_screen.contents != nil);
    fflush(stdout);
    [page runTest];
  });
  [NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(NSTimer *timer) {
    if (weak.view.window && !weak.view.window.hidden)
      return;
    [timer invalidate];
    UIWindow *app = [RetrodexEmulator appWindow];
    BOOL back = app && !app.hidden && ![app isKindOfClass:RetrodexEmuWindow.class] && !RetrodexEmulator.isRunning;
    printf("pad setup test: %s closed %s\n", kind.UTF8String, back ? "ok" : "WRONG");
    fflush(stdout);
  }];
}

- (void)startTestScript
{
  NSDictionary *env = NSProcessInfo.processInfo.environment;
  double press = [env[@"RETRODEX_TEST_EMU_PRESS"] doubleValue];
  double states = [env[@"RETRODEX_TEST_EMU_STATES"] doubleValue];
  double exitAfter = [env[@"RETRODEX_TEST_EMU_EXIT"] doubleValue];
  __weak RetrodexEmuViewController *weak = self;
  if (press > 0) {
    __block int n = 0;
    [NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(NSTimer *t) {
      if (!weak || ++n > press) { [t invalidate]; gTouchButtons.store(0); return; }
      unsigned key = (n / 2) % 3 == 0 ? RETRO_DEVICE_ID_JOYPAD_START : RETRO_DEVICE_ID_JOYPAD_A;
      gTouchButtons.store(n % 2 ? (1u << key) : 0);
    }];
  }
  if (env[@"RETRODEX_TEST_TURNS"]) [self testTurns];
  if (NSString *script = env[@"RETRODEX_TEST_EMU_SCRIPT"]) [self runScript:script];
  if (double pad = [env[@"RETRODEX_TEST_PAD"] doubleValue]) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(pad * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
      RetrodexEmuViewController *me = weak;
      if (!me) return;
      if (me.isUpright) { // RETRODEX_TEST_UPRIGHT: the phone stands, the picture is whole and above L and R
        CGRect all = me.view.bounds, f = me->_screen.frame;
        CGFloat buttons = CGRectGetMaxY(me->_area) - retrodex::DsScreens::kButtons * me->_area.size.width / 380;
        BOOL tall = all.size.height > all.size.width;
        BOOL placed = f.size.width > all.size.width * 0.8 && CGRectContainsRect(CGRectInset(me->_gameRect, -1, -1), f) &&
                      CGRectContainsRect(CGRectInset(all, -1, -1), f) && CGRectGetMaxY(f) <= buttons + 1;
        printf("upright test: start %s tall %d placed %d window %.0fx%.0f picture %.0f,%.0f %.0fx%.0f\n", tall && placed ? "ok" : "WRONG", tall, placed,
               all.size.width, all.size.height, f.origin.x, f.origin.y, f.size.width, f.size.height);
      }
      me->_menuOpen = YES;
      [me setGamePaused:YES];
      [me moveButtons];
      [me->_editor runTest];
    });
  }
  if (double fast = [env[@"RETRODEX_TEST_EMU_SPEED"] doubleValue]) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(fast * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
      RetrodexEmuViewController *me = weak;
      if (!me) return;
      for (int i = 0; i < 2; i++) [me changeSpeed:retrodex::nextSpeed(gSpeed.load())];
    });
  }
  if (states > 0) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(states * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
      [weak saveState:3];
      dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ [weak loadState:3]; });
    });
  }
  if (double quick = [env[@"RETRODEX_TEST_EMU_QUICK"] doubleValue]) {
    // Four quick saves keep three, a quick load keeps the moment before it, and the undo is for once.
    __block int step = 0;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(quick * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
      [NSTimer scheduledTimerWithTimeInterval:1.5 repeats:YES block:^(NSTimer *t) {
        RetrodexEmuViewController *me = weak;
        if (!me) { [t invalidate]; return; }
        if (me->_stateBusy) return; // a DS state takes its time on a slow Mac
        NSFileManager *fm = NSFileManager.defaultManager;
        int n = ++step;
        if (n <= 4) { [me saveState:kQuick]; return; }
        if (n == 5) { [me loadState:kQuick]; return; }
        int kept = 0;
        for (int q = 0; q < kQuicks + 1; q++) kept += [fm fileExistsAtPath:StatePath(me->_saveDir, kQuick - q)];
        BOOL before = [fm fileExistsAtPath:BeforeLoadPath(me->_saveDir)];
        if (n == 6) {
          int keys = 0;
          for (UIView *v in me->_controls.subviews)
            if ([v isKindOfClass:RetrodexEmuButton.class] && !v.hidden)
              keys += [@[@"SAVE", @"LOAD"] containsObject:((RetrodexEmuButton *)v).padId ?: @""];
          EmuLog(@"quick test: %s (states %d, before %d, undo %d, keys %d)",
                 kept == kQuicks && before && me->_canUndoLoad && keys == 2 ? "ok" : "WRONG", kept, before, me->_canUndoLoad, keys);
          [me undoLoad];
          return;
        }
        EmuLog(@"quick test: undo %s", !me->_canUndoLoad ? "ok" : "WRONG");
        [t invalidate];
      }];
    });
  }
  if (double many = [env[@"RETRODEX_TEST_EMU_MANY"] doubleValue]) {
    __block int step = 0;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(many * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
      [NSTimer scheduledTimerWithTimeInterval:0.3 repeats:YES block:^(NSTimer *t) {
        RetrodexEmuViewController *me = weak;
        if (!me) { [t invalidate]; return; }
        if (me->_stateBusy) return;
        const int n = ++step;
        if (n == 75) for (int i = 0; i < 2; i++) [me changeSpeed:retrodex::nextSpeed(gSpeed.load())];
        if (n > 150) {
          EmuLog(@"many test: done at %dx", gSpeed.load());
          [t invalidate];
        } else if (n % 5) [me saveState:kQuick];
        else [me loadState:kQuick];
      }];
    });
  }
  if (double filters = [env[@"RETRODEX_TEST_EMU_FILTERS"] doubleValue]) {
    __block int step = 0;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(filters * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
      [NSTimer scheduledTimerWithTimeInterval:4 repeats:YES block:^(NSTimer *t) {
        RetrodexEmuViewController *me = weak;
        if (!me) { [t invalidate]; return; }
        const int now = step++;
        if (now == 0) {
          me->_menuOpen = YES;
          [me setGamePaused:YES];
          [me showFilters];
        } else if (now <= (int)Filters().count) {
          [me pickFilter:Filters()[now % Filters().count]]; // the last one is none
          CGImageRef shown = (__bridge CGImageRef)me->_screen.contents;
          printf("filter test: %s, picture %zux%zu\n", retrodex::filterName(me->_filter), CGImageGetWidth(shown), CGImageGetHeight(shown));
          fflush(stdout);
        } else {
          [t invalidate];
          [me closeFilters];
        }
      }];
    });
  }
  if (double cheats = [env[@"RETRODEX_TEST_EMU_CHEATS"] doubleValue]) {
    // The list, the warning, the first cheat on, back to the game: 4 seconds each, for the pictures.
    __block int step = 0;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(cheats * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
      if (ReadCheats().on()) return; // the second start: it is on already
      [NSTimer scheduledTimerWithTimeInterval:4 repeats:YES block:^(NSTimer *t) {
        RetrodexEmuViewController *me = weak;
        if (!me) { [t invalidate]; return; }
        const int now = step++;
        if (now == 0) {
          me->_menuOpen = YES;
          [me setGamePaused:YES];
          [me showCheats];
          return;
        }
        if (now == 3) [t invalidate];
        [me dismissViewControllerAnimated:NO completion:^{
          if (now == 1) [me warnCheats:0];
          else if (now == 2) [me turnCheat:0 copyFirst:YES];
          else [me closeMenu];
        }];
      }];
    });
  }
  if (exitAfter > 0) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(exitAfter * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
      [weak exitGame];
    });
  }
}
#endif

@end

#pragma mark - Starting a game

@implementation RetrodexEmulator

static BOOL sRunning = NO;
static UIWindow *sWindow;

+ (BOOL)isRunning { return sRunning; }
+ (BOOL)isBusy { return sRunning || !gThreadDone.load(); }

+ (NSArray<NSString *> *)filters { return Filters(); }
+ (NSString *)filter { return @(retrodex::filterName(ChosenFilter())); }
+ (void)setFilter:(NSString *)name
{
  // Only a name there is: anything else is none.
  [NSUserDefaults.standardUserDefaults setObject:@(retrodex::filterName(retrodex::filterNamed(name.UTF8String ?: ""))) forKey:kFilter];
}
+ (NSString *)filterTitle { return FilterTitle(); }

/// The picture filters, each with a few words on what it does. Not an alert:
/// it stands at the side (at the bottom upright), with nothing dark over the
/// game, whose picture changes at once at every touch.
+ (UIView *)filterPageOver:(UIView *)game picked:(void (^)(void))picked closed:(void (^)(void))closed
{
  UIView *page = [[UIView alloc] initWithFrame:game.bounds]; // takes the touches meant for the game
  page.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
  page.accessibilityViewIsModal = YES;
  __weak UIView *weak = page;

  UIScrollView *box = [UIScrollView new];
  box.backgroundColor = [UIColor colorWithRed:0x1B / 255.0 green:0x12 / 255.0 blue:0x44 / 255.0 alpha:0.97];
  box.layer.cornerRadius = 14;
  box.translatesAutoresizingMaskIntoConstraints = NO;
  [page addSubview:box];

  UIStackView *list = [UIStackView new];
  list.axis = UILayoutConstraintAxisVertical;
  list.translatesAutoresizingMaskIntoConstraints = NO;
  [box addSubview:list];

  UILabel *title = [UILabel new];
  title.text = T(@"filter");
  title.font = [UIFont boldSystemFontOfSize:17];
  title.textColor = UIColor.whiteColor;
  title.textAlignment = NSTextAlignmentCenter;
  [title.heightAnchor constraintEqualToConstant:44].active = YES;
  [list addArrangedSubview:title];

  NSString *chosen = @(retrodex::filterName(ChosenFilter()));
  UIColor *mint = [UIColor colorWithRed:0x7C / 255.0 green:1 blue:0xC4 / 255.0 alpha:1];
  for (NSString *name in Filters()) {
    const BOOL on = [name isEqualToString:chosen];
    NSString *key = [@"filter-" stringByAppendingString:name];
    NSString *note = T([key stringByAppendingString:@"Note"]);
    UIButton *row = [UIButton buttonWithType:UIButtonTypeCustom];
    NSMutableAttributedString *text = [[NSMutableAttributedString alloc]
        initWithString:[NSString stringWithFormat:@"%@ %@\n", on ? @"✓" : @"○", T(key)]
            attributes:@{ NSFontAttributeName: [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold],
                          NSForegroundColorAttributeName: on ? mint : UIColor.whiteColor }];
    [text appendAttributedString:[[NSAttributedString alloc]
        initWithString:note
            attributes:@{ NSFontAttributeName: [UIFont systemFontOfSize:13],
                          NSForegroundColorAttributeName: [UIColor colorWithWhite:1 alpha:0.7] }]];
    [row setAttributedTitle:text forState:UIControlStateNormal];
    row.titleLabel.numberOfLines = 0;
    row.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
    row.accessibilityLabel = [NSString stringWithFormat:@"%@, %@", T(key), note];
    if (on) row.accessibilityTraits |= UIAccessibilityTraitSelected;
    [row addAction:[UIAction actionWithHandler:^(UIAction *a) {
      RetrodexEmulator.filter = name;
      picked();
    }] forControlEvents:UIControlEventTouchUpInside];
    [row.heightAnchor constraintEqualToConstant:52].active = YES;
    [list addArrangedSubview:row];
  }

  UIButton *back = [UIButton buttonWithType:UIButtonTypeSystem];
  [back setTitle:T(@"cheatsBack") forState:UIControlStateNormal];
  back.titleLabel.font = [UIFont boldSystemFontOfSize:17];
  back.tintColor = mint;
  [back addAction:[UIAction actionWithHandler:^(UIAction *a) {
    [weak removeFromSuperview];
    closed();
  }] forControlEvents:UIControlEventTouchUpInside];
  [back.heightAnchor constraintEqualToConstant:48].active = YES;
  [list addArrangedSubview:back];

  [game addSubview:page];
  UILayoutGuide *safe = page.safeAreaLayoutGuide;
  const BOOL side = game.bounds.size.width > game.bounds.size.height;
  NSLayoutConstraint *all = [box.heightAnchor constraintEqualToAnchor:list.heightAnchor];
  all.priority = UILayoutPriorityDefaultHigh; // it scrolls on the smallest screens
  [NSLayoutConstraint activateConstraints:@[
    [list.topAnchor constraintEqualToAnchor:box.contentLayoutGuide.topAnchor],
    [list.bottomAnchor constraintEqualToAnchor:box.contentLayoutGuide.bottomAnchor],
    [list.leadingAnchor constraintEqualToAnchor:box.frameLayoutGuide.leadingAnchor constant:18],
    [list.trailingAnchor constraintEqualToAnchor:box.frameLayoutGuide.trailingAnchor constant:-18],
    [box.widthAnchor constraintEqualToConstant:MIN(320, game.bounds.size.width - 24)],
    [box.heightAnchor constraintLessThanOrEqualToAnchor:safe.heightAnchor constant:-16],
    all,
    side ? [box.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-8]
         : [box.centerXAnchor constraintEqualToAnchor:safe.centerXAnchor],
    side ? [box.centerYAnchor constraintEqualToAnchor:safe.centerYAnchor]
         : [box.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-8],
  ]];
  UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, title);
  return page;
}

+ (BOOL)coresInstalled
{
  NSFileManager *fm = NSFileManager.defaultManager;
  return [fm fileExistsAtPath:FrameworkPath(@"mgba_libretro")] && [fm fileExistsAtPath:FrameworkPath(@"melondsds_libretro")];
}

+ (UIWindow *)appWindow
{
  for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
    if (![scene isKindOfClass:UIWindowScene.class]) continue;
    for (UIWindow *w in ((UIWindowScene *)scene).windows)
      if (w.isKeyWindow) return w;
  }
  return nil;
}

static void CoreOptions(NSString *system)
{
  gVars.clear();
  if ([system isEqualToString:@"nds"]) {
    gVars["melonds_touch_mode"] = "touch";
    gVars["melonds_show_cursor"] = "disabled";
    gVars["melonds_number_of_screen_layouts"] = "1";
    // Always so: the app itself puts each screen in its place.
    gVars["melonds_screen_layout1"] = "top-bottom";
    gVars["melonds_hybrid_ratio"] = "3";
    gVars["melonds_hybrid_small_screen"] = "one";
    gVars["melonds_screen_gap"] = "0";
    gVars["melonds_show_current_layout"] = "disabled";
    gVars["melonds_show_bios_warnings"] = "disabled";
    gVars["melonds_show_unsupported_features"] = "disabled";
    // SD card images are for homebrew and DSi software only, and slow to create.
    gVars["melonds_homebrew_sdcard"] = "disabled";
    gVars["melonds_dsi_sdcard"] = "disabled";
    // The console's clock is the phone's: going on from a saved point brought back the time of then.
    gVars["melonds_start_time_mode"] = "sync";
    // No JIT on iOS.
    gVars["melonds_jit_enable"] = "disabled";
    gVars["melonds_render_mode"] = "software";
    gVars["melonds_threaded_renderer"] = "enabled";
  } else {
    // Pressing left and right together breaks some games.
    gVars["mgba_allow_opposing_directions"] = "no";
  }
  gVarsChanged = false;
}

// The game screen, in its own window (its own turning rules), over the app.
+ (void)show:(RetrodexEmuViewController *)vc completion:(void (^)(void))completion
{
  UIWindow *app = [self appWindow];
  __weak UIWindow *weakApp = app;
  __weak RetrodexEmuViewController *weakGame = vc;
  vc.onExit = ^{
    UIWindow *appWindow = weakApp;
    // iPadOS 26 does not turn back a scene that a sideways window still holds: the
    // Library stayed small in the middle, and the next game could open half turned.
    weakGame.leaving = YES;
    if (@available(iOS 16.0, *)) [weakGame setNeedsUpdateOfSupportedInterfaceOrientations];
    appWindow.hidden = NO;
    [appWindow makeKeyAndVisible];
    sWindow.hidden = YES;
    sWindow = nil;
    sRunning = NO;
    if (@available(iOS 16.0, *)) {
      [appWindow.rootViewController setNeedsUpdateOfSupportedInterfaceOrientations];
      UIWindowSceneGeometryPreferencesIOS *prefs =
        [[UIWindowSceneGeometryPreferencesIOS alloc] initWithInterfaceOrientations:UIInterfaceOrientationMaskPortrait];
      [appWindow.windowScene requestGeometryUpdateWithPreferences:prefs errorHandler:^(NSError *e) {
        EmuLog(@"back to portrait failed: %@", e);
      }];
    }
    if (completion) completion();
  };
  UIWindow *window = app.windowScene ? [[RetrodexEmuWindow alloc] initWithWindowScene:app.windowScene]
                                     : [[RetrodexEmuWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
  window.rootViewController = vc;
  window.windowLevel = UIWindowLevelNormal + 1;
  [window makeKeyAndVisible];
  sWindow = window;
  sRunning = YES;
  app.hidden = YES;
  if (@available(iOS 16.0, *)) {
    [vc setNeedsUpdateOfSupportedInterfaceOrientations];
    if (!vc.isDS) {
      // Upright by choice: an iPad that lies on its side is asked to stand.
      BOOL upright = vc.isUpright;
      UIWindowSceneGeometryPreferencesIOS *prefs = [[UIWindowSceneGeometryPreferencesIOS alloc]
        initWithInterfaceOrientations:upright ? UIInterfaceOrientationMaskPortrait : UIInterfaceOrientationMaskLandscape];
      [window.windowScene requestGeometryUpdateWithPreferences:prefs errorHandler:^(NSError *e) {
        EmuLog(@"%s request failed: %@", upright ? "portrait" : "landscape", e);
      }];
    }
  }
}

+ (BOOL)openPadSetup:(NSString *)kind upright:(BOOL)upright completion:(void (^)(void))completion
{
  if (sRunning || !gThreadDone.load() || RetrodexGameLauncher.isRunning)
    return NO;
  RetrodexEmuViewController *vc = [RetrodexEmuViewController new];
  vc.setup = YES;
  vc.setupUpright = upright;
  // An RPG Maker game has its own buttons (RetrodexGamepad.mm): they are the screen.
  vc.system = [kind isEqualToString:@"rpg"] ? @"rpg" : [kind isEqualToString:@"ds"] ? @"nds" : @"gba";
  {
    std::lock_guard<std::mutex> lock(gVideoLock);
    gFrame.clear();
    gFrameW = 240; // the sample of a GBA game
    gFrameH = 160;
    gFrameNew = false;
    gAspect = 0;
  }
  [self show:vc completion:completion];
  return YES;
}

+ (BOOL)launchRom:(NSString *)rom system:(NSString *)system title:(NSString *)title saveDir:(NSString *)saveDir
       completion:(void (^)(void))completion error:(NSString **)error
{
  if (sRunning || !gThreadDone.load()) {
    if (error) *error = @"A game is already running";
    return NO;
  }
  NSString *coreName = CoreName(system);
  if (!LoadCore(coreName, error))
    return NO;

  NSString *systemDir = [[NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES) firstObject]
    stringByAppendingPathComponent:@"retrodex/emu/system"];
  [NSFileManager.defaultManager createDirectoryAtPath:systemDir withIntermediateDirectories:YES attributes:nil error:nil];
  [NSFileManager.defaultManager createDirectoryAtPath:saveDir withIntermediateDirectories:YES attributes:nil error:nil];
  gSystemDir = systemDir.fileSystemRepresentation;
  gSaveDir = saveDir.fileSystemRepresentation;
  gStill = [system isEqualToString:@"nds"] ? 6 : 2;
  CoreOptions(system);
  gPixelFormat = RETRO_PIXEL_FORMAT_0RGB1555;
  gTouchButtons.store(0);
  gPadButtons.store(0);
  gPointerDown.store(false);
  gSpeed.store(1);
  gRingRead.store(0);
  gRingWrite.store(0);
  {
    std::lock_guard<std::mutex> lock(gVideoLock);
    gFrame.clear();
    gFrameW = gFrameH = 0;
    gFrameNew = false;
    gAspect = 0;
  }

  gCore.set_environment(Environment);
  gCore.set_video_refresh(VideoRefresh);
  gCore.set_audio_sample(AudioSample);
  gCore.set_audio_sample_batch(AudioBatch);
  gCore.set_input_poll(InputPoll);
  gCore.set_input_state(InputState);
  gCore.init();
  gCoreInited = true;

  struct retro_system_info info = {};
  gCore.get_system_info(&info);
  struct retro_game_info game = {};
  std::string path = rom.fileSystemRepresentation;
  gRomName = rom.lastPathComponent;
  gCheatsFile = [rom.stringByDeletingLastPathComponent stringByAppendingPathComponent:@"cheats.txt"];
  gRomBytes = (long long)[[NSFileManager.defaultManager attributesOfItemAtPath:rom error:nil] fileSize];
  game.path = path.c_str();
  if (!info.need_fullpath) {
    int fd = open(path.c_str(), O_RDONLY);
    struct stat st;
    if (fd >= 0 && fstat(fd, &st) == 0 && st.st_size > 0) {
      void *m = mmap(nullptr, (size_t)st.st_size, PROT_READ, MAP_PRIVATE, fd, 0);
      if (m != MAP_FAILED) {
        gRomMap = m;
        gRomSize = (size_t)st.st_size;
        game.data = m;
        game.size = gRomSize;
      }
    }
    if (fd >= 0) close(fd);
  }
  EmuLog(@"starting %@ (%@ %s) with %@", rom.lastPathComponent, system, info.library_version ?: "", coreName);
  if (!gCore.load_game(&game)) {
    gCore.deinit();
    gCoreInited = false;
    if (gRomMap) { munmap(gRomMap, gRomSize); gRomMap = nullptr; }
    dlclose(gCore.handle);
    gCore = Core();
    if (error) *error = @"The core could not load the game";
    return NO;
  }
  gCore.set_controller_port_device(0, RETRO_DEVICE_JOYPAD);
  struct retro_system_av_info av = {};
  gCore.get_system_av_info(&av);
  gFps = av.timing.fps > 1 ? av.timing.fps : 60;
  gSampleRate = av.timing.sample_rate > 1000 ? av.timing.sample_rate : 32768;
  ApplyGeometry(av.geometry);
  LoadSramOnCore();
  EmuLog(@"ready: %ux%u %.2f fps, sound %.0f Hz", av.geometry.base_width, av.geometry.base_height, gFps, gSampleRate);

  gTasks = [NSMutableArray new];
  gPaused.store(false);
  gRunning.store(true);
  gThreadDone.store(false);
  gThread = [[NSThread alloc] initWithTarget:RetrodexEmuThread.class selector:@selector(main:) object:nil];
  gThread.name = @"retrodex-emu";
  gThread.qualityOfService = NSQualityOfServiceUserInteractive;
  gThread.stackSize = 8 * 1024 * 1024;
  [gThread start];

  // Of the run before: its way back is not offered any more.
  [NSFileManager.defaultManager removeItemAtPath:BeforeLoadPath(saveDir) error:nil];
  // "Play" comes from the JavaScript thread, and windows and views may only be
  // made on the main one: UIKit stopped half way there, with the game running
  // and nothing on the screen, and no other game could start until the app was
  // closed ("A game is already running"). Not waited for: the main thread may
  // be waiting for the JavaScript one.
  sRunning = YES;
  void (^open)(void) = ^{
    RetrodexEmuViewController *vc = [RetrodexEmuViewController new];
    vc.system = system;
    vc.gameTitle = title;
    vc.saveDir = saveDir;
    vc.rom = rom;
    [self show:vc completion:completion];
  };
  if (NSThread.isMainThread) open();
  else dispatch_async(dispatch_get_main_queue(), open);

  // Goes on from where the player left (after a few frames: some cores
  // load a state only once they have run).
  gResumeChecked.store(false);
  dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{ KeepSaveRoom(); });
  NSData *resume = UsableResume();
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)),
                 dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
    __block BOOL ok = NO;
    if (!gRunning.load()) return; // left already
    if (resume) RunOnCore(^{ if (gRunning.load() && gCore.unserialize) ok = gCore.unserialize(resume.bytes, resume.length); });
    gResumeChecked.store(true);
    if (resume) EmuLog(@"resume: %@", ok ? @"ok" : @"failed");
    // The cheats left on; the game says so, or it would seem broken by itself.
    const retrodex::Cheats cheats = ReadCheats();
    NSMutableArray<NSString *> *said = [NSMutableArray new];
    if (ok) [said addObject:T(@"resumed")];
    if (cheats.on()) {
      RunOnCore(^{ if (gRunning.load()) ApplyCheatsOnCore(cheats); });
      [said addObject:[NSString stringWithFormat:T(@"cheatsOn"), cheats.on()]];
    }
    if (said.count) dispatch_async(dispatch_get_main_queue(), ^{ [gScreen toast:[said componentsJoinedByString:@"\n"] seconds:cheats.on() ? 3 : 1.8]; });
  });
  return YES;
}

@end
