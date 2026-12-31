// How loud the default output of Windows is right now: the highest level in one
// second, 0 for silence, "none" when there is no output. For test/audio.mjs.
#include <initguid.h>
#include <windows.h>
#include <mmdeviceapi.h>
#include <cstdio>
#include <algorithm>
// Not in every version of the headers.
struct Meter : IUnknown {
	virtual HRESULT STDMETHODCALLTYPE GetPeakValue(float *level) = 0;
};
static const GUID meterId = {0xC02216F6, 0x8C67, 0x4B5B, {0x9D, 0x00, 0xD0, 0x08, 0xE7, 0x3E, 0x00, 0x64}};
int main() {
	CoInitializeEx(nullptr, COINIT_MULTITHREADED);
	IMMDeviceEnumerator *all = nullptr;
	IMMDevice *out = nullptr;
	Meter *meter = nullptr;
	if (FAILED(CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr, CLSCTX_ALL, __uuidof(IMMDeviceEnumerator), (void **)&all)) ||
	    FAILED(all->GetDefaultAudioEndpoint(eRender, eMultimedia, &out)) ||
	    FAILED(out->Activate(meterId, CLSCTX_ALL, nullptr, (void **)&meter))) {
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
