"""Combines src/ into the single file people download."""
import pathlib
R = pathlib.Path(__file__).parent; S = R / 'src'; rd = lambda n: (S / n).read_text(encoding='utf-8').replace('\r\n', '\n').rstrip('\n')
files = {'cells.hpp': 'cells.hpp', 'common.hpp': 'common.hpp', 'prelude.hpp': 'prelude.hpp', 'show.hpp': 'show.hpp', 'include/bits/stdc++.h': 'stdcxx.h', 'shim_unix.cpp': 'shim_unix.cpp', 'shim_windows.cpp': 'shim_windows.cpp', 'shim_windows.def': 'shim_windows.def'}
out = rd('bootstrap.cmd') + '\n#==INSTALLER==\n' + rd('installer.py') + ''.join('\n#==FILE %s==\n%s' % (k, rd(v)) for k, v in files.items()) + '\n'
(R / 'cpp-notebook.cmd').write_bytes(out.encode()); print(len(out), 'bytes')
