#!target windows
mod mac

// windows_actions.x: the system's actions, the volume and the recycle bin
import allocator as ac
import libc
import nacoo.src.str

// All that macOS has but what Windows has nothing like: the access a user gives to apps, Spotlight, and Stage Manager.
pub fn can(string id):bool { return id != 'permissions' && id != 'toggle-stage-manager' }

// The action under way, for the answer to it.
string acting = ''

fn not_done(string why) { post(ACTED, 2, str.cat3(acting, '\t', why)) }

pub fn action(string id, f32 value) {
    str.assign(&acting, id)
    if id == 'lock-screen' { lock_screen() } else if id == 'sleep' { rest() } else if id == 'sleep-displays' { after(500, displays_off) } else if id == 'restart' { leave_system(0x42) } else if id == 'shut-down' { leave_system(0x400008) } else if id == 'log-out' { leave_system(0) } else if id == 'show-screen-saver' { screen_saver() } else if id == 'play-pause' { tap(0xB3) } else if id == 'next-track' { tap(0xB0) } else if id == 'previous-track' { tap(0xB1) } else if id == 'toggle-mute' { mute() } else if id == 'toggle-microphone-mute' { mute_microphone() } else if id == 'volume-up' { louder(true) } else if id == 'volume-down' { louder(false) } else if id == 'set-volume' { set_volume(value) } else if str.starts(id, 'volume-') { set_volume(str.number(str.sub(id, 7, id.len())) as f32 / 100.0) } else if id == 'show-desktop' { show_desktop() } else if id == 'toggle-system-appearance' { look_other() } else if id == 'open-trash' { start('shell:RecycleBinFolder') } else if id == 'empty-trash' { empty_trash() } else if id == 'eject-all-disks' { do_away(eject_all, ejected) } else if id == 'toggle-hidden-files' { show_hidden() } else if id == 'hide-all-apps-except-frontmost' { put_others_away() } else if id == 'unhide-all-hidden-apps' { bring_back() } else if id == 'quit-all-apps' { quit_all() } else if id == 'dismiss-notifications' { do_away(dismiss_all, dismissed) } else if id == 'toggle-bluetooth' { do_away(switch_bluetooth, bluetooth_switched) }
}

// What a thread has to say about an action: how many, or a number of its own, and a text in UTF-8 for what did not go.
type deed_t = struct {
    int got
    u32 error
    [u8; 512] text = []
}

fn do_away(fn(anyptr):void job, fn(anyptr):void done) { work(ac.new(deed_t{}) as anyptr, job, done) }

// Nothing is left to say but why it did not go.
fn deed_done(anyptr p) {
    var d = p as ptr<deed_t>
    if d.error != 0 { not_done(words_for(d.error)) }
    ac.free(d)
}

// --- the session ----------------------------------------------------------------------------------------------------------------

#linkid LockWorkStation
fn lock_work_station():i32

#linkid ExitWindowsEx
fn exit_windows(u32 how, u32 why):i32

#linkid OpenProcessToken
fn open_token(anyptr process, u32 rights, anyptr out):i32

#linkid LookupPrivilegeValueW
fn privilege_named(anyptr system, anyptr name, anyptr out):i32

#linkid AdjustTokenPrivileges
fn set_privileges(anyptr token, i32 none, anyptr to, u32 n, anyptr had, anyptr had_n):i32

fn lock_screen() { if lock_work_station() == 0 { not_done(words_for(last_error())) } }

// Who ends the session needs a right that every user has, but which is off.
fn allow_shutdown() {
    anyptr token = null
    // TOKEN_ADJUST_PRIVILEGES
    if open_token(this_process(), 0x20, &token as anyptr) == 0 { return }
    // TOKEN_PRIVILEGES: one, its number in two halves, SE_PRIVILEGE_ENABLED
    [u32; 4] to = [1, 0, 0, 2]
    privilege_named(null, str.wide('SeShutdownPrivilege'), &to[1] as anyptr)
    set_privileges(token, 0, &to as anyptr, 0, null, null)
    close_handle(token)
}

