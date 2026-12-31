// The sound outputs of a Mac, for test/audio.mjs. With nothing: 1.000 if a
// program is playing on the default output, 0.000 if not, "none" without one.
//   output on    "headphones" (made of the first virtual card) come, as the default output
//   output off   they go away: the Mac chooses another output by itself
#include <CoreAudio/CoreAudio.h>
#include <CoreFoundation/CoreFoundation.h>
#include <stdio.h>
#include <unistd.h>

static AudioObjectPropertyAddress of(AudioObjectPropertySelector what) {
	AudioObjectPropertyAddress a = {what, kAudioObjectPropertyScopeGlobal, 0};
	return a;
}
static AudioDeviceID byName(CFStringRef uid) {
	AudioObjectPropertyAddress a = of(kAudioHardwarePropertyTranslateUIDToDevice);
	AudioDeviceID d = kAudioObjectUnknown;
	UInt32 size = sizeof d;
	AudioObjectGetPropertyData(kAudioObjectSystemObject, &a, sizeof uid, &uid, &size, &d);
	return d;
}
int main(int many, char **args) {
	CFStringRef uid = CFSTR("retrodex.test.headphones");
	AudioObjectPropertyAddress a = of(kAudioHardwarePropertyDefaultOutputDevice);
	AudioDeviceID d = kAudioObjectUnknown;
	UInt32 size = sizeof d;
	OSStatus r = 0;
	if (many > 1 && args[1][1] == 'n') {
		CFStringRef part = CFSTR("BlackHole2ch_UID");
		CFDictionaryRef sub = CFDictionaryCreate(NULL, (const void *[]){CFSTR(kAudioSubDeviceUIDKey)}, (const void *[]){part}, 1,
			&kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
		CFArrayRef subs = CFArrayCreate(NULL, (const void *[]){sub}, 1, &kCFTypeArrayCallBacks);
		CFDictionaryRef all = CFDictionaryCreate(NULL,
			(const void *[]){CFSTR(kAudioAggregateDeviceUIDKey), CFSTR(kAudioAggregateDeviceNameKey), CFSTR(kAudioAggregateDeviceSubDeviceListKey)},
			(const void *[]){uid, CFSTR("Headphones"), subs}, 3, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
		r = AudioHardwareCreateAggregateDevice(all, &d);
		// It needs a moment before it can be chosen.
		for (int i = 0; !r && i < 30; i++) {
			usleep(100000);
			AudioDeviceID now = 0;
			size = sizeof d;
			AudioObjectSetPropertyData(kAudioObjectSystemObject, &a, 0, NULL, size, &d);
			AudioObjectGetPropertyData(kAudioObjectSystemObject, &a, 0, NULL, &size, &now);
			if (now == d) break;
			if (i == 29) r = -1;
		}
		printf("headphones on: %d\n", (int)r);
		return r != 0;
	}
	if (many > 1) {
		r = AudioHardwareDestroyAggregateDevice(byName(uid));
		printf("headphones off: %d\n", (int)r);
		return r != 0;
	}
	AudioObjectGetPropertyData(kAudioObjectSystemObject, &a, 0, NULL, &size, &d);
	if (d == kAudioObjectUnknown) {
		puts("none");
		return 0;
	}
	sleep(1);
	UInt32 playing = 0;
	a = of(kAudioDevicePropertyDeviceIsRunningSomewhere);
	size = sizeof playing;
	AudioObjectGetPropertyData(d, &a, 0, NULL, &size, &playing);
	printf("%.3f\n", playing ? 1.0 : 0.0);
	return 0;
}
