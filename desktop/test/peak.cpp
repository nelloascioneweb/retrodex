// How loud the default output of Windows is right now: the highest level in one
// second, 0 for silence, "none" when there is no output. For test/audio.mjs.
#include <initguid.h>
#include <windows.h>
#include <mmdeviceapi.h>
#include <endpointvolume.h>
#include <cstdio>
#include <algorithm>
int main() {
	CoInitializeEx(nullptr, COINIT_MULTITHREADED);
	IMMDeviceEnumerator *all = nullptr;
	IMMDevice *out = nullptr;
	IAudioMeterInformation *meter = nullptr;
	if (FAILED(CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr, CLSCTX_ALL, __uuidof(IMMDeviceEnumerator), (void **)&all)) ||
	    FAILED(all->GetDefaultAudioEndpoint(eRender, eMultimedia, &out)) ||
	    FAILED(out->Activate(__uuidof(IAudioMeterInformation), CLSCTX_ALL, nullptr, (void **)&meter))) {
		puts("none");
		return 0;
	}
	float top = 0;
	for (int i = 0; i < 50; i++, Sleep(20)) {
		float level = 0;
		meter->GetPeakValue(&level);
		top = std::max(top, level);
	}
	printf("%.3f\n", top);
}