// EWX_REBOOT with EWX_RESTARTAPPS, EWX_POWEROFF with EWX_HYBRID_SHUTDOWN as the start menu does, EWX_LOGOFF. SHTDN_REASON_FLAG_PLANNED
fn leave_system(u32 how) {
    allow_shutdown()
    if exit_windows(how, 0x80000000) == 0 { not_done(words_for(last_error())) }
}

fn rest() {
    allow_shutdown()
    do_away(sleep_now, deed_done)
}

// It returns when the system wakes.
fn sleep_now(anyptr p) {
    var d = p as ptr<deed_t>
    if call(late('powrprof.dll', 'SetSuspendState'), 0, 0, 0, 0, 0, 0) as i32 == 0 { d.error = last_error() }
}

// WM_SYSCOMMAND: SC_MONITORPOWER, off, once the key that asked for it is up; SC_SCREENSAVE
fn displays_off() { usual_answer(ear, 0x0112, 0xF170, 2) }

fn screen_saver() {
    if user_text('Control Panel\\Desktop', 'SCRNSAVE.EXE').len() > 0 {
        usual_answer(ear, 0x0112, 0xF140, 0)
        return
    }
    // None is chosen, which is usual: one of the system's.
    close_handle(start_process(str.cat(env('SystemRoot'), '\\System32\\Mystify.scr /s')))
}

fn tap(int key) {
    press(key, false)
    press(key, true)
}

// The key with Windows' mark and D
fn show_desktop() {
    press(0x5B, false)
    tap(0x44)
    press(0x5B, true)
}

// --- sound ------------------------------------------------------------------------------------------------------------------------

type set_level_t = fn(i64, f32, i64):i32

// The volume of the device that plays, or that records: IAudioEndpointVolume, null when there is none.
fn sound_of(bool records):anyptr {
    var devices = made_of('BCDE0395-E52F-467C-8E3D-C4579291692E', 'A95664D2-9614-4F35-A746-DE8DB63617E6')
    anyptr device = null
    anyptr out = null
    // GetDefaultAudioEndpoint for eMultimedia, Activate
    if devices != null { com(devices, 4, records ? 1 : 0, 1, &device as anyptr as i64, 0, 0) }
    release(devices)
    var f = guid('5CDF2C82-841E-4546-9722-0CF74078229A')
    if device != null { com(device, 3, &f as anyptr as i64, 23, 0, &out as anyptr as i64, 0) }
    release(device)
    return out
}

fn level_of(anyptr sound):f32 {
    f32 v = 0.0
    com(sound, 9, &v as anyptr as i64, 0, 0, 0, 0)
    return v
}

fn is_mute(anyptr sound):bool {
    i32 off = 0
    com(sound, 15, &off as anyptr as i64, 0, 0, 0, 0)
    return off != 0
}

pub fn volume():(f32, bool) {
    var s = sound_of(false)
    if s == null { return (0.0, false) }
    var out = (level_of(s), is_mute(s))
    release(s)
    return out
}

fn tell_sound(anyptr s) {
    post(ACTED, 3, str.cat3(str.of((level_of(s) * 100.0 + 0.5) as int), '\t', is_mute(s) ? '1' : '0'))
    release(s)
}

fn speaker():anyptr {
    var s = sound_of(false)
    if s == null { not_done('No audio output device is available.') }
    return s
}

fn mute() {
    var s = speaker()
    if s == null { return }
    com(s, 14, is_mute(s) ? 0 : 1, 0, 0, 0, 0)
    tell_sound(s)
}

// What sets the volume makes it heard too.
fn put_level(anyptr s, f32 to) {
    var table = *(s as ptr<anyptr>)
    var far = far_t{at: *((table as int + 7 * 8) as anyptr as ptr<anyptr>)}
    var set_level = (&far as anyptr) as set_level_t
    set_level(s as i64, libc.fminf(libc.fmaxf(to, 0.0), 1.0), 0)
    if to > 0.0 { com(s, 14, 0, 0, 0, 0, 0) }
    tell_sound(s)
}

