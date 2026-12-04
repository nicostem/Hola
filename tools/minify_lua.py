"""Même allègement que lib/hub/lua_min.dart (pour tester la version envoyée)."""
import re, sys


def minify(src: str) -> str:
    out = []
    for line in src.split('\n'):
        line = line.strip()
        i = line.find('--')
        if i >= 0 and not re.search('["\']', line[:i]):
            line = line[:i].rstrip()
        if line:
            out.append(line)
    return '\n'.join(out) + '\n'


if __name__ == '__main__':
    print(minify(open(sys.argv[1], encoding='utf-8').read()), end='')
