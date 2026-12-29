"""Makes the files of tests/linux/damaged.x in the folder it is given: drawings, themes and apps that are damaged or mean harm."""
import os
import struct
import sys

at = sys.argv[1]


def write(path, data):
    path = os.path.join(at, path)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    open(path, 'wb').write(data if isinstance(data, bytes) else data.encode())


def drawing(name, body, box='0 0 100 100'):
    write('pictures/' + name + '.svg', '<svg xmlns="http://www.w3.org/2000/svg" viewBox="%s">%s</svg>' % (box, body))


leaf = '<path d="M0 0h9v9z"/>'
# These have a picture.
drawing('a_good', leaf)
drawing('b_exponent', leaf + '<rect width="1e999999999999" height="1e-999999999999"/>')
drawing('c_paints', leaf + '<path d="M0 0h9v9z" fill="%s"/>' % ('url(#x) ' * 200000))
drawing('d_itself', '<g id="a">%s<use href="#a"/></g><g clip-path="url(#c)">%s</g><clipPath id="c"><path clip-path="url(#c)" d="M0 0h9v9z"/></clipPath>' % (leaf, leaf))
drawing('e_tiny', leaf, '0 0 1e-39 1e-39')
write('pictures/f_ends.svg', '<svg viewBox="0 0 9 9"><path d="M0 0h9v9z"/><path fill="')
# And these have none, as they are beyond the limits.
drawing('g_groups', '<g>' * 200000)
drawing('h_layers', '<g opacity=".5">' * 60 + leaf + '</g>' * 60)
drawing('i_uses', '<g id="a0">%s</g>' % leaf + ''.join('<g id="a%d">%s</g>' % (i, '<use href="#a%d"/>' % (i - 1) * 10) for i in range(1, 30)) + '<use href="#a29"/>')
drawing('j_dashes', '<path d="M0 0h100" stroke="red" stroke-dasharray="1e-30"/>')
drawing('k_zigzag', '<path d="M0 0%s"/>' % ('L1 100L99 0' * 100000))
drawing('l_attributes', '<path ' + 'a="" ' * 2000000 + '/>')
drawing('m_selectors', '<style>%s{fill:red}</style>' % ','.join('.c%d' % i for i in range(30000)) + '<path class="z" d="M0 0h9v9z"/>' * 30000)
os.mkfifo(os.path.join(at, 'pictures/n_pipe.png'))

# GTK's cache of a theme with one list of names, `chain`, `text` and `list` being what the entry of the only one says.
pixel = bytes.fromhex('89504e470d0a1a0a0000000d49484452000000010000000108060000001f15c4890000000d49444154789c63f8cfc0f01f00050001ff89993d1d0000000049454e44ae426082')


def theme(name, chain=0, text=48, pictures=36, folders=56, many=1):
    # 0 the head, 12 the lists, 24 the entry, 36 the pictures of a name, 48 the name, 56 the folders, 64 the name of the one.
    cache = struct.pack('>HHII', 1, 0, 12, folders) + struct.pack('>II', many, 24) + bytes(4)
    cache += struct.pack('>III', chain, text, pictures) + struct.pack('>IHHI', 1, 0, 4, 0)
    cache += b'fine'.ljust(8, b'\0') + struct.pack('>II', 1, 64) + b'16x16/apps\0'
    write(name + '/icons/hicolor/index.theme', '[Icon Theme]\nName=x\nDirectories=16x16/apps\n[16x16/apps]\nSize=16\n')
    write(name + '/icons/hicolor/16x16/apps/fine.png', pixel)
    write(name + '/icons/hicolor/icon-theme.cache', cache)


theme('sound')
theme('ring', chain=24, text=64)
theme('no-lists', many=0x7fffffff)
theme('no-folders', folders=0x7ffffff0)
theme('no-pictures', pictures=0x7ffffff0)

app = '[Desktop Entry]\nType=Application\nName=%s\nExec=true\n'
write('links/applications/one.desktop', app % 'One')
write('links/applications/more/two.desktop', app % 'Two')
os.symlink('.', os.path.join(at, 'links/applications/a'))
os.symlink('.', os.path.join(at, 'links/applications/b'))
os.symlink('..', os.path.join(at, 'links/applications/more/c'))
os.mkfifo(os.path.join(at, 'links/applications/pipe.desktop'))