fn set_volume(f32 to) {
    var s = speaker()
    if s != null { put_level(s, to) }
}

// A sixteenth, onto the steps of these.
fn louder(bool more) {
    var s = speaker()
    if s == null { return }
    var v = level_of(s) * 16.0
    var near = libc.roundf(v)
    if libc.fabsf(v - near) < 0.05 { v = near }
    put_level(s, (more ? libc.floorf(v) + 1.0 : libc.ceilf(v) - 1.0) / 16.0)
}

fn mute_microphone() {
    var s = sound_of(true)
    if s == null {
        not_done('No audio input device is available.')
        return
    }
    com(s, 14, is_mute(s) ? 0 : 1, 0, 0, 0, 0)
    post(ACTED, 4, is_mute(s) ? '1' : '0')
    release(s)
}

// --- how the system looks -------------------------------------------------------------------------------------------------------

const THEME = 'Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize'

fn look_other() {
    var light = user_number(THEME, 'AppsUseLightTheme') != 0
    set_user_number(THEME, 'AppsUseLightTheme', light ? 0 : 1)
    set_user_number(THEME, 'SystemUsesLightTheme', light ? 0 : 1)
    do_away(tell_theme, theme_told)
}

// WM_SETTINGCHANGE to all windows, as the system's settings do it.
fn tell_theme(anyptr p) {
    [u16; 20] name = []
    str.to_wide(65001, 0, 'ImmersiveColorSet'.ref(), 17, &name as anyptr, 20)
    send_message(0xFFFF as anyptr, 0x001A, 0, &name as anyptr as i64, 2, 200, null)
}

fn theme_told(anyptr p) {
    deed_done(p)
    post(ACTED, 0, user_number(THEME, 'AppsUseLightTheme') == 0 ? 'Dark Appearance' : 'Light Appearance')
}

#linkid SHGetSetSettings
fn shell_settings(anyptr state, u32 which, i32 set):void

#linkid SHChangeNotify
fn shell_changed(u32 what, u32 how, anyptr a, anyptr b):void

fn show_hidden() {
    // SHELLSTATEW: its first bit is fShowAllObjects, SSF_SHOWALLOBJECTS.
    [u32; 16] state = []
    shell_settings(&state as anyptr, 1, 0)
    var shown = (state[0] & 1) == 0
    state[0] = state[0] ^ 1
    shell_settings(&state as anyptr, 1, 1)
    // SHCNE_ASSOCCHANGED: folders that are open are read again.
    shell_changed(0x08000000, 0, null, null)
    post(ACTED, 0, shown ? 'Hidden Files Shown' : 'Hidden Files Hidden')
}

// --- windows of others ------------------------------------------------------------------------------------------------------------

fn put_others_away() {
    u32 front = 0
    process_of_window(before, &front)
    for w in windows() {
        u32 of = 0
        process_of_window(w, &of)
        // SW_SHOWMINNOACTIVE
        if of != front && is_small(w) == 0 { show_window(w, 7) }
    }
    if before != null { come_forward(before) }
}

fn bring_back() {
    var n = 0
    for w in windows() {
        if is_small(w) == 0 { continue }
        show_window(w, 9)
        n += 1
    }
    if n > 0 { post(ACTED, 0, 'All Apps Unhidden') } else { post(ACTED, 1, 'Nothing Was Hidden') }
}

// --- the recycle bin --------------------------------------------------------------------------------------------------------------

#linkid SHQueryRecycleBinW
fn bin_says(anyptr disk, anyptr out):i32

#linkid SHEmptyRecycleBinW
fn bin_empty(anyptr window, anyptr disk, u32 how):i32

pub fn trash_asks():bool { return true }

