/*
 * MinGW delay-load hook for Windows Node-API addons.
 *
 * Mirrors node-gyp's win_delay_load_hook.cc (which is guarded by _MSC_VER):
 * when the addon resolves a delay-loaded import from "node.exe", return a
 * handle to libnode.dll (if loaded) or the current host executable (node.exe,
 * electron.exe, or a packaged Electron app executable).
 */

#ifdef __MINGW32__

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif

#include <windows.h>
#include <delayimp.h>
#include <string.h>

static FARPROC WINAPI load_exe_hook(unsigned int event, PDelayLoadInfo info) {
  if (event != dliNotePreLoadLibrary) {
    return NULL;
  }

  if (_stricmp(info->szDll, "node.exe") != 0) {
    return NULL;
  }

  HMODULE m = GetModuleHandleA("libnode.dll");
  if (m == NULL) {
    m = GetModuleHandleA(NULL);
  }
  return reinterpret_cast<FARPROC>(m);
}

extern "C" PfnDliHook __pfnDliNotifyHook2 = load_exe_hook;

#endif
