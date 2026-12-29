"""A stand-in for what nacoo asks on D-Bus: logind, BlueZ, two players and a file manager, for tests/linux/test.sh. It writes
down what it is asked, a line for each call, and does nothing. It owns no name that is not on the bus of the test."""
import sys

import dbus
import dbus.lowlevel
import dbus.mainloop.glib
import dbus.service
from gi.repository import GLib


def say(*parts):
    print(*parts, file=log, flush=True)


class Object(dbus.service.Object):
    def __init__(self, bus, path, name, **more):
        super().__init__(bus, path)
        self.name = name
        self.__dict__.update(more)


def method(interface, takes='', gives=''):
    return dbus.service.method(interface, in_signature=takes, out_signature=gives)


class Manager(Object):
    @method('org.freedesktop.login1.Manager', 'b')
    def Suspend(self, asks): say('Suspend', bool(asks))

    @method('org.freedesktop.login1.Manager', 'b')
    def Reboot(self, asks): raise dbus.DBusException('Somebody is at work', name='org.freedesktop.login1.Error')

    @method('org.freedesktop.login1.Manager', 'b')
    def PowerOff(self, asks): say('PowerOff', bool(asks))


class Session(Object):
    @method('org.freedesktop.login1.Session')
    def Lock(self): say('Lock')

    @method('org.freedesktop.login1.Session')
    def Terminate(self): say('Terminate')


class Properties(Object):
    @method('org.freedesktop.DBus.Properties', 'ss', 'v')
    def Get(self, interface, name): return self.values[name]

    @method('org.freedesktop.DBus.Properties', 'ssv')
    def Set(self, interface, name, value):
        self.values[name] = value
        say('Set', interface, name, bool(value))


class Player(Properties):
    @method('org.mpris.MediaPlayer2.Player')
    def PlayPause(self): say(self.name, 'PlayPause')

    @method('org.mpris.MediaPlayer2.Player')
    def Next(self): say(self.name, 'Next')

    @method('org.mpris.MediaPlayer2.Player')
    def Previous(self): say(self.name, 'Previous')


class Files(Object):
    @method('org.freedesktop.FileManager1', 'ass')
    def ShowItems(self, uris, token): say('ShowItems', *uris)

    @method('org.freedesktop.FileManager1', 'ass')
    def ShowFolders(self, uris, token): say('ShowFolders', *uris)


PORTAL = 'org.freedesktop.portal.'


class Portal(Object):
    """Binds shortcuts as it is asked, and says that the last one was pressed; before that a program that is not the portal does."""
    @method('org.freedesktop.host.portal.Registry', 'sa{sv}')
    def Register(self, app, options): say('Register', app)

    @method(PORTAL + 'Settings', 'ss', 'v')
    def Read(self, space, key): raise dbus.DBusException('no such setting', name=PORTAL + 'Error.NotFound')

    @dbus.service.method(PORTAL + 'GlobalShortcuts', in_signature='a{sv}', out_signature='o', sender_keyword='sender')
    def CreateSession(self, options, sender):
        session = self.place('session', sender, options['session_handle_token'])
        say('CreateSession')
        kept.append(PortalSession(self.connection, session, ''))
        return self.answer(sender, options, {'session_handle': str(session)})

    @dbus.service.method(PORTAL + 'GlobalShortcuts', in_signature='oa(sa{sv})sa{sv}', out_signature='o', sender_keyword='sender')
    def BindShortcuts(self, session, shortcuts, parent, options, sender):
        if shortcuts[0][0] == 'taken': raise dbus.DBusException('Taken by another program', name=PORTAL + 'Error.Failed')
        for key, about in shortcuts: say('bound', key, about['preferred_trigger'], about['description'])
        for bus, key in [(kept[0].get_bus(), 'forged'), (self.connection, shortcuts[-1][0])]:
            message = dbus.lowlevel.SignalMessage(self._object_path, PORTAL + 'GlobalShortcuts', 'Activated')
            message.append(session, shortcuts[0][0] if key == 'forged' else key, dbus.UInt64(1), {}, signature='osta{sv}')
            message.set_destination(sender)
            GLib.timeout_add(20, lambda bus=bus, message=message: bus.send_message(message) and False)
        return self.answer(sender, options, {})

    def place(self, what, sender, token):
        return dbus.ObjectPath('/org/freedesktop/portal/desktop/' + what + '/' + sender[1:].replace('.', '_') + '/' + token)

    def answer(self, sender, options, results):
        path = self.place('request', sender, options['handle_token'])
        message = dbus.lowlevel.SignalMessage(path, PORTAL + 'Request', 'Response')
        message.append(dbus.UInt32(0), results, signature='ua{sv}')
        GLib.timeout_add(10, lambda: self.connection.send_message(message) and False)
        return path


class PortalSession(Object):
    @method(PORTAL + 'Session')
    def Close(self):
        say('Close')
        self.remove_from_connection()


log = open(sys.argv[1], 'a')
dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
kept = []


def own(name, *objects):
    # A connection for each, as they are programs of their own.
    bus = dbus.SessionBus(private=True)
    kept.append(dbus.service.BusName(name, bus))
    kept.extend(make(bus, path, name.split('.')[-1], **more) for make, path, more in objects)


own('org.freedesktop.login1', (Manager, '/org/freedesktop/login1', {}), (Session, '/org/freedesktop/login1/session/auto', {}))
own('org.bluez', (Properties, '/org/bluez/hci0', {'values': {'Powered': dbus.Boolean(False)}}))
own('org.freedesktop.FileManager1', (Files, '/org/freedesktop/FileManager1', {}))
own('org.freedesktop.portal.Desktop', (Portal, '/org/freedesktop/portal/desktop', {}))
for name, status in [('quiet', 'Paused'), ('loud', 'Playing')]:
    own('org.mpris.MediaPlayer2.' + name, (Player, '/org/mpris/MediaPlayer2', {'values': {'PlaybackStatus': status}}))
print('ready', flush=True)
GLib.MainLoop().run()