fn empty_trash() {
    // SHQUERYRBINFO: its size, how many bytes, and how many things.
    [i64; 3] s = [24, 0, 0]
    if bin_says(null, &s as anyptr) == 0 && s[2] == 0 { post(ACTED, 1, 'Trash Is Already Empty') } else { do_away(bin_emptied, emptied) }
}

// SHERB_NOCONFIRMATION, NOPROGRESSUI, NOSOUND: it was asked before.
fn bin_emptied(anyptr p) { (p as ptr<deed_t>).error = bin_empty(null, null, 7) as u32 }

fn emptied(anyptr p) {
    if (p as ptr<deed_t>).error == 0 { post(ACTED, 0, 'Trash Emptied') }
    deed_done(p)
}

string not_trashed = ''

// The system's words for why the last `trash` gave false.
pub fn why():string { return not_trashed }

pub fn trash(string path):bool {
    // IFileOperation; FOF_ALLOWUNDO, SILENT, NOCONFIRMATION, NOERRORUI and WANTNUKEWARNING, FOFX_RECYCLEONDELETE and EARLYFAILURE
    var does = made_of('3AD05575-8857-4850-9277-11B85BDB8E09', '947AAB5F-0A5C-4C13-B4D6-4BF7836FC9F8')
    com(does, 5, 0x184454, 0, 0, 0, 0)
    var f = guid('43826D1E-E718-42EE-BC55-A1E261C37BFE')
    anyptr item = null
    var went = shell_item(str.wide(path), null, &f as anyptr, &item as anyptr)
    if went == 0 { went = com(does, 18, item as i64, 0, 0, 0, 0) }
    if went == 0 { went = com(does, 21, 0, 0, 0, 0, 0) }
    i32 stopped = 0
    if went == 0 { com(does, 22, &stopped as anyptr as i64, 0, 0, 0, 0) }
    release(item)
    release(does)
    // ERROR_CANCELLED
    if went == 0 && stopped != 0 { went = 1223 }
    if went != 0 { str.assign(&not_trashed, words_for(went as u32)) }
    return went == 0
}

// --- disks ------------------------------------------------------------------------------------------------------------------------

#linkid GetLogicalDrives
fn disks_there():u32

#linkid GetDriveTypeW
fn disk_kind(anyptr root):u32

#linkid DeviceIoControl
fn ask_device(anyptr device, u32 what, anyptr with, u32 with_n, anyptr out, u32 out_n, ptr<u32> n, anyptr later):i32

// Whether a disk may be taken out: one that is made for it, with something in it, or a whole one on a cable or in a slot.
fn goes_out(anyptr root, int letter):bool {
    var kind = disk_kind(root)
    // DRIVE_REMOVABLE, DRIVE_FIXED, DRIVE_CDROM
    if kind == 2 || kind == 5 { return attributes_of(root) != NOTHING_THERE }
    if kind != 3 { return false }
    [u16; 8] name = [92, 92, 46, 92, letter as u16, 58, 0, 0]
    var disk = create_file(&name as anyptr, 0, 3, null, 3, 0, null)
    if disk as int == NO_FILE { return false }
    // IOCTL_STORAGE_QUERY_PROPERTY for the device; STORAGE_DEVICE_DESCRIPTOR has the kind of its bus at 28.
    [u32; 3] query = [0, 0, 0]
    [u32; 256] says = []
    u32 n = 0
    var ok = ask_device(disk, 0x2D1400, &query as anyptr, 12, &says as anyptr, 1024, &n, null) != 0
    close_handle(disk)
    // BusType1394, BusTypeUsb, BusTypeSd, BusTypeMmc
    return ok && (says[7] == 4 || says[7] == 7 || says[7] == 12 || says[7] == 13)
}

