# Loaded by keyboard_why.sh in lldb: what the running app thinks of its keyboard.
import lldb, os, subprocess, time

UI = '(id)[(Class)objc_getClass("UIApplication") sharedApplication]'
WIN = '(id)[%s keyWindow]' % UI


def show(frame, name, code, obj=False):
    o = lldb.SBExpressionOptions()
    o.SetLanguage(lldb.eLanguageTypeObjC_plus_plus)
    o.SetTimeoutInMicroSeconds(8000000)
    o.SetTryAllThreads(True)
    v = frame.EvaluateExpression(code, o)
    text = v.GetObjectDescription() if obj and v.GetError().Success() else (v.GetValue() or str(v.GetError()))
    print('why: %s = %s' % (name, str(text).replace('\n', '\nwhy:   ')), flush=True)


def stop(process):
    process.Stop()
    for _ in range(100):
        if process.GetState() == lldb.eStateStopped:
            break
        time.sleep(0.1)
    t = process.GetThreadAtIndex(0)
    process.SetSelectedThread(t)
    return t


def picture(name):
    png, jpg = '/tmp/why.png', '/tmp/why.jpg'
    subprocess.run(['xcrun', 'simctl', 'io', os.environ['DEVICE'], 'screenshot', png], capture_output=True)
    subprocess.run(['sips', '-s', 'format', 'jpeg', '-s', 'formatOptions', '40', '-Z', '420', png, '--out', jpg], capture_output=True)
    print('picture %s: %s' % (name, subprocess.run(['base64', '-i', jpg], capture_output=True, text=True).stdout.replace('\n', '')), flush=True)


def state(frame, game):
    show(frame, 'key window', WIN, True)
    show(frame, 'windows', '(id)[%s windows]' % UI, True)
    show(frame, 'app state', '(long)[%s applicationState]' % UI)
    show(frame, 'first responder', '(id)[%s firstResponder]' % WIN, True)
    show(frame, 'hardware keyboard', '(bool)[(Class)objc_getClass("UIKeyboard") isInHardwareKeyboardMode]')
    show(frame, 'keyboard on screen', '(bool)[(Class)objc_getClass("UIKeyboard") isOnScreen]')
    show(frame, 'keyboard impl', '(id)[(Class)objc_getClass("UIKeyboardImpl") activeInstance]', True)
    if game:
        show(frame, 'SDL text input active', '(int)SDL_IsTextInputActive()')
        show(frame, 'SDL keyboard focus', '(void*)SDL_GetKeyboardFocus()')
        show(frame, 'SDL focus window', '(void*)SDL_GetFocusWindow()')
        show(frame, 'SDL window flags', '(unsigned)SDL_GetWindowFlags((void*)SDL_GetWindowFromID(1))')
        show(frame, 'game view', '(id)[(id)[(id)[%s rootViewController] view] recursiveDescription]' % WIN, True)


def why(debugger, command, result, internal):
    name, game = os.environ['WHY'], os.environ['WHY'] == 'game'
    debugger.SetAsync(True)
    target = debugger.CreateTarget('')
    err = lldb.SBError()
    process = target.AttachToProcessWithID(debugger.GetListener(), int(os.environ['APP_PID']), err)
    print('why: ===== %s attached: %s' % (name, err), flush=True)
    t = stop(process)
    for f in list(t)[:40]:
        print('why:   ', f.GetFunctionName(), flush=True)
    state(t.GetFrameAtIndex(0), game)
    if game:
        points = [target.BreakpointCreateByName(n) for n in (
            'SDL_StartTextInput', 'UIKit_ShowScreenKeyboard', '-[SDL_uikitviewcontroller showKeyboard]',
            '-[UITextField becomeFirstResponder]', '-[UIResponder resignFirstResponder]',
            'SDL_StopTextInput', '-[SDL_uikitviewcontroller keyboardWillShow:]', '-[SDL_uikitviewcontroller keyboardWillHide:]')]
        for p in points:
            p.SetAutoContinue(True)
        process.Continue()
        time.sleep(5)
        t = stop(process)
        for p in points:
            print('why: calls in 5 s:', p, p.GetHitCount(), flush=True)
            p.SetEnabled(False)
    picture(name + '-before')
    # A field of our own, in sight, in the same window: does the keyboard come for that?
    f = t.GetFrameAtIndex(0)
    show(f, 'own field', '@import UIKit; UITextField *$f = [[UITextField alloc] initWithFrame:CGRectMake(20, 60, 200, 40)]; [(UIWindow *)%s addSubview:$f]; $f.backgroundColor = UIColor.yellowColor; (bool)[$f becomeFirstResponder]' % WIN)
    process.Continue()
    time.sleep(6)
    picture(name + '-own')
    t = stop(process)
    state(t.GetFrameAtIndex(0), False)
    process.Detach()


def __lldb_init_module(debugger, internal):
    debugger.HandleCommand('command script add -f keyboard_why.why why')
