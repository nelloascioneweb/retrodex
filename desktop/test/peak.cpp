// How loud the default output of Windows is right now: the highest level in one
// second, 0 for silence, "none" when there is no output. For test/audio.mjs.
//   peak off | on   the only output goes away, or comes back, as with the
//                   "Disable" of the sound settings: programs lose it at once.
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
// What the sound settings of Windows use; only the last method matters here.
struct Policy : IUnknown {
	virtual void GetMixFormat() = 0;
	virtual void GetDeviceFormat() = 0;
	virtual void ResetDeviceFormat() = 0;
	virtual void SetDeviceFormat() = 0;
	virtual void GetProcessingPeriod() = 0;
	virtual void SetProcessingPeriod() = 0;
	virtual void GetShareMode() = 0;
	virtual void SetShareMode() = 0;
	virtual void GetPropertyValue() = 0;
	virtual void SetPropertyValue() = 0;
	virtual void SetDefaultEndpoint() = 0;
	virtual HRESULT STDMETHODCALLTYPE SetEndpointVisibility(LPCWSTR id, INT visible) = 0;
};
static const GUID policyClass = {0x870AF99C, 0x171D, 0x4F9E, {0xAF, 0x0D, 0xE6, 0x3D, 0xF4, 0x0C, 0x2B, 0xC9}};
static const GUID policyId = {0xF8679F50, 0x850A, 0x41CF, {0x9C, 0x72, 0x43, 0x0F, 0x29, 0x02, 0x90, 0xC8}};
static int show(IMMDeviceEnumerator *all, bool visible) {
	IMMDeviceCollection *list = nullptr;
	IMMDevice *out = nullptr;
	Policy *policy = nullptr;
	LPWSTR id = nullptr;
	UINT many = 0;
	HRESULT r = all->EnumAudioEndpoints(eRender, DEVICE_STATE_ACTIVE | DEVICE_STATE_DISABLED, &list);
	if (SUCCEEDED(r)) r = list->GetCount(&many);
	if (SUCCEEDED(r) && many != 1) printf("%u outputs instead of one\n", many), r = E_FAIL;
	if (SUCCEEDED(r)) r = list->Item(0, &out);
	if (SUCCEEDED(r)) r = out->GetId(&id);
	if (SUCCEEDED(r)) r = CoCreateInstance(policyClass, nullptr, CLSCTX_ALL, policyId, (void **)&policy);
	if (SUCCEEDED(r)) r = policy->SetEndpointVisibility(id, visible);
	DWORD state = 0;
	if (out) out->GetState(&state);
	printf("output %s: %08lx, state %lu\n", visible ? "on" : "off", (unsigned long)r, (unsigned long)state);
	return FAILED(r);
}
int main(int many, char **args) {
	CoInitializeEx(nullptr, COINIT_MULTITHREADED);
	IMMDeviceEnumerator *all = nullptr;
	if (many > 1)
		return FAILED(CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr, CLSCTX_ALL, __uuidof(IMMDeviceEnumerator), (void **)&all)) ||
		       show(all, args[1][1] == 'n');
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