// Each as Eject in its menu in the window of folders does it, which waits for none.
fn eject_all(anyptr p) {
    var d = p as ptr<deed_t>
    var all = disks_there()
    u32 asked = 0
    [u16; 8] verb = [101, 106, 101, 99, 116, 0, 0, 0]
    for i in 0..26 {
        [u16; 4] root = [(65 + i) as u16, 58, 92, 0]
        if (all >> i as u32 & 1) == 0 || !goes_out(&root as anyptr, 65 + i) { continue }
        // SEE_MASK_INVOKEIDLIST, NOASYNC and FLAG_NO_UI
        var x = execute_t{how: 0x50C, verb: &verb as anyptr, file: &root as anyptr}
        x.size = @sizeof(execute_t) as u32
        shell_execute(&x as anyptr)
        asked = asked | (1 as u32) << i as u32
    }
    var left = asked
    for try in 0..50 {
        left = 0
        for i in 0..26 {
            [u16; 4] root = [(65 + i) as u16, 58, 92, 0]
            if (asked >> i as u32 & 1) != 0 && attributes_of(&root as anyptr) != NOTHING_THERE { left = left | (1 as u32) << i as u32 }
        }
        if left == 0 { break }
        sleep(100)
    }
    var n = 0
    for i in 0..26 {
        if (left >> i as u32 & 1) != 0 {
            d.text[n] = (65 + i) as u8
            d.text[n + 1] = 58
            d.text[n + 2] = 10
            n += 3
        } else if (asked >> i as u32 & 1) != 0 { d.got += 1 }
    }
}

fn ejected(anyptr p) {
    var d = p as ptr<deed_t>
    var left = str.trim(str.at(&d.text as anyptr, c_length(&d.text as anyptr)))
    if left.len() > 0 { not_done(str.cat('Some disks could not be ejected:\n\n%@\t', left)) } else if d.got > 0 { post(ACTED, 0, str.cat('%lld Disks Ejected\t', str.of(d.got))) } else { post(ACTED, 1, 'No Disks to Eject') }
    ac.free(d)
}

// --- Bluetooth --------------------------------------------------------------------------------------------------------------------

// What the Windows Runtime makes of a class of its own, by one of its faces. On a thread.
fn runtime(string class, string of):anyptr {
    [u16; 128] name = []
    str.to_wide(65001, 0, class.ref(), class.len() as i32, &name as anyptr, 128)
    anyptr text = null
    anyptr out = null
    var f = guid(of)
    call(late('combase.dll', 'WindowsCreateString'), &name as anyptr as i64, class.len() as i64, &text as anyptr as i64, 0, 0, 0)
    call(late('combase.dll', 'RoGetActivationFactory'), text as i64, &f as anyptr as i64, &out as anyptr as i64, 0, 0, 0)
    call(late('combase.dll', 'WindowsDeleteString'), text as i64, 0, 0, 0, 0, 0)
    return out
}

// Waits for an IAsyncOperation and gives its result; what fails or takes longer than ten seconds has none. On a thread.
fn waited(anyptr operation):anyptr {
    if operation == null { return null }
    // IAsyncInfo, whose status is 0 until it has ended, and 1 when that was well.
    var info = face(operation, guid('00000036-0000-0000-C000-000000000046'))
    i32 status = 0
    for try in 0..500 {
        com(info, 7, &status as anyptr as i64, 0, 0, 0, 0)
        if status != 0 { break }
        sleep(20)
    }
    release(info)
    anyptr out = null
    if status == 1 { com(operation, 8, &out as anyptr as i64, 0, 0, 0, 0) }
    release(operation)
    return out
}

const NO_RADIO = 0
const RADIO_ON = 1
const RADIO_OFF = 2
const RADIO_STAYS = 3

