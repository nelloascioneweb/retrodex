// The watch over a frozen game (patch 0208), alone: a thread that waits for ever
// is told, and one that is only slow goes on as if nothing had happened.
#include "util/win-frozen.h"

std::atomic<unsigned> retrodexPictures(0);
static CRITICAL_SECTION lock;
static volatile bool stop = false;
static bool slow;

static DWORD WINAPI game(void *) {
  winFrozen::thisIsTheGame();
  while (!stop) {
    ++retrodexPictures;
    Sleep(16);
  }
  if (!slow)
    EnterCriticalSection(&lock);
  for (int i = 0; i < 1200; ++i)
    Sleep(10);
  puts("the slow game went on");
  fflush(stdout);
  return 0;
}

int main(int count, char **) {
  slow = count > 1;
  InitializeCriticalSection(&lock);
  EnterCriticalSection(&lock);
  CreateThread(0, 0, game, 0, 0, 0);
  winFrozen::start();
  Sleep(1500);
  stop = true;
  Sleep(slow ? 22000 : 12000);
  TerminateProcess(GetCurrentProcess(), 0);
}
