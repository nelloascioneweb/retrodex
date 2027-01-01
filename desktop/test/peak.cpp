// How loud the default output of Windows is right now: the highest level in one
// second, 0 for silence, "none" when there is no output. For test/audio.mjs.
//   peak off | on   the first output goes away, or comes back as the default one.
//                   As with the "Disable" of the sound settings: programs lose
//                   it at once.
//   peak second <inf> <hardware id>   a second sound card with the same driver.
#include <initguid.h>
#include <windows.h>
#include <mmdeviceapi.h>
#include <setupapi.h>
#include <newdev.h>
#include <cstdio>
#include <cwchar>
#include <string>
#include <algorithm>
// Not in every version of the headers.
struct Meter : IUnknown {
	virtual HRESULT STDMETHODCALLTYPE GetPeakValue(float *level) = 0;
};
static const GUID meterId = {0xC02216F6, 0x8C67, 0x4B5B, {0x9D, 0x00, 0xD0, 0x08, 0xE7, 0x3E, 0x00, 0x64}};
// What the sound settings of Windows use; only the last two methods matter here.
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
	virtual HRESULT STDMETHODCALLTYPE SetDefaultEndpoint(LPCWSTR id, ERole role) = 0;
	virtual HRESULT STDMETHODCALLTYPE SetEndpointVisibility(LPCWSTR id, INT visible) = 0;
};
static const GUID policyClass = {0x870AF99C, 0x171D, 0x4F9E, {0xAF, 0x0D, 0xE6, 0x3D, 0xF4, 0x0C, 0x2B, 0xC9}};
static const GUID policyId = {0xF8679F50, 0x850A, 0x41CF, {0x9C, 0x72, 0x43, 0x0F, 0x29, 0x02, 0x90, 0xC8}};
static int show(IMMDeviceEnumerator *all, bool visible) {
	IMMDeviceCollection *list = nullptr;
	Policy *policy = nullptr;
	UINT many = 0;
	HRESULT r = all->EnumAudioEndpoints(eRender, DEVICE_STATE_ACTIVE | DEVICE_STATE_DISABLED, &list);
	if (SUCCEEDED(r)) r = list->GetCount(&many);
	if (SUCCEEDED(r)) r = CoCreateInstance(policyClass, nullptr, CLSCTX_ALL, policyId, (void **)&policy);
	std::wstring first; // always the same one: the list has no order
	for (UINT i = 0; SUCCEEDED(r) && i < many; i++) {
		IMMDevice *out = nullptr;
		LPWSTR id = nullptr;
		r = list->Item(i, &out);
		if (SUCCEEDED(r)) r = out->GetId(&id);
		if (SUCCEEDED(r) && (first.empty() || first > id)) first = id;
	}
	if (SUCCEEDED(r)) r = policy->SetEndpointVisibility(first.c_str(), visible);
	for (int role = eConsole; visible && SUCCEEDED(r) && role <= eCommunications; role++) {
		// It may need a moment to be there again.
		for (int i = 0; i < 20 && FAILED(r = policy->SetDefaultEndpoint(first.c_str(), (ERole)role)); i++) Sleep(100);
	}
	printf("output %s: %08lx, %u outputs in all\n", visible ? "on" : "off", (unsigned long)r, many);
	return FAILED(r);
}
static int second(const std::wstring &inf, std::wstring hardware) {
	GUID kind;
	wchar_t name[64];
	HDEVINFO list;
	SP_DEVINFO_DATA card = {sizeof(card)};
	BOOL restart = FALSE;
	hardware.push_back(0); // a list, closed by an empty one
	bool ok = SetupDiGetINFClassW(inf.c_str(), &kind, name, 64, nullptr) &&
	          (list = SetupDiCreateDeviceInfoList(&kind, nullptr)) != INVALID_HANDLE_VALUE &&
	          SetupDiCreateDeviceInfoW(list, name, &kind, nullptr, nullptr, DICD_GENERATE_ID, &card) &&
	          SetupDiSetDeviceRegistryPropertyW(list, &card, SPDRP_HARDWAREID, (const BYTE *)hardware.c_str(), (hardware.size() + 1) * sizeof(wchar_t)) &&
	          SetupDiCallClassInstaller(DIF_REGISTERDEVICE, list, &card) &&
	          UpdateDriverForPlugAndPlayDevicesW(nullptr, hardware.c_str(), inf.c_str(), INSTALLFLAG_FORCE, &restart);
	printf("second card: %s, error %lu, restart %d\n", ok ? "ok" : "FAILED", ok ? 0 : GetLastError(), restart);
	return !ok;
}
int wmain(int many, wchar_t **args) {
	CoInitializeEx(nullptr, COINIT_MULTITHREADED);
	IMMDeviceEnumerator *all = nullptr;
	if (many == 4)
		return second(args[2], args[3]);
	if (many > 1)
		return FAILED(CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr, CLSCTX_ALL, __uuidof(IMMDeviceEnumerator), (void **)&all)) ||
		       show(all, args[1][1] == L'n');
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
	return 0;
}