fn switch_bluetooth(anyptr p) {
    var d = p as ptr<deed_t>
    // IRadioStatics: GetRadiosAsync
    var radios = runtime('Windows.Devices.Radios.Radio', '5FB6A12E-67CB-46AE-AAE9-65919F86EFF4')
    if radios == null { return }
    anyptr operation = null
    com(radios, 6, &operation as anyptr as i64, 0, 0, 0, 0)
    release(radios)
    var list = waited(operation)
    if list == null { return }
    u32 n = 0
    com(list, 7, &n as anyptr as i64, 0, 0, 0, 0)
    for i in 0..(n as int) {
        anyptr radio = null
        com(list, 6, i as i64, &radio as anyptr as i64, 0, 0, 0)
        i32 kind = 0
        i32 state = 0
        com(radio, 11, &kind as anyptr as i64, 0, 0, 0, 0)
        if kind == 3 {
            com(radio, 9, &state as anyptr as i64, 0, 0, 0, 0)
            // SetStateAsync: on 1, off 2.
            var to = state == 1 ? 2 : 1
            operation = null
            com(radio, 6, to as i64, &operation as anyptr as i64, 0, 0, 0)
            waited(operation)
            com(radio, 9, &state as anyptr as i64, 0, 0, 0, 0)
            d.got = state as int == to ? to : RADIO_STAYS
        }
        release(radio)
    }
    release(list)
}

fn bluetooth_switched(anyptr p) {
    var got = (p as ptr<deed_t>).got
    if got == NO_RADIO { not_done('No Bluetooth controller is available.') } else if got == RADIO_STAYS { not_done('Bluetooth did not change state.') } else { post(ACTED, 0, got == RADIO_ON ? 'Bluetooth On' : 'Bluetooth Off') }
    ac.free(p as ptr<deed_t>)
}

// --- notifications ------------------------------------------------------------------------------------------------------------------

#linkid RegEnumKeyExW
fn key_at(anyptr key, u32 i, anyptr name, ptr<u32> n, anyptr none, anyptr class, anyptr class_n, anyptr written):i32

// Those in the notification centre, app by app: all that ever sent some have a key with their name.
fn dismiss_all(anyptr p) {
    var d = p as ptr<deed_t>
    // IToastNotificationManagerStatics2, whose History has two faces.
    var manager = runtime('Windows.UI.Notifications.ToastNotificationManager', '7AB93C52-0E48-4750-BA9D-1A4113981847')
    if manager == null { return }
    anyptr history = null
    com(manager, 6, &history as anyptr as i64, 0, 0, 0, 0)
    release(manager)
    var lists = face(history, guid('3BC3D253-2F31-4092-9129-8AD5ABF067DA'))
    [u16; 80] path = []
    str.to_wide(65001, 0, 'Software\\Microsoft\\Windows\\CurrentVersion\\Notifications\\Settings'.ref(), -1, &path as anyptr, 80)
    anyptr key = null
    // KEY_READ
    if lists != null && open_key(USER as anyptr, &path as anyptr, 0, 0x20019, &key as anyptr) == 0 {
        u32 i = 0
        for true {
            [u16; 256] name = []
            u32 n = 256
            if key_at(key, i, &name as anyptr, &n, null, null, null, null) != 0 { break }
            i += 1
            anyptr text = null
            anyptr list = null
            call(late('combase.dll', 'WindowsCreateString'), &name as anyptr as i64, n as i64, &text as anyptr as i64, 0, 0, 0)
            // GetHistoryWithId, its size, ClearWithId
            com(lists, 7, text as i64, &list as anyptr as i64, 0, 0, 0)
            u32 there = 0
            if list != null { com(list, 7, &there as anyptr as i64, 0, 0, 0, 0) }
            release(list)
            if there > 0 && com(history, 12, text as i64, 0, 0, 0, 0) == 0 { d.got += there as int }
            call(late('combase.dll', 'WindowsDeleteString'), text as i64, 0, 0, 0, 0, 0)
        }
        close_key(key)
    }
    release(lists)
    release(history)
}

fn dismissed(anyptr p) {
    if (p as ptr<deed_t>).got > 0 { post(ACTED, 0, 'Notifications Dismissed') } else { post(ACTED, 1, 'No Notifications') }
    ac.free(p as ptr<deed_t>)
}
