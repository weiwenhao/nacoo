"""A stand-in for what nacoo asks on D-Bus: logind, BlueZ, two players and a file manager, for tests/linux/test.sh. It writes
down what it is asked, a line for each call, and does nothing. It owns no name that is not on the bus of the test."""
import sys

import dbus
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
for name, status in [('quiet', 'Paused'), ('loud', 'Playing')]:
    own('org.mpris.MediaPlayer2.' + name, (Player, '/org/mpris/MediaPlayer2', {'values': {'PlaybackStatus': status}}))
print('ready', flush=True)
GLib.MainLoop().run()
